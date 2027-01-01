// Package propwatch serves the state of a system D-Bus service and republishes
// it on PropertiesChanged while anyone is subscribed.
package propwatch

import (
	"fmt"
	"slices"
	"sync"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/godbus/dbus/v5"
)

type Watcher[S any] struct {
	Obj dbus.BusObject

	conn         *dbus.Conn
	dest         string
	path         dbus.ObjectPath
	fetch        func(dbus.BusObject) (S, error)
	matchOptions []dbus.MatchOption
	signals      chan *dbus.Signal
	subscribers  pubsub.Broker[S]
	done         chan struct{}
	closeOnce    sync.Once

	watchMu  sync.Mutex
	watching bool

	mu    sync.Mutex
	state S
}

// New fails when dest is not activatable on the system bus. initial is served
// until the first successful fetch.
func New[S any](dest string, path dbus.ObjectPath, initial S, fetch func(dbus.BusObject) (S, error)) (*Watcher[S], error) {
	conn, err := dbus.SystemBus()
	if err != nil {
		return nil, fmt.Errorf("failed to connect to system bus: %w", err)
	}
	var activatable []string
	if err := conn.BusObject().Call("org.freedesktop.DBus.ListActivatableNames", 0).Store(&activatable); err != nil || !slices.Contains(activatable, dest) {
		return nil, fmt.Errorf("%s is not available", dest)
	}

	w := &Watcher[S]{
		Obj:   conn.Object(dest, path),
		conn:  conn,
		dest:  dest,
		path:  path,
		fetch: fetch,
		matchOptions: []dbus.MatchOption{
			dbus.WithMatchSender(dest),
			dbus.WithMatchObjectPath(path),
			dbus.WithMatchInterface("org.freedesktop.DBus.Properties"),
			dbus.WithMatchMember("PropertiesChanged"),
		},
		signals: make(chan *dbus.Signal, 16),
		done:    make(chan struct{}),
		state:   initial,
	}

	go w.watch()
	return w, nil
}

// GetState reads fresh values and returns the last known state when the service cannot be reached.
func (w *Watcher[S]) GetState() S {
	state, err := w.fetch(w.Obj)
	w.mu.Lock()
	defer w.mu.Unlock()
	if err != nil {
		return w.state
	}
	w.state = state
	return state
}

func (w *Watcher[S]) Subscribe(id string) chan S {
	w.watchMu.Lock()
	defer w.watchMu.Unlock()
	ch := w.subscribers.Subscribe(id)
	w.startWatching()
	return ch
}

func (w *Watcher[S]) Unsubscribe(id string, ch chan S) {
	w.watchMu.Lock()
	defer w.watchMu.Unlock()
	w.subscribers.Unsubscribe(id, ch)
	if w.subscribers.Len() == 0 {
		w.stopWatching()
	}
}

func (w *Watcher[S]) startWatching() {
	if w.watching {
		return
	}
	select {
	case <-w.done:
		return
	default:
	}
	w.conn.Signal(w.signals)
	if err := w.conn.AddMatchSignal(w.matchOptions...); err != nil {
		w.conn.RemoveSignal(w.signals)
		log.Warnf("%s: failed to watch for changes: %v", w.dest, err)
		return
	}
	w.watching = true
}

func (w *Watcher[S]) stopWatching() {
	if !w.watching {
		return
	}
	w.watching = false
	w.conn.RemoveSignal(w.signals)
	_ = w.conn.RemoveMatchSignal(w.matchOptions...)
}

func (w *Watcher[S]) Close() {
	w.closeOnce.Do(func() {
		close(w.done)
		w.watchMu.Lock()
		w.stopWatching()
		w.watchMu.Unlock()
		w.subscribers.Close()
	})
}

func (w *Watcher[S]) watch() {
	for {
		select {
		case <-w.done:
			return
		case sig, ok := <-w.signals:
			if !ok {
				log.Warnf("%s: system bus connection lost, changes will not be seen until restart", w.dest)
				return
			}
			if sig.Path != w.path {
				continue
			}
			w.subscribers.PublishLatest(w.GetState())
		}
	}
}
