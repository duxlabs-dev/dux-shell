package bluez

import (
	"errors"
	"fmt"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/systembus"
	"github.com/godbus/dbus/v5"
)

var ErrNoAdapter = errors.New("no bluetooth adapter found")

var errBusLost = errors.New("system bus connection lost")

const (
	minWatchRetryDelay = time.Second
	maxWatchRetryDelay = 5 * time.Minute
)

// WaitForAdapter survives a lost system bus. Any other failure is returned.
func WaitForAdapter() error {
	delay := minWatchRetryDelay
	for {
		since := time.Now()
		err := waitForAdapter()
		if !errors.Is(err, errBusLost) {
			return err
		}
		if time.Since(since) > maxWatchRetryDelay {
			delay = minWatchRetryDelay
		}
		time.Sleep(delay)
		delay = min(delay*2, maxWatchRetryDelay)
	}
}

func waitForAdapter() error {
	conn, err := dbus.SystemBus()
	if err != nil {
		return fmt.Errorf("%w: %w", errBusLost, err)
	}

	adapterAdded := [][]dbus.MatchOption{{dbus.WithMatchSender(bluezService), dbus.WithMatchInterface(objectMgrIface), dbus.WithMatchMember("InterfacesAdded")}}
	signals, err := systembus.Subscribe(conn, adapterAdded)
	if err != nil && systembus.Lost(conn, err) {
		return fmt.Errorf("%w: %w", errBusLost, err)
	}
	if err != nil {
		return err
	}
	defer systembus.RemoveMatches(conn, adapterAdded)

	if paths, err := scanAdapters(conn); err == nil && len(paths) > 0 {
		conn.RemoveSignal(signals)
		return nil
	}

	found := make(chan struct{})
	var once sync.Once
	systembus.Pump(conn, signals, found, func(sig *dbus.Signal) {
		if isAdapterAdded(sig) {
			once.Do(func() { close(found) })
		}
	})
	select {
	case <-found:
		return nil
	default:
		return errBusLost
	}
}

func isAdapterAdded(sig *dbus.Signal) bool {
	if sig.Name != objectMgrIface+".InterfacesAdded" || len(sig.Body) < 2 {
		return false
	}
	ifaces, ok := sig.Body[1].(map[string]map[string]dbus.Variant)
	if !ok {
		return false
	}
	_, ok = ifaces[adapter1Iface]
	return ok
}
