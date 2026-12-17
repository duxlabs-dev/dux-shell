// Package coredump reports the user's crashed programs from the files systemd-coredump stores.
package coredump

import (
	"cmp"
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
	maxGroups  = 32
	maxHistory = 30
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
	// Blocks until the crash is in the journal, empty when it never shows up
	cmdline func(ctx context.Context, path string) string
	// Server URLs, empty when symbols cannot be looked up
	debuginfod string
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

	symbolsCancel context.CancelFunc

	// Crashes waiting for their command line
	unchecked chan Crash
	stop      context.CancelFunc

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
		dir:        dumpDir,
		statePath:  filepath.Join(utils.XDGStateHome(), "dms", "coredump.json"),
		uid:        os.Getuid(),
		now:        time.Now,
		xattr:      readXattr,
		cmdline:    waitForCmdline,
		debuginfod: availableDebuginfod(),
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
	m := &Manager{options: opts, watcher: watcher, unchecked: make(chan Crash, maxGroups)}
	if err := m.scan(); err != nil {
		_ = watcher.Close()
		return nil, err
	}
	ctx, cancel := context.WithCancel(context.Background())
	m.stop = cancel
	m.wg.Go(func() { m.watch(ctx) })
	m.wg.Go(func() { m.checkCrashes(ctx) })
	return m, nil
}

func (m *Manager) Close() {
	m.CancelSymbols()
	m.stop()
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
	state := State{Crashes: []Crash{}, Debuginfod: m.debuginfod != ""}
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
	if !known && !m.isStored(id) {
		return Report{}, errUnknownCrash
	}
	crash, _, _ := parseName(id)
	wait := m.now().Sub(time.UnixMilli(crash.Timestamp)) < reportDelay
	m.reportMu.Lock()
	defer m.reportMu.Unlock()
	text, err := waitForReport(ctx, filepath.Join(m.dir, id), wait)
	return Report{Report: text}, err
}

// isStored reports whether id names one of the user's dumps, which the history lists without tracking.
func (m *Manager) isStored(id string) bool {
	_, uid, ok := parseName(id)
	if !ok || uid != m.uid || filepath.Base(id) != id {
		return false
	}
	_, err := os.Lstat(filepath.Join(m.dir, id))
	return err == nil
}

// History lists the stored dumps, newest first.
func (m *Manager) History() (History, error) {
	entries, err := os.ReadDir(m.dir)
	if err != nil {
		return History{}, err
	}
	var stored []Crash
	for _, entry := range entries {
		if crash, ok := m.parse(entry.Name()); ok {
			stored = append(stored, crash)
		}
	}
	slices.SortFunc(stored, byTime)

	crashes := []Crash{}
	for _, crash := range stored {
		i := slices.IndexFunc(crashes, func(c Crash) bool { return sameBurst(c, crash) })
		if i < 0 {
			crashes = append(crashes, crash)
			continue
		}
		crashes[i].Count++
		crashes[i].Timestamp = crash.Timestamp
	}
	slices.SortFunc(crashes, func(a, b Crash) int { return byTime(b, a) })
	return History{Crashes: crashes[:min(len(crashes), maxHistory)]}, nil
}

func byTime(a, b Crash) int {
	return cmp.Compare(a.Timestamp, b.Timestamp)
}

func sameBurst(a, b Crash) bool {
	if a.Exe != b.Exe || a.Comm != b.Comm && a.Exe == "" {
		return false
	}
	gap := a.Timestamp - b.Timestamp
	return max(gap, -gap) <= groupWindow.Milliseconds()
}

func (m *Manager) watch(ctx context.Context) {
	for {
		select {
		case event, ok := <-m.watcher.Events:
			if !ok {
				return
			}
			if event.Has(fsnotify.Create) {
				m.handleCreated(ctx, filepath.Base(event.Name))
			}
		case err, ok := <-m.watcher.Errors:
			if !ok {
				return
			}
			log.Warnf("Coredump: watch error: %v", err)
		}
	}
}

func (m *Manager) handleCreated(ctx context.Context, name string) {
	crash, ok := m.parse(name)
	if !ok {
		return
	}
	if isSessionProgram(crash) {
		m.add(crash)
		return
	}
	select {
	case m.unchecked <- crash:
	case <-ctx.Done():
	}
}

// checkCrashes goes one by one, so a crash loop never runs more than one journal lookup.
func (m *Manager) checkCrashes(ctx context.Context) {
	for {
		select {
		case crash := <-m.unchecked:
			m.check(ctx, crash)
		case <-ctx.Done():
			return
		}
	}
}

// check leaves helper processes to the history: the app survives them, or its main process dumps too.
func (m *Manager) check(ctx context.Context, crash Crash) {
	if !m.isGrouped(crash) && isHelper(m.cmdline(ctx, filepath.Join(m.dir, crash.ID))) {
		return
	}
	if ctx.Err() == nil {
		m.add(crash)
	}
}

func (m *Manager) isGrouped(crash Crash) bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return slices.ContainsFunc(m.groups, func(g group) bool { return sameBurst(g.Crash, crash) })
}

func (m *Manager) add(crash Crash) {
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
	slices.SortFunc(crashes, byTime)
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
		if !sameBurst(g.Crash, crash) {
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
