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
	"syscall"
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
	groupWindow = 7500 * time.Millisecond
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
	// Blocks until the crash is in the journal, and fails with DeadlineExceeded when that takes too long
	cmdline    func(ctx context.Context, path string) (string, error)
	cmdlines   func(ctx context.Context, paths []string) map[string]string
	debuginfod string
}

// group stays listed after dismissal so late dumps of the same burst do not report it again.
type group struct {
	Crash
	dismissed   bool
	dismissedAt int64
}

// accepts is false for a crash after the dismissal, such as of an app the user reopened.
func (g *group) accepts(crash Crash) bool {
	if !sameBurst(g.Crash, crash) {
		return false
	}
	return !g.dismissed || crash.Timestamp < g.dismissedAt/1000*1000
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
	reportCancel  context.CancelFunc

	// Crashes waiting for their command line
	unchecked chan Crash
	stop      context.CancelFunc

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
		cmdlines:   readCmdlines,
		debuginfod: availableDebuginfod(),
	})
}

func newManager(opts options) (*Manager, error) {
	watcher, err := fsnotify.NewWatcher()
	if err != nil {
		return nil, err
	}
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
	m.CancelReport()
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
		if m.groups[i].dismissed {
			continue
		}
		m.groups[i].dismissed = true
		m.groups[i].dismissedAt = m.now().UnixMilli()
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
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	m.replaceCancel(&m.reportCancel, cancel)
	text, err := waitForReport(ctx, filepath.Join(m.dir, id), reportDelay-m.age(crash))
	return Report{Report: text}, err
}

func (m *Manager) CancelReport() {
	m.replaceCancel(&m.reportCancel, nil)
}

func (m *Manager) age(crash Crash) time.Duration {
	return m.now().Sub(time.UnixMilli(crash.Timestamp))
}

func (m *Manager) replaceCancel(current *context.CancelFunc, next context.CancelFunc) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if *current != nil {
		(*current)()
	}
	*current = next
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
func (m *Manager) History(ctx context.Context) (History, error) {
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
	return History{Crashes: m.mergeBursts(ctx, newestBursts(stored))}, nil
}

func newestBursts(crashes []Crash) [][]Crash {
	slices.SortFunc(crashes, byTime)
	var bursts [][]Crash
	for _, crash := range crashes {
		i := slices.IndexFunc(bursts, func(burst []Crash) bool { return sameBurst(burst[len(burst)-1], crash) })
		if i < 0 {
			bursts = append(bursts, []Crash{crash})
			continue
		}
		bursts[i] = append(bursts[i], crash)
	}
	slices.SortFunc(bursts, func(a, b []Crash) int { return byTime(b[len(b)-1], a[len(a)-1]) })
	return bursts[:min(len(bursts), maxHistory)]
}

func (m *Manager) mergeBursts(ctx context.Context, bursts [][]Crash) []Crash {
	var paths []string
	for _, burst := range bursts {
		for _, crash := range burst {
			if len(burst) > 1 || crash.Interpreter {
				paths = append(paths, filepath.Join(m.dir, crash.ID))
			}
		}
	}
	var cmdlines map[string]string
	if len(paths) > 0 {
		cmdlines = m.cmdlines(ctx, paths)
	}

	// Only the command lines tell the apps of one interpreter apart, so group again with them.
	listed := slices.Concat(bursts...)
	for i := range listed {
		addScript(&listed[i], cmdlines[filepath.Join(m.dir, listed[i].ID)])
	}
	bursts = newestBursts(listed)

	crashes := make([]Crash, 0, len(bursts))
	for _, burst := range bursts {
		main := slices.IndexFunc(burst, func(c Crash) bool { return !isHelper(cmdlines[filepath.Join(m.dir, c.ID)]) })
		crash := burst[max(main, 0)]
		crash.Count = len(burst)
		crash.Timestamp = burst[len(burst)-1].Timestamp
		crashes = append(crashes, crash)
	}
	return crashes
}

func byTime(a, b Crash) int {
	return cmp.Compare(a.Timestamp, b.Timestamp)
}

func sameBurst(a, b Crash) bool {
	if a.Exe != b.Exe || a.Script != b.Script || a.Comm != b.Comm && a.Exe == "" {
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
	if isQuit(crash) {
		m.publish()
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
	if !crash.Interpreter && m.isGrouped(crash) {
		m.add(crash)
		return
	}
	cmdline, err := m.cmdline(ctx, filepath.Join(m.dir, crash.ID))
	if ctx.Err() != nil {
		return
	}
	if errors.Is(err, context.DeadlineExceeded) {
		m.checkLater(crash)
		return
	}
	if isHelper(cmdline) {
		m.publish()
		return
	}
	addScript(&crash, cmdline)
	m.add(crash)
}

// checkLater lets other crashes go first, and leaves one that never reaches the journal to the history.
func (m *Manager) checkLater(crash Crash) {
	if m.age(crash) >= reportDelay {
		m.publish()
		return
	}
	select {
	case m.unchecked <- crash:
	default:
		m.publish()
	}
}

func (m *Manager) isGrouped(crash Crash) bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return slices.ContainsFunc(m.groups, func(g group) bool { return g.accepts(crash) })
}

func (m *Manager) add(crash Crash) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.addLocked(crash)
	m.subscribers.PublishLatest(m.stateLocked())
}

// publish also tells clients to refresh the history, so it is needed for crashes that are not reported.
func (m *Manager) publish() {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.subscribers.PublishLatest(m.stateLocked())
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
		if !ok || crash.Timestamp < oldest || isQuit(crash) || !isSessionProgram(crash) {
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

// isQuit is true for programs the user quit with Ctrl+\, which dumps core too.
func isQuit(crash Crash) bool {
	return crash.Signal == int(syscall.SIGQUIT)
}

func isSessionProgram(crash Crash) bool {
	return slices.Contains(sessionPrograms, programName(crash))
}

// programName sees through Nix's .<name>-wrapped binaries and the suffix /proc adds once an update replaced the file.
func programName(crash Crash) string {
	name := crash.Comm
	if crash.Exe != "" {
		name = filepath.Base(strings.TrimSuffix(crash.Exe, " (deleted)"))
	}
	return strings.TrimSuffix(strings.TrimPrefix(name, "."), "-wrapped")
}

func (m *Manager) addLocked(crash Crash) {
	if slices.ContainsFunc(m.groups, func(g group) bool { return g.ID == crash.ID }) {
		return
	}
	m.seen = max(m.seen, crash.Timestamp)

	for i := range m.groups {
		g := &m.groups[i]
		if !g.accepts(crash) {
			continue
		}
		g.Count++
		g.Timestamp = max(g.Timestamp, crash.Timestamp)
		if g.dismissed {
			m.saveLocked()
		}
		return
	}

	m.groups = append(m.groups, group{Crash: crash})
	if len(m.groups) > maxGroups {
		m.groups = slices.Delete(m.groups, 0, 1)
	}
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
