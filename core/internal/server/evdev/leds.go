package evdev

import (
	"bytes"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/fsnotify/fsnotify"
)

const (
	sysfsLedsDir    = "/sys/class/leds"
	ledPollInterval = 250 * time.Millisecond
)

var lockLedNames = map[int]string{
	ledCapslockKey: "capslock",
	ledNumlockKey:  "numlock",
}

type sysfsLeds struct {
	dir   string
	files map[int][]*os.File
}

func openSysfsLeds(dir string) *sysfsLeds {
	l := &sysfsLeds{dir: dir, files: map[int][]*os.File{}}
	for code, name := range lockLedNames {
		paths, _ := filepath.Glob(filepath.Join(dir, "*::"+name, "brightness"))
		for _, path := range paths {
			f, err := os.Open(path)
			if err != nil {
				continue
			}
			l.files[code] = append(l.files[code], f)
		}
	}
	return l
}

func (l *sysfsLeds) state(code int) (on bool, found bool) {
	var buf [8]byte
	for _, f := range l.files[code] {
		n, _ := f.ReadAt(buf[:], 0)
		if n == 0 {
			continue
		}
		found = true
		if string(bytes.TrimSpace(buf[:n])) != "0" {
			return true, true
		}
	}
	return false, found
}

func (l *sysfsLeds) close() {
	for _, files := range l.files {
		for _, f := range files {
			f.Close()
		}
	}
}

// input-leds never notifies sysfs readers of LED changes, so they are polled.
func NewLedManager(ledsDir string, watch func() *fsnotify.Watcher) (*Manager, error) {
	leds := openSysfsLeds(ledsDir)
	if len(leds.files) == 0 {
		return nil, fmt.Errorf("no keyboard LEDs in %s", ledsDir)
	}
	capsLock, _ := leds.state(ledCapslockKey)
	numLock, _ := leds.state(ledNumlockKey)

	m := &Manager{
		monitoredPaths: make(map[string]bool),
		state:          State{Available: true, CapsLock: capsLock, NumLock: numLock},
		subscribers:    pubsub.Broker[State]{BufSize: 16},
		closeChan:      make(chan struct{}),
		watcher:        watch(),
	}
	go m.pollLeds(leds)
	return m, nil
}

func (m *Manager) pollLeds(leds *sysfsLeds) {
	ticker := time.NewTicker(ledPollInterval)
	defer ticker.Stop()

	var hotplug <-chan fsnotify.Event
	var hotplugErrors <-chan error
	if m.watcher != nil {
		hotplug = m.watcher.Events
		hotplugErrors = m.watcher.Errors
	}

	// An inputN::capslock LED may register after its /dev/input node, so rescans wait for the next tick.
	rescan := false
	for {
		select {
		case <-m.closeChan:
			leds.close()
			return
		case event, ok := <-hotplug:
			if !ok {
				hotplug = nil
				continue
			}
			if strings.HasPrefix(filepath.Base(event.Name), "event") && event.Op&(fsnotify.Create|fsnotify.Remove) != 0 {
				rescan = true
			}
			continue
		case err, ok := <-hotplugErrors:
			if !ok {
				hotplugErrors = nil
				continue
			}
			log.Warnf("Keyboard hotplug watcher error: %v", err)
			continue
		case <-ticker.C:
		}

		if rescan {
			leds.close()
			leds = openSysfsLeds(leds.dir)
		}
		rescan = !m.publishLedState(leds)
	}
}

func (m *Manager) publishLedState(leds *sysfsLeds) (anyFound bool) {
	for code := range lockLedNames {
		on, found := leds.state(code)
		m.updateLockStateDirect(code, on)
		anyFound = anyFound || found
	}
	return anyFound
}
