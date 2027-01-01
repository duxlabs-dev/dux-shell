package loginctl

import (
	"context"
	"fmt"
	"os"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/duxlabs-dev/dux-shell/core/internal/systembus"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/godbus/dbus/v5"
)

const (
	// Below logind's default sleep inhibitor delay of 5s.
	maxReconnectDelay = time.Second

	// Above the jitter of reading two clocks.
	missedSuspendThreshold = 100 * time.Millisecond
)

func NewManager(keepLockOnUnlock bool, lockPolicy LockPolicy) (*Manager, error) {
	conn, err := dbus.SystemBus()
	if err != nil {
		return nil, fmt.Errorf("failed to connect to system bus: %w", err)
	}

	m := &Manager{
		state:      &SessionState{},
		stateMutex: sync.RWMutex{},

		stopChan: make(chan struct{}),
		dirty:    make(chan struct{}, 1),

		keepLockOnUnlock: keepLockOnUnlock,
		lockPolicy:       lockPolicy,
	}
	m.handledSuspend.Store(int64(utils.TimeSuspended()))
	m.applyLockPolicy()
	m.setConn(conn)

	if err := m.initialize(); err != nil {
		return nil, err
	}

	if err := m.acquireSleepInhibitor(); err != nil {
		fmt.Fprintf(os.Stderr, "sleep inhibitor unavailable: %v\n", err)
	}

	m.notifierWg.Add(1)
	go m.notifier()

	if err := m.startSignalPump(conn, nil); err != nil {
		m.Close()
		return nil, err
	}
	follower := systembus.Follower{
		Name:     "loginctl",
		MaxDelay: maxReconnectDelay,
		Rebind:   m.rebind,
	}
	m.followWG.Go(func() { follower.Run(conn, m.stopChan) })

	return m, nil
}

func (m *Manager) setConn(conn *dbus.Conn) {
	m.connMu.Lock()
	defer m.connMu.Unlock()
	m.conn = conn
	m.managerObj = conn.Object(dbusDest, dbus.ObjectPath(dbusPath))
}

func (m *Manager) object(path dbus.ObjectPath) dbus.BusObject {
	m.connMu.RLock()
	defer m.connMu.RUnlock()
	return m.conn.Object(dbusDest, path)
}

func (m *Manager) logind() dbus.BusObject {
	m.connMu.RLock()
	defer m.connMu.RUnlock()
	return m.managerObj
}

func (m *Manager) session() dbus.BusObject {
	m.connMu.RLock()
	defer m.connMu.RUnlock()
	return m.sessionObj
}

func (m *Manager) setSessionPath(path dbus.ObjectPath) {
	m.stateMutex.Lock()
	m.state.SessionPath = string(path)
	m.sessionPath = path
	m.stateMutex.Unlock()

	m.connMu.Lock()
	m.sessionObj = m.conn.Object(dbusDest, path)
	m.connMu.Unlock()
}

// The sleep inhibitor is an open fd, so it outlives the connection that took it.
func (m *Manager) rebind(conn *dbus.Conn) error {
	// The old pump may still be handling queued signals, and may need bindMu.
	m.sigWG.Wait()
	m.bindMu.Lock()
	defer m.bindMu.Unlock()

	path, err := getSession(conn.Object(dbusDest, dbusPath), m.state.SessionID)
	if err != nil {
		return fmt.Errorf("failed to get session path: %w", err)
	}
	// Before subscribing, or its signal could undo a lock that came after it.
	if err := m.replayLockedHint(conn.Object(dbusDest, path)); err != nil {
		log.Warnf("loginctl: failed to restore locked hint: %v", err)
	}
	m.setConn(conn)
	m.setSessionPath(path)
	return m.startSignalPump(conn, m.catchUp)
}

func (m *Manager) replayLockedHint(session dbus.BusObject) error {
	for hint := m.missedLockedHint.Load(); hint != nil; hint = m.missedLockedHint.Load() {
		if err := session.Call(dbusSessionInterface+".SetLockedHint", 0, *hint).Err; err != nil {
			return err
		}
		m.missedLockedHint.CompareAndSwap(hint, nil)
	}
	return nil
}

// missedSuspend reports a suspend that no handler has accounted for, once.
func (m *Manager) missedSuspend() bool {
	now := int64(utils.TimeSuspended())
	return time.Duration(now-m.handledSuspend.Swap(now)) > missedSuspendThreshold
}

// lockAfterMissedSuspend never waits for logind, which may not be answering.
func (m *Manager) lockAfterMissedSuspend() {
	if m.missedSuspend() && m.lockBeforeSuspend.Load() && !m.snapshotState().Locked {
		m.lockRequested()
	}
}

// guardOutage stands in for the signal pump until the next one runs.
func (m *Manager) guardOutage(restored <-chan struct{}) {
	ticker := time.NewTicker(maxReconnectDelay)
	defer ticker.Stop()
	for {
		select {
		case <-m.stopChan:
			return
		case <-restored:
			return
		case <-ticker.C:
			m.lockAfterMissedSuspend()
		}
	}
}

// catchUp replays what logind may have signalled while the bus was gone.
func (m *Manager) catchUp() {
	select {
	case <-m.stopChan:
		return
	default:
	}
	m.lockAfterMissedSuspend()
	if err := m.updateSessionState(true); err != nil {
		log.Warnf("loginctl: failed to refresh session state: %v", err)
	}

	var preparing bool
	err := m.logind().Call(dbusPropsInterface+".Get", 0, dbusManagerInterface, "PreparingForSleep").Store(&preparing)
	switch {
	case err != nil:
		log.Warnf("loginctl: failed to read sleep state: %v", err)
	case preparing != m.inSleepCycle.Load():
		m.handlePrepareForSleep(preparing)
	case preparing && m.lockBeforeSuspend.Load() && !m.snapshotState().Locked:
		m.lockOrRequest()
	}

	if !m.inSleepCycle.Load() {
		if err := m.acquireSleepInhibitor(); err != nil {
			log.Warnf("loginctl: sleep inhibitor unavailable: %v", err)
		}
	}
	m.notifySubscribers()
}

func (m *Manager) initialize() error {
	m.initializeFallbackDelay()

	sessionID, sessionPath, err := m.discoverSession()
	if err != nil {
		return fmt.Errorf("failed to get session path: %w", err)
	}

	m.stateMutex.Lock()
	m.state.SessionID = sessionID
	m.stateMutex.Unlock()
	m.setSessionPath(sessionPath)

	if err := m.updateSessionState(false); err != nil {
		return err
	}

	return nil
}

func (m *Manager) discoverSession() (string, dbus.ObjectPath, error) {
	// 1. Explicit XDG_SESSION_ID
	if id := os.Getenv("XDG_SESSION_ID"); id != "" {
		if path, err := m.getSession(id); err == nil {
			fmt.Fprintf(os.Stderr, "loginctl: using XDG_SESSION_ID=%s\n", id)
			return id, path, nil
		}
	}

	// 2. PID-based lookup (works when caller is inside a session cgroup)
	if id, path, err := m.getSessionByPID(uint32(os.Getpid())); err == nil {
		fmt.Fprintf(os.Stderr, "loginctl: found session %s via PID\n", id)
		return id, path, nil
	}

	// 3. User's primary display session (handles UWSM and similar)
	if id, path, err := m.getUserDisplaySession(); err == nil {
		fmt.Fprintf(os.Stderr, "loginctl: found session %s via User.Display\n", id)
		return id, path, nil
	}

	// 4. Score all sessions for current UID
	if id, path, err := m.findBestSession(); err == nil {
		fmt.Fprintf(os.Stderr, "loginctl: found session %s via ListSessions scoring\n", id)
		return id, path, nil
	}

	// 5. Last resort: "self"
	path, err := m.getSession("self")
	if err != nil {
		return "", "", fmt.Errorf("%w", err)
	}
	return "self", path, nil
}

func (m *Manager) getSession(id string) (dbus.ObjectPath, error) {
	return getSession(m.logind(), id)
}

func getSession(logind dbus.BusObject, id string) (dbus.ObjectPath, error) {
	var out dbus.ObjectPath
	err := logind.Call(dbusManagerInterface+".GetSession", 0, id).Store(&out)
	if err != nil {
		return "", err
	}
	return out, nil
}

func (m *Manager) getSessionByPID(pid uint32) (string, dbus.ObjectPath, error) {
	var path dbus.ObjectPath
	if err := m.logind().Call(dbusManagerInterface+".GetSessionByPID", 0, pid).Store(&path); err != nil {
		return "", "", err
	}

	sessionObj := m.object(path)
	var id dbus.Variant
	if err := sessionObj.Call(dbusPropsInterface+".Get", 0, dbusSessionInterface, "Id").Store(&id); err != nil {
		return "", "", err
	}
	return id.Value().(string), path, nil
}

func (m *Manager) getUserDisplaySession() (string, dbus.ObjectPath, error) {
	uid := uint32(os.Getuid())

	var userPath dbus.ObjectPath
	if err := m.logind().Call(dbusManagerInterface+".GetUser", 0, uid).Store(&userPath); err != nil {
		return "", "", err
	}

	userObj := m.object(userPath)
	var display dbus.Variant
	if err := userObj.Call(dbusPropsInterface+".Get", 0, dbusUserInterface, "Display").Store(&display); err != nil {
		return "", "", err
	}

	pair, ok := display.Value().([]any)
	if !ok || len(pair) < 2 {
		return "", "", fmt.Errorf("unexpected Display format")
	}

	sessionID, _ := pair[0].(string)
	sessionPath, _ := pair[1].(dbus.ObjectPath)
	if sessionID == "" || sessionPath == "" {
		return "", "", fmt.Errorf("empty Display session")
	}

	return sessionID, sessionPath, nil
}

type sessionCandidate struct {
	id   string
	path dbus.ObjectPath
}

func (m *Manager) findBestSession() (string, dbus.ObjectPath, error) {
	// ListSessions returns a(susso): [][]any where each entry is [id, uid, name, seat, path]
	var raw [][]any
	if err := m.logind().Call(dbusManagerInterface+".ListSessions", 0).Store(&raw); err != nil {
		return "", "", err
	}

	uid := uint32(os.Getuid())
	var candidates []sessionCandidate
	for _, entry := range raw {
		if len(entry) < 5 {
			continue
		}
		entryUID, _ := entry[1].(uint32)
		if entryUID != uid {
			continue
		}
		id, _ := entry[0].(string)
		path, _ := entry[4].(dbus.ObjectPath)
		if id != "" && path != "" {
			candidates = append(candidates, sessionCandidate{id: id, path: path})
		}
	}
	if len(candidates) == 0 {
		return "", "", fmt.Errorf("no sessions for uid %d", uid)
	}

	bestScore := -1
	var best sessionCandidate
	for _, c := range candidates {
		score := m.scoreSession(c.path)
		if score > bestScore {
			bestScore = score
			best = c
		}
	}
	if bestScore < 0 {
		return "", "", fmt.Errorf("no viable session found")
	}
	return best.id, best.path, nil
}

func (m *Manager) scoreSession(path dbus.ObjectPath) int {
	obj := m.object(path)
	var props map[string]dbus.Variant
	if err := obj.Call(dbusPropsInterface+".GetAll", 0, dbusSessionInterface).Store(&props); err != nil {
		return -1
	}

	getStr := func(key string) string {
		if v, ok := props[key]; ok {
			if s, ok := v.Value().(string); ok {
				return s
			}
		}
		return ""
	}
	getBool := func(key string) bool {
		if v, ok := props[key]; ok {
			if b, ok := v.Value().(bool); ok {
				return b
			}
		}
		return false
	}
	getUint32 := func(key string) uint32 {
		if v, ok := props[key]; ok {
			if u, ok := v.Value().(uint32); ok {
				return u
			}
		}
		return 0
	}

	class := getStr("Class")
	if class != "user" {
		return -1
	}
	if getBool("Remote") {
		return -1
	}

	score := 0

	if getBool("Active") {
		score += 100
	}

	switch getStr("Type") {
	case "wayland", "x11":
		score += 80
	case "tty":
		score += 10
	}

	if v, ok := props["Seat"]; ok {
		if seatArr, ok := v.Value().([]any); ok && len(seatArr) >= 1 {
			if seat, ok := seatArr[0].(string); ok && seat != "" {
				score += 40
				if seat == "seat0" {
					score += 10
				}
			}
		}
	}

	if getUint32("VTNr") > 0 {
		score += 20
	}

	return score
}

func (m *Manager) refreshSessionBinding() error {
	m.bindMu.Lock()
	defer m.bindMu.Unlock()

	m.connMu.RLock()
	conn := m.conn
	m.connMu.RUnlock()
	if conn == nil {
		return fmt.Errorf("manager not fully initialized")
	}

	sessionPath, err := m.getSession(m.state.SessionID)
	if err != nil {
		return fmt.Errorf("failed to get session path: %w", err)
	}

	currentPath := m.currentSessionPath()
	if sessionPath == currentPath {
		return nil
	}

	// Only the rules move. The pump may be the caller, so it cannot be restarted here.
	if err := systembus.AddMatches(conn, sessionMatchRules(sessionPath)); err != nil {
		return err
	}
	systembus.RemoveMatches(conn, sessionMatchRules(currentPath))
	m.setSessionPath(sessionPath)

	return m.updateSessionState(true)
}

func (m *Manager) currentSessionPath() dbus.ObjectPath {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	return m.sessionPath
}

// keepLocked ignores a clear LockedHint, which also means the locker has not set it yet.
func (m *Manager) updateSessionState(keepLocked bool) error {
	ctx := context.Background()
	props, err := m.getSessionProperties(ctx)
	if err != nil {
		return err
	}

	m.stateMutex.Lock()
	defer m.stateMutex.Unlock()

	m.state.Active = dbusutil.GetOr(props, "Active", m.state.Active)
	m.state.IdleHint = dbusutil.GetOr(props, "IdleHint", m.state.IdleHint)
	m.state.IdleSinceHint = dbusutil.GetOr(props, "IdleSinceHint", m.state.IdleSinceHint)
	if lockedHint, ok := dbusutil.Get[bool](props, "LockedHint"); ok {
		m.state.LockedHint = lockedHint
		m.state.Locked = lockedHint || (keepLocked && m.state.Locked)
	}
	m.state.SessionType = dbusutil.GetOr(props, "Type", m.state.SessionType)
	m.state.SessionClass = dbusutil.GetOr(props, "Class", m.state.SessionClass)
	if v, ok := props["User"]; ok {
		if userArr, ok := v.Value().([]any); ok && len(userArr) >= 1 {
			if uid, ok := userArr[0].(uint32); ok {
				m.state.User = uid
			}
		}
	}
	m.state.UserName = dbusutil.GetOr(props, "Name", m.state.UserName)
	m.state.RemoteHost = dbusutil.GetOr(props, "RemoteHost", m.state.RemoteHost)
	m.state.Service = dbusutil.GetOr(props, "Service", m.state.Service)
	m.state.TTY = dbusutil.GetOr(props, "TTY", m.state.TTY)
	m.state.Display = dbusutil.GetOr(props, "Display", m.state.Display)
	m.state.Remote = dbusutil.GetOr(props, "Remote", m.state.Remote)
	if v, ok := props["Seat"]; ok {
		if seatArr, ok := v.Value().([]any); ok && len(seatArr) >= 1 {
			if seatID, ok := seatArr[0].(string); ok {
				m.state.Seat = seatID
			}
		}
	}
	m.state.VTNr = dbusutil.GetOr(props, "VTNr", m.state.VTNr)

	return nil
}

func (m *Manager) getSessionProperties(ctx context.Context) (map[string]dbus.Variant, error) {
	var props map[string]dbus.Variant
	err := m.session().CallWithContext(ctx, dbusPropsInterface+".GetAll", 0, dbusSessionInterface).Store(&props)
	if err != nil {
		return nil, err
	}
	return props, nil
}

func (m *Manager) acquireSleepInhibitor() error {
	if !m.sleepInhibitorEnabled.Load() {
		return nil
	}

	m.inhibitMu.Lock()
	defer m.inhibitMu.Unlock()

	if m.inhibitFile != nil {
		return nil
	}

	if m.logind() == nil {
		return fmt.Errorf("manager object not available")
	}

	file, err := m.inhibit("sleep", "Dux Modular Shell", "Lock before suspend", "delay")
	if err != nil {
		return err
	}

	m.inhibitFile = file
	return nil
}

func (m *Manager) inhibit(what, who, why, mode string) (*os.File, error) {
	var fd dbus.UnixFD
	err := m.logind().Call(dbusManagerInterface+".Inhibit", 0, what, who, why, mode).Store(&fd)
	if err != nil {
		return nil, err
	}
	return os.NewFile(uintptr(fd), "inhibit"), nil
}

func (m *Manager) releaseSleepInhibitor() {
	m.inhibitMu.Lock()
	f := m.inhibitFile
	m.inhibitFile = nil
	m.inhibitMu.Unlock()
	if f != nil {
		f.Close()
	}
}

func (m *Manager) releaseForCycle(id uint64) {
	if !m.inSleepCycle.Load() || m.sleepCycleID.Load() != id {
		return
	}
	m.releaseSleepInhibitor()
}

func (m *Manager) initializeFallbackDelay() {
	var maxDelayUSec uint64
	err := m.logind().Call(
		dbusPropsInterface+".Get",
		0,
		dbusManagerInterface,
		"InhibitDelayMaxUSec",
	).Store(&maxDelayUSec)

	if err != nil {
		m.fallbackDelay = 2 * time.Second
		return
	}

	maxDelay := time.Duration(maxDelayUSec) * time.Microsecond
	computed := (maxDelay * 8) / 10

	if computed < 2*time.Second {
		m.fallbackDelay = 2 * time.Second
	} else if computed > 4*time.Second {
		m.fallbackDelay = 4 * time.Second
	} else {
		m.fallbackDelay = computed
	}
}

func (m *Manager) newLockerReadyCh() chan struct{} {
	m.lockerReadyChMu.Lock()
	defer m.lockerReadyChMu.Unlock()
	if m.lockerReadyCh != nil {
		close(m.lockerReadyCh)
	}
	m.lockerReadyCh = make(chan struct{})
	return m.lockerReadyCh
}

func (m *Manager) signalLockerReady() {
	m.lockerReadyChMu.Lock()
	ch := m.lockerReadyCh
	if ch != nil {
		close(ch)
		m.lockerReadyCh = nil
	}
	m.lockerReadyChMu.Unlock()
}

func (m *Manager) snapshotState() SessionState {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	return *m.state
}

func stateChangedMeaningfully(old, new *SessionState) bool {
	if old.Locked != new.Locked {
		return true
	}
	if old.LockRequests != new.LockRequests {
		return true
	}
	if old.LockedHint != new.LockedHint {
		return true
	}
	if old.Active != new.Active {
		return true
	}
	if old.IdleHint != new.IdleHint {
		return true
	}
	if old.PreparingForSleep != new.PreparingForSleep {
		return true
	}
	return false
}

func (m *Manager) GetState() SessionState {
	return m.snapshotState()
}

func (m *Manager) Subscribe(id string) chan SessionState {
	return m.subscribers.Subscribe(id)
}

func (m *Manager) Unsubscribe(id string, ch chan SessionState) {
	m.subscribers.Unsubscribe(id, ch)
}

func (m *Manager) notifier() {
	defer m.notifierWg.Done()
	pubsub.RunDebouncedNotifier(pubsub.DebouncedConfig[SessionState]{
		MinGap:   100 * time.Millisecond,
		Stop:     m.stopChan,
		Dirty:    m.dirty,
		Snapshot: m.snapshotState,
		Changed:  stateChangedMeaningfully,
		Broker:   &m.subscribers,
	})
}

func (m *Manager) notifySubscribers() {
	select {
	case m.dirty <- struct{}{}:
	default:
	}
}

func sessionMatchRules(path dbus.ObjectPath) [][]dbus.MatchOption {
	return [][]dbus.MatchOption{
		{dbus.WithMatchObjectPath(path), dbus.WithMatchInterface(dbusPropsInterface), dbus.WithMatchMember("PropertiesChanged")},
		{dbus.WithMatchObjectPath(path), dbus.WithMatchInterface(dbusSessionInterface), dbus.WithMatchMember("Lock")},
		{dbus.WithMatchObjectPath(path), dbus.WithMatchInterface(dbusSessionInterface), dbus.WithMatchMember("Unlock")},
	}
}

func matchRules(sessionPath dbus.ObjectPath) [][]dbus.MatchOption {
	return append(sessionMatchRules(sessionPath),
		[]dbus.MatchOption{dbus.WithMatchObjectPath(dbus.ObjectPath(dbusPath)), dbus.WithMatchInterface(dbusManagerInterface), dbus.WithMatchMember("PrepareForSleep")},
		[]dbus.MatchOption{dbus.WithMatchObjectPath("/org/freedesktop/DBus"), dbus.WithMatchInterface("org.freedesktop.DBus"), dbus.WithMatchMember("NameOwnerChanged"), dbus.WithMatchArg(0, dbusDest)},
	)
}

// before runs on the pump goroutine ahead of the first signal.
func (m *Manager) startSignalPump(conn *dbus.Conn, before func()) error {
	signals, err := systembus.Subscribe(conn, matchRules(m.currentSessionPath()))
	if err != nil {
		return err
	}
	if m.restored != nil {
		close(m.restored)
	}
	m.sigWG.Go(func() {
		if before != nil {
			before()
		}
		systembus.Pump(conn, signals, m.stopChan, m.handleDBusSignal)

		restored := make(chan struct{})
		m.restored = restored
		m.outageWG.Go(func() { m.guardOutage(restored) })
	})
	return nil
}

func (m *Manager) Close() {
	close(m.stopChan)
	m.notifierWg.Wait()
	m.followWG.Wait()
	m.sigWG.Wait()
	m.outageWG.Wait()
	m.signalLockerReady()
	m.connMu.RLock()
	conn := m.conn
	m.connMu.RUnlock()
	if conn != nil {
		systembus.RemoveMatches(conn, matchRules(m.currentSessionPath()))
	}

	m.releaseSleepInhibitor()
	m.releaseKeepAwake()

	m.subscribers.Close()
}
