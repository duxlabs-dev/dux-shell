package fcitx5

import (
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/godbus/dbus/v5"
)

const (
	dbusIface = "org.freedesktop.DBus"
	// fcitx5 drops its bus name for a moment while it restarts
	lostGrace      = 2 * time.Second
	restartTimeout = 10 * time.Second
)

var (
	mu           sync.Mutex
	watching     bool
	owner        string
	ownerChanged = make(chan struct{})
	running      bool
	lostTimer    *time.Timer
	loadedOwner  string
	loadedAddons map[string]bool
)

// Watch tracks the fcitx5 bus owner and calls notify when Running changes.
func Watch(notify func()) error {
	if !utils.CommandExists("fcitx5") {
		return nil
	}
	conn, err := dbus.SessionBus()
	if err != nil {
		return err
	}
	if err := conn.AddMatchSignal(
		dbus.WithMatchSender(dbusIface),
		dbus.WithMatchInterface(dbusIface),
		dbus.WithMatchMember("NameOwnerChanged"),
		dbus.WithMatchArg(0, busName),
	); err != nil {
		return err
	}
	signals := make(chan *dbus.Signal, 16)
	conn.Signal(signals)

	var initial string
	_ = conn.BusObject().Call(dbusIface+".GetNameOwner", 0, busName).Store(&initial)

	mu.Lock()
	watching = true
	mu.Unlock()
	setOwner(initial, notify)

	go func() {
		for sig := range signals {
			// the shared session connection also delivers other managers' signals
			if sig.Name != dbusIface+".NameOwnerChanged" || len(sig.Body) < 3 {
				continue
			}
			if name, _ := sig.Body[0].(string); name != busName {
				continue
			}
			newOwner, _ := sig.Body[2].(string)
			setOwner(newOwner, notify)
		}
	}()
	return nil
}

func Running() bool {
	mu.Lock()
	defer mu.Unlock()
	return running
}

func setOwner(newOwner string, notify func()) {
	mu.Lock()
	if newOwner == owner {
		mu.Unlock()
		return
	}
	owner = newOwner
	close(ownerChanged)
	ownerChanged = make(chan struct{})

	if newOwner != "" {
		if lostTimer != nil {
			lostTimer.Stop()
			lostTimer = nil
		}
		changed := !running
		running = true
		mu.Unlock()
		if changed {
			notify()
		}
		return
	}

	if running && lostTimer == nil {
		var timer *time.Timer
		timer = time.AfterFunc(lostGrace, func() {
			mu.Lock()
			if lostTimer != timer {
				mu.Unlock()
				return
			}
			lostTimer = nil
			running = false
			mu.Unlock()
			notify()
		})
		lostTimer = timer
	}
	mu.Unlock()
}

func waitForNewOwner(old string) bool {
	deadline := time.After(restartTimeout)
	for {
		mu.Lock()
		cur, changed := owner, ownerChanged
		mu.Unlock()
		if cur != "" && cur != old {
			return true
		}
		select {
		case <-changed:
		case <-deadline:
			return false
		}
	}
}
