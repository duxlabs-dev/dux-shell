// Package coredump reports the user's crashed programs from the files systemd-coredump stores.
package coredump

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/fsnotify/fsnotify"
)

const (
	maxGroups = 32
	// Multi-process apps dump several cores at once
	groupWindow = 15 * time.Second
	maxAge      = 24 * time.Hour
)

// Crashes that take the shell down with them, so they can only be reported after a restart.
var sessionPrograms = []string{
	"dms",
	"niri", "Hyprland", "sway", "river", "wayfire", "labwc", "mango", "miracle-wm", "scroll", "umbriel", "kwin_wayland",
}

var errUnknownCrash = errors.New("unknown crash")

type options struct {
	dir       string
	statePath string
	uid       int
	now       func() time.Time
	xattr     func(path, name string) string
}

// group stays listed after dismissal so later dumps of the same burst do not report it again.
type group struct {
	Crash
	dismissed bool
}

// savedState tells a restarted dms which session crashes are still unreported.
type savedState struct {
	Seen    int64    `json:"seen"`
	Pending []string `json:"pending,omitempty"`
}

type Manager struct {
	options

	mu     sync.Mutex
	groups []group
	seen   int64

	reportMu    sync.Mutex
	watcher     *fsnotify.Watcher
	subscribers pubsub.Broker[State]
	wg          sync.WaitGroup
}

func NewManager() (*Manager, error) {
	if err := checkAvailable(); err != nil {
		return nil, err
	}
	return newManager(options{
		dir:       dumpDir,
		statePath: filepath.Join(utils.XDGStateHome(), "dms", "coredump.json"),
		uid:       os.Getuid(),
		now:       time.Now,
		xattr:     readXattr,
	})
}

func newManager(opts options) (*Manager, error) {
	watcher, err := fsnotify.NewWatcher()
	if err != nil {
		return nil, err
	}
	// Watch before scanning: a dump that lands in between must not be missed.
	if err := watcher.Add(opts.dir); err != nil {
		_ = watcher.Close()
		return nil, err
	}
	m := &Manager{options: opts, watcher: watcher}
	if err := m.scan(); err != nil {
		_ = watcher.Close()
		return nil, err
	}
	m.wg.Go(m.watch)
	return m, nil
}

func (m *Manager) Close() {
	_ = m.watcher.Close()
	m.wg.Wait()
	m.subscribers.Close()
}

func (m *Manager) Subscribe(id string) chan State {
	return m.subscribers.Subscribe(id)
}

func (m *Manager) Unsubscribe(id string, ch chan State) {
	m.subscribers.Unsubscribe(id, ch)
}

func (m *Manager) GetState() State {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.stateLocked()
}

func (m *Manager) stateLocked() State {
	state := State{Crashes: []Crash{}}
	for _, g := range m.groups {
		if !g.dismissed {
			state.Crashes = append(state.Crashes, g.Crash)
		}
	}
	return state
}

// Dismiss drops one crash, or all of them when id is empty.
func (m *Manager) Dismiss(id string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	found := id == ""
	for i := range m.groups {
		if id != "" && m.groups[i].ID != id {
			continue
		}
		found = true
		m.groups[i].dismissed = true
	}
	if !found {
		return errUnknownCrash
	}
	m.saveLocked()
	m.subscribers.PublishLatest(m.stateLocked())
	return nil
}

func (m *Manager) Report(ctx context.Context, id string) (Report, error) {
	m.mu.Lock()
	known := slices.ContainsFunc(m.groups, func(g group) bool { return g.ID == id })
	m.mu.Unlock()
	if !known {
		return Report{}, errUnknownCrash
	}
	m.reportMu.Lock()
	defer m.reportMu.Unlock()
	text, err := waitForReport(ctx, filepath.Join(m.dir, id))
	return Report{Report: text}, err
}

func (m *Manager) watch() {
	for {
		select {
		case event, ok := <-m.watcher.Events:
			if !ok {
				return
			}
			if event.Has(fsnotify.Create) {
				m.handleCreated(filepath.Base(event.Name))
			}
		case err, ok := <-m.watcher.Errors:
			if !ok {
				return
			}
			log.Warnf("Coredump: watch error: %v", err)
		}
	}
}

func (m *Manager) handleCreated(name string) {
	crash, ok := m.parse(name)
	if !ok {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.addLocked(crash) {
		m.subscribers.PublishLatest(m.stateLocked())
	}
}

func (m *Manager) parse(name string) (Crash, bool) {
	crash, uid, ok := parseName(name)
	if !ok || uid != m.uid {
		return Crash{}, false
	}
	addMetadata(&crash, filepath.Join(m.dir, name), m.xattr)
	return crash, true
}

func (m *Manager) scan() error {
	saved, ok := m.load()
	m.mu.Lock()
	defer m.mu.Unlock()
	if !ok {
		m.seen = m.now().UnixMilli()
		m.saveLocked()
		return nil
	}
	m.seen = saved.Seen

	entries, err := os.ReadDir(m.dir)
	if err != nil {
		return err
	}
	oldest := m.now().Add(-maxAge).UnixMilli()
	var crashes []Crash
	for _, entry := range entries {
		crash, ok := m.parse(entry.Name())
		if !ok || crash.Timestamp < oldest || !isSessionProgram(crash) {
			continue
		}
		if crash.Timestamp > saved.Seen || slices.Contains(saved.Pending, crash.ID) {
			crashes = append(crashes, crash)
		}
	}
	slices.SortFunc(crashes, func(a, b Crash) int { return int(a.Timestamp - b.Timestamp) })
	for _, crash := range crashes {
		m.addLocked(crash)
	}
	return nil
}

// isSessionProgram sees through Nix's .<name>-wrapped binaries and the suffix /proc adds once an update replaced the file.
func isSessionProgram(crash Crash) bool {
	name := crash.Comm
	if crash.Exe != "" {
		name = filepath.Base(strings.TrimSuffix(crash.Exe, " (deleted)"))
	}
	name = strings.TrimSuffix(strings.TrimPrefix(name, "."), "-wrapped")
	return slices.Contains(sessionPrograms, name)
}

// addLocked reports whether the visible state changed.
func (m *Manager) addLocked(crash Crash) bool {
	if slices.ContainsFunc(m.groups, func(g group) bool { return g.ID == crash.ID }) {
		return false
	}
	m.seen = max(m.seen, crash.Timestamp)

	for i := range m.groups {
		g := &m.groups[i]
		if g.Exe != crash.Exe || g.Comm != crash.Comm && crash.Exe == "" {
			continue
		}
		if gap := crash.Timestamp - g.Timestamp; max(gap, -gap) > groupWindow.Milliseconds() {
			continue
		}
		g.Count++
		g.Timestamp = max(g.Timestamp, crash.Timestamp)
		if g.dismissed {
			m.saveLocked()
		}
		return !g.dismissed
	}

	m.groups = append(m.groups, group{Crash: crash})
	if len(m.groups) > maxGroups {
		m.groups = slices.Delete(m.groups, 0, 1)
	}
	return true
}

func (m *Manager) load() (savedState, bool) {
	data, err := os.ReadFile(m.statePath)
	if err != nil {
		return savedState{}, false
	}
	var saved savedState
	if err := json.Unmarshal(data, &saved); err != nil || saved.Seen <= 0 {
		return savedState{}, false
	}
	return saved, true
}

func (m *Manager) saveLocked() {
	saved := savedState{Seen: m.seen}
	for _, g := range m.groups {
		if !g.dismissed {
			saved.Pending = append(saved.Pending, g.ID)
		}
	}
	if err := m.save(saved); err != nil {
		log.Warnf("Coredump: saving state failed: %v", err)
	}
}

func (m *Manager) save(saved savedState) error {
	data, err := json.Marshal(saved)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(m.statePath), 0o755); err != nil {
		return err
	}
	tmp := m.statePath + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, m.statePath)
}
