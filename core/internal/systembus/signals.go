package systembus

import "github.com/godbus/dbus/v5"

const signalBuffer = 256

func AddMatches(conn *dbus.Conn, rules [][]dbus.MatchOption) error {
	for i, rule := range rules {
		if err := conn.AddMatchSignal(rule...); err != nil {
			RemoveMatches(conn, rules[:i])
			return err
		}
	}
	return nil
}

func RemoveMatches(conn *dbus.Conn, rules [][]dbus.MatchOption) {
	for _, rule := range rules {
		_ = conn.RemoveMatchSignal(rule...)
	}
}

// Subscribe installs all rules and a signal channel for Pump, or nothing.
func Subscribe(conn *dbus.Conn, rules [][]dbus.MatchOption) (chan *dbus.Signal, error) {
	signals := make(chan *dbus.Signal, signalBuffer)
	conn.Signal(signals)
	if err := AddMatches(conn, rules); err != nil {
		conn.RemoveSignal(signals)
		return nil, err
	}
	return signals, nil
}

// Pump blocks until stop closes or the connection is lost, after handling what
// was already queued.
func Pump(conn *dbus.Conn, signals chan *dbus.Signal, stop <-chan struct{}, handle func(*dbus.Signal)) {
	defer conn.RemoveSignal(signals)
	for {
		select {
		case <-stop:
			return
		case sig, ok := <-signals:
			if !ok {
				return
			}
			handle(sig)
		// godbus never closes a channel registered after the connection died.
		case <-conn.Context().Done():
			drain(signals, handle)
			return
		}
	}
}

func drain(signals <-chan *dbus.Signal, handle func(*dbus.Signal)) {
	for {
		select {
		case sig, ok := <-signals:
			if !ok {
				return
			}
			handle(sig)
		default:
			return
		}
	}
}
