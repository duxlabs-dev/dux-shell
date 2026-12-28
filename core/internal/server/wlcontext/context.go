package wlcontext

import (
	"errors"
	"fmt"
	"golang.org/x/sys/unix"
	"os"
	"sync"
	"time"

	wlclient "github.com/duxlabs-dev/dux-go/wayland/client"
	"github.com/duxlabs-dev/dux-shell/core/internal/errdefs"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
)

type WaylandContext interface {
	Display() *wlclient.Display
	Post(fn func())
	PostAndWait(fn func() error) error
	FatalError() <-chan error
	Close()
}

var _ WaylandContext = (*SharedContext)(nil)

var ErrDispatcherStopped = errors.New("wayland dispatcher stopped")

// SharedContext starts its dispatcher at creation, and only the dispatcher may
// read the connection. Create objects and set their handlers through Post or
// PostAndWait, or their first events can be dropped.
type SharedContext struct {
	display    *wlclient.Display
	stopChan   chan struct{}
	stopOnce   sync.Once
	fatalError chan error
	cmdQueue   chan func()
	exited     chan struct{}
	wakeMu     sync.RWMutex
	wakeClosed bool
	wakeR      int
	wakeW      int
	wg         sync.WaitGroup
}

func New() (*SharedContext, error) {
	display, err := wlclient.Connect("")
	if err != nil {
		return nil, fmt.Errorf("%w: %v", errdefs.ErrNoWaylandDisplay, err)
	}

	fds := make([]int, 2)
	if err := unix.Pipe(fds); err != nil {
		display.Context().Close()
		return nil, fmt.Errorf("failed to create wake pipe: %w", err)
	}
	if err := unix.SetNonblock(fds[0], true); err != nil {
		unix.Close(fds[0])
		unix.Close(fds[1])
		display.Context().Close()
		return nil, fmt.Errorf("failed to set wake pipe nonblock: %w", err)
	}
	if err := unix.SetNonblock(fds[1], true); err != nil {
		unix.Close(fds[0])
		unix.Close(fds[1])
		display.Context().Close()
		return nil, fmt.Errorf("failed to set wake pipe nonblock: %w", err)
	}

	sc := &SharedContext{
		display:    display,
		stopChan:   make(chan struct{}),
		fatalError: make(chan error, 1),
		cmdQueue:   make(chan func(), 256),
		exited:     make(chan struct{}),
		wakeR:      fds[0],
		wakeW:      fds[1],
	}

	sc.wg.Add(1)
	go sc.eventDispatcher()

	return sc, nil
}

func (sc *SharedContext) Display() *wlclient.Display {
	return sc.display
}

func (sc *SharedContext) Post(fn func()) {
	if sc.stopping() {
		return
	}
	select {
	case sc.cmdQueue <- fn:
		sc.wake()
	default:
	}
}

// PostAndWait runs fn on the dispatcher and returns its error. Unlike Post it
// never drops fn. It returns ErrDispatcherStopped once the dispatcher is
// stopping or has exited. Calling it from the dispatcher deadlocks.
func (sc *SharedContext) PostAndWait(fn func() error) error {
	if sc.stopping() {
		return ErrDispatcherStopped
	}

	done := make(chan error, 1)
	select {
	case sc.cmdQueue <- func() { done <- fn() }:
		sc.wake()
	case <-sc.stopChan:
		return ErrDispatcherStopped
	case <-sc.exited:
		return ErrDispatcherStopped
	}

	select {
	case err := <-done:
		return err
	case <-sc.exited:
		select {
		case err := <-done:
			return err
		default:
			return ErrDispatcherStopped
		}
	}
}

func (sc *SharedContext) stopping() bool {
	select {
	case <-sc.stopChan:
		return true
	case <-sc.exited:
		return true
	default:
		return false
	}
}

func (sc *SharedContext) wake() {
	sc.wakeMu.RLock()
	defer sc.wakeMu.RUnlock()
	if sc.wakeClosed {
		return
	}
	if _, err := unix.Write(sc.wakeW, []byte{1}); err != nil && err != unix.EAGAIN {
		log.Errorf("wake pipe write error: %v", err)
	}
}

func (sc *SharedContext) FatalError() <-chan error {
	return sc.fatalError
}

func (sc *SharedContext) eventDispatcher() {
	defer sc.wg.Done()
	defer close(sc.exited)
	defer func() {
		if r := recover(); r != nil {
			err := fmt.Errorf("FATAL: Wayland event dispatcher panic: %v", r)
			log.Error(err)
			sc.signalFatal(err)
		}
	}()

	ctx := sc.display.Context()
	wlFd := ctx.Fd()

	pollFds := []unix.PollFd{
		{Fd: int32(wlFd), Events: unix.POLLIN},
		{Fd: int32(sc.wakeR), Events: unix.POLLIN},
	}

	consecutiveErrors := 0
	const maxConsecutiveErrors = 20

	for {
		select {
		case <-sc.stopChan:
			return
		default:
		}

		sc.drainCmdQueue()

		_, err := unix.Poll(pollFds, -1)
		switch {
		case err == unix.EINTR:
			continue
		case err != nil:
			log.Errorf("Poll error: %v", err)
			sc.signalFatal(fmt.Errorf("wayland poll error: %w", err))
			return
		}

		if pollFds[1].Revents&unix.POLLIN != 0 {
			var buf [64]byte
			if _, err := unix.Read(sc.wakeR, buf[:]); err != nil && err != unix.EAGAIN {
				log.Errorf("wake pipe read error: %v", err)
			}
		}

		if pollFds[0].Revents&unix.POLLIN == 0 {
			continue
		}

		if err := ctx.Dispatch(); err != nil && !errors.Is(err, os.ErrDeadlineExceeded) {
			consecutiveErrors++
			log.Warnf("Wayland connection error (%d/%d): %v", consecutiveErrors, maxConsecutiveErrors, err)

			if consecutiveErrors >= maxConsecutiveErrors {
				log.Errorf("Fatal: Wayland connection unrecoverable after %d attempts. Exiting dispatcher.", maxConsecutiveErrors)
				sc.signalFatal(fmt.Errorf("wayland connection unrecoverable after %d dispatch failures: %w", maxConsecutiveErrors, err))
				return
			}

			select {
			case <-sc.stopChan:
				return
			case <-time.After(100 * time.Millisecond * time.Duration(consecutiveErrors)):
			}
			continue
		}

		consecutiveErrors = 0
	}
}

func (sc *SharedContext) signalFatal(err error) {
	select {
	case sc.fatalError <- err:
	default:
	}
}

func (sc *SharedContext) drainCmdQueue() {
	for {
		select {
		case fn := <-sc.cmdQueue:
			fn()
		default:
			return
		}
	}
}

// Stop interrupts a blocked read and ends the dispatcher, but leaves the connection open.
func (sc *SharedContext) Stop() {
	sc.stopOnce.Do(func() {
		close(sc.stopChan)
		sc.wake()
		if sc.display == nil {
			return
		}
		if err := sc.display.Context().SetReadDeadline(time.Now()); err != nil {
			log.Warnf("failed to interrupt wayland read: %v", err)
		}
	})
	sc.wg.Wait()
}

func (sc *SharedContext) Close() {
	sc.Stop()

	sc.wakeMu.Lock()
	if sc.wakeClosed {
		sc.wakeMu.Unlock()
		return
	}
	sc.wakeClosed = true
	unix.Close(sc.wakeR)
	unix.Close(sc.wakeW)
	sc.wakeMu.Unlock()

	if sc.display == nil {
		return
	}
	sc.display.Context().Close()
}
