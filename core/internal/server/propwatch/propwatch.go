// Package propwatch serves the state of a system D-Bus service and republishes
// it on PropertiesChanged while anyone is subscribed.
package propwatch

import (
	"fmt"
	"slices"
	"sync"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/duxlabs-dev/dux-shell/core/internal/systembus"
	"github.com/godbus/dbus/v5"
)

type Watcher[S any] struct {
	dest        string
	path        dbus.ObjectPath
	fetch       func(dbus.BusObject) (S, error)
	rules       [][]dbus.MatchOption
	subscribers pubsub.Broker[S]
	done        chan struct{}
	closeOnce   sync.Once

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
		dest:  dest,
		path:  path,
		fetch: fetch,
		rules: [][]dbus.MatchOption{{
			dbus.WithMatchSender(dest),
			dbus.WithMatchObjectPath(path),
			dbus.WithMatchInterface("org.freedesktop.DBus.Properties"),
			dbus.WithMatchMember("PropertiesChanged"),
		}},
		done:  make(chan struct{}),
		state: initial,
	}

	if err := w.watch(conn); err != nil && !systembus.Lost(conn, err) {
		log.Warnf("%s: failed to watch for changes: %v", dest, err)
		return w, nil
	}
	go systembus.Follow(dest, conn, w.done, func(conn *dbus.Conn) error {
		if err := w.watch(conn); err != nil {
			return err
		}
		w.publish()
		return nil
	})
	return w, nil
}

// Object is looked up per call, SystemBus redials a lost connection.
func (w *Watcher[S]) Object() (dbus.BusObject, error) {
	conn, err := dbus.SystemBus()
	if err != nil {
		return nil, err
	}
	return conn.Object(w.dest, w.path), nil
}

// Call runs a method of the service that returns nothing.
func (w *Watcher[S]) Call(method string, args ...any) error {
	obj, err := w.Object()
	if err != nil {
		return err
	}
	return obj.Call(method, 0, args...).Err
}

// GetState reads fresh values and returns the last known state when the service cannot be reached.
func (w *Watcher[S]) GetState() S {
	obj, err := w.Object()
	var state S
	if err == nil {
		state, err = w.fetch(obj)
	}
	w.mu.Lock()
	defer w.mu.Unlock()
	if err != nil {
		return w.state
	}
	w.state = state
	return state
}

func (w *Watcher[S]) Subscribe(id string) chan S {
	return w.subscribers.Subscribe(id)
}

func (w *Watcher[S]) Unsubscribe(id string, ch chan S) {
	w.subscribers.Unsubscribe(id, ch)
}

func (w *Watcher[S]) Close() {
	w.closeOnce.Do(func() {
		close(w.done)
		w.subscribers.Close()
	})
}

func (w *Watcher[S]) watch(conn *dbus.Conn) error {
	signals, err := systembus.Subscribe(conn, w.rules)
	if err != nil {
		return err
	}
	go func() {
		defer systembus.RemoveMatches(conn, w.rules)
		systembus.Pump(conn, signals, w.done, func(sig *dbus.Signal) {
			if sig.Path == w.path {
				w.publish()
			}
		})
	}()
	return nil
}

func (w *Watcher[S]) publish() {
	if w.subscribers.Len() > 0 {
		w.subscribers.PublishLatest(w.GetState())
	}
}
