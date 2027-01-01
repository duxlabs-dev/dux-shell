package systembus

import (
	"errors"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/godbus/dbus/v5"
)

const (
	minRetryDelay     = 250 * time.Millisecond
	defaultRetryDelay = time.Minute
)

// Follower calls Rebind with a fresh shared connection each time the current
// one drops. A failed Rebind is retried, so it must not leave handlers or match
// rules behind on the connection.
type Follower struct {
	Name     string
	MaxDelay time.Duration
	Rebind   func(*dbus.Conn) error
}

func Follow(name string, conn *dbus.Conn, stop <-chan struct{}, rebind func(*dbus.Conn) error) {
	Follower{Name: name, MaxDelay: defaultRetryDelay, Rebind: rebind}.Run(conn, stop)
}

// Run blocks until stop closes.
func (f Follower) Run(conn *dbus.Conn, stop <-chan struct{}) {
	delay := minRetryDelay
	for {
		since := time.Now()
		select {
		case <-stop:
			return
		case <-conn.Context().Done():
		}
		log.Warnf("%s: system bus connection lost, reconnecting", f.Name)

		// A connection that drops right away keeps backing off.
		if time.Since(since) > f.MaxDelay {
			delay = minRetryDelay
		}
		for {
			select {
			case <-stop:
				return
			case <-time.After(delay):
			}
			settled := delay == f.MaxDelay
			delay = min(delay*2, f.MaxDelay)

			next, err := dbus.SystemBus()
			if err == nil {
				err = f.Rebind(next)
			}
			if err == nil {
				conn = next
				break
			}
			if !settled {
				log.Warnf("%s: system bus reconnect failed, retrying in %s: %v", f.Name, delay, err)
			}
		}
		log.Infof("%s: system bus connection restored", f.Name)
	}
}

// Lost reports whether err came from a dead connection. godbus refuses calls
// slightly before it marks the connection as closed.
func Lost(conn *dbus.Conn, err error) bool {
	return !conn.Connected() || errors.Is(err, dbus.ErrClosed)
}
