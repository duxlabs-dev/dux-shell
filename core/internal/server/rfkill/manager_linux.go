//go:build linux

package rfkill

import (
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"os"
	"sync"
	"syscall"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"golang.org/x/sys/unix"
)

const (
	rfkillDevicePath = "/dev/rfkill"
	rfkillEventSize  = 8

	rfkillTypeAll       = 0
	rfkillTypeWLAN      = 1
	rfkillTypeBluetooth = 2
	rfkillTypeUWB       = 3
	rfkillTypeWiMAX     = 4
	rfkillTypeWWAN      = 5
	rfkillTypeNFC       = 8

	rfkillOpAdd       = 0
	rfkillOpDel       = 1
	rfkillOpChange    = 2
	rfkillOpChangeAll = 3
)

type rfkillDevice struct {
	typ  uint8
	soft bool
	hard bool
}

type Manager struct {
	device      *os.File
	devices     map[uint32]rfkillDevice
	state       State
	stateMutex  sync.RWMutex
	subscribers pubsub.Broker[State]
	closeOnce   sync.Once
}

func InitializeManager() (*Manager, error) {
	fd, err := unix.Open(rfkillDevicePath, unix.O_RDONLY|unix.O_NONBLOCK|unix.O_CLOEXEC, 0)
	if err != nil {
		return nil, fmt.Errorf("failed to open %s: %w", rfkillDevicePath, err)
	}

	devices := make(map[uint32]rfkillDevice)
	if _, err := drainEvents(fd, devices); err != nil {
		unix.Close(fd)
		return nil, fmt.Errorf("failed to read %s: %w", rfkillDevicePath, err)
	}

	m := &Manager{
		device:      os.NewFile(uintptr(fd), rfkillDevicePath),
		devices:     devices,
		state:       computeState(devices),
		subscribers: pubsub.Broker[State]{BufSize: 16},
	}

	go m.monitor()
	return m, nil
}

func (m *Manager) GetState() State {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	return m.state
}

func (m *Manager) SetAirplaneMode(enabled bool) error {
	f, err := os.OpenFile(rfkillDevicePath, os.O_WRONLY, 0)
	if err != nil {
		return fmt.Errorf("failed to open %s: %w", rfkillDevicePath, err)
	}
	defer f.Close()

	event := buildChangeAllEvent(enabled)
	if _, err := f.Write(event[:]); err != nil {
		return fmt.Errorf("failed to write rfkill event: %w", err)
	}
	return nil
}

func buildChangeAllEvent(blocked bool) [rfkillEventSize]byte {
	var event [rfkillEventSize]byte
	event[4] = rfkillTypeAll
	event[5] = rfkillOpChangeAll
	if blocked {
		event[6] = 1
	}
	return event
}

func (m *Manager) Subscribe(id string) chan State {
	return m.subscribers.Subscribe(id)
}

func (m *Manager) Unsubscribe(id string, ch chan State) {
	m.subscribers.Unsubscribe(id, ch)
}

func (m *Manager) Close() {
	m.closeOnce.Do(func() {
		m.device.Close()
		m.subscribers.Close()
	})
}

func (m *Manager) monitor() {
	raw, err := m.device.SyscallConn()
	if err != nil {
		log.Debugf("rfkill monitor unavailable: %v", err)
		return
	}
	for {
		if err := m.awaitEvents(raw); err != nil {
			log.Debugf("rfkill monitor stopped: %v", err)
			return
		}
	}
}

func (m *Manager) awaitEvents(raw syscall.RawConn) error {
	var drainErr error
	if err := raw.Read(func(fd uintptr) bool {
		var applied int
		applied, drainErr = m.applyPending(int(fd))
		return applied > 0 || drainErr != nil
	}); err != nil {
		return err
	}
	return drainErr
}

func (m *Manager) applyPending(fd int) (int, error) {
	m.stateMutex.Lock()
	prev := m.state
	applied, err := drainEvents(fd, m.devices)
	next := computeState(m.devices)
	m.state = next
	m.stateMutex.Unlock()

	if next != prev {
		m.notifySubscribers(next)
	}
	return applied, err
}

func (m *Manager) notifySubscribers(state State) {
	m.subscribers.PublishLatest(state)
}

func drainEvents(fd int, devices map[uint32]rfkillDevice) (applied int, err error) {
	var buf [rfkillEventSize]byte
	for {
		n, err := unix.Read(fd, buf[:])
		switch {
		case errors.Is(err, unix.EAGAIN):
			return applied, nil
		case errors.Is(err, unix.EINTR):
			continue
		case err != nil:
			return applied, err
		case n < rfkillEventSize:
			return applied, io.ErrUnexpectedEOF
		}
		idx := binary.LittleEndian.Uint32(buf[0:4])
		applyEvent(devices, idx, buf[4], buf[5], buf[6], buf[7])
		applied++
	}
}

func applyEvent(devices map[uint32]rfkillDevice, idx uint32, typ, op, soft, hard uint8) {
	switch op {
	case rfkillOpAdd, rfkillOpChange:
		devices[idx] = rfkillDevice{typ: typ, soft: soft != 0, hard: hard != 0}
	case rfkillOpDel:
		delete(devices, idx)
	case rfkillOpChangeAll:
		for k, d := range devices {
			if typ == rfkillTypeAll || d.typ == typ {
				d.soft = soft != 0
				devices[k] = d
			}
		}
	}
}

func isWirelessType(typ uint8) bool {
	switch typ {
	case rfkillTypeWLAN, rfkillTypeBluetooth, rfkillTypeUWB, rfkillTypeWiMAX, rfkillTypeWWAN, rfkillTypeNFC:
		return true
	default:
		return false
	}
}

func computeState(devices map[uint32]rfkillDevice) State {
	hasWireless := false
	allBlocked := true
	for _, dev := range devices {
		if !isWirelessType(dev.typ) {
			continue
		}
		hasWireless = true
		if !dev.soft && !dev.hard {
			allBlocked = false
			break
		}
	}
	return State{
		Available:    hasWireless,
		AirplaneMode: hasWireless && allBlocked,
	}
}
