package freedesktop

import (
	"context"
	"errors"
	"fmt"
	"os"
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/godbus/dbus/v5"
)

const portalCallTimeout = 2 * time.Second

func NewManager() (*Manager, error) {
	_, systemErr := dbus.SystemBus()
	sessionConn, sessionErr := dbus.SessionBus()
	if systemErr != nil && sessionErr != nil {
		return nil, fmt.Errorf("failed to connect to system or session bus: %w", errors.Join(systemErr, sessionErr))
	}
	if systemErr != nil {
		log.Warnf("Accounts service unavailable: %v", systemErr)
	}
	if sessionErr != nil {
		sessionConn = nil
	}

	m := &Manager{
		state: &FreedeskState{
			Accounts:    AccountsState{},
			Settings:    SettingsState{},
			Screensaver: ScreensaverState{},
		},
		stateMutex:  sync.RWMutex{},
		motionSeen:  map[string]motionSourceState{},
		sessionConn: sessionConn,
		currentUID:  uint64(os.Getuid()),
	}

	m.initializeAccounts()
	m.initializeSettings()
	m.initializeScreensaver()

	return m, nil
}

// SystemBus redials a lost connection, so the object is looked up per call.
func (m *Manager) accountsObject(path dbus.ObjectPath) (dbus.BusObject, error) {
	// Only tests set systemConn.
	if m.systemConn != nil {
		return m.systemConn.Object(dbusAccountsDest, path), nil
	}
	conn, err := dbus.SystemBus()
	if err != nil {
		return nil, fmt.Errorf("no system bus connection: %w", err)
	}
	return conn.Object(dbusAccountsDest, path), nil
}

func (m *Manager) accountsUser() (dbus.BusObject, error) {
	if !m.state.Accounts.Available {
		return nil, fmt.Errorf("accounts service not available")
	}
	// Only tests set accountsObj.
	if m.accountsObj != nil {
		return m.accountsObj, nil
	}
	return m.accountsObject(dbus.ObjectPath(m.state.Accounts.UserPath))
}

func (m *Manager) initializeAccounts() error {
	var userPath dbus.ObjectPath
	accountsManager, err := m.accountsObject(dbusAccountsPath)
	if err == nil {
		err = accountsManager.Call(dbusAccountsInterface+".FindUserById", 0, int64(m.currentUID)).Store(&userPath)
	}
	if err != nil {
		m.stateMutex.Lock()
		m.state.Accounts.Available = false
		m.stateMutex.Unlock()
		return err
	}

	m.stateMutex.Lock()
	m.state.Accounts.Available = true
	m.state.Accounts.UserPath = string(userPath)
	m.state.Accounts.UID = m.currentUID
	m.stateMutex.Unlock()

	if err := m.updateAccountsState(); err != nil {
		return fmt.Errorf("failed to update accounts state: %w", err)
	}

	return nil
}

func (m *Manager) initializeSettings() error {
	if m.sessionConn == nil {
		m.stateMutex.Lock()
		m.state.Settings.Available = false
		m.stateMutex.Unlock()
		return fmt.Errorf("no session bus connection")
	}

	m.settingsObj = m.sessionConn.Object(dbusPortalDest, dbus.ObjectPath(dbusPortalPath))

	_, _, err := m.readUnrecorded(dbusPortalDest, portalAppearanceNamespace, portalColorSchemeKey)
	if err != nil {
		m.stateMutex.Lock()
		m.state.Settings.Available = false
		m.stateMutex.Unlock()
		return err
	}

	m.stateMutex.Lock()
	m.state.Settings.Available = true
	m.stateMutex.Unlock()

	// Subscribed before the reads, so a change made while they run is not lost.
	signals := m.subscribeSettingsChanges()
	err = m.updateSettingsState(true)
	m.readSystemMotion()
	m.readSystemIconTheme(dbusPortalDest)
	if signals != nil {
		go m.watchSettingsChanges(signals)
	}
	if err != nil {
		return fmt.Errorf("failed to update settings state: %w", err)
	}

	return nil
}

// ExpectColorSchemeEcho registers a self-write so the watcher swallows its SettingChanged echo instead of forwarding it as an external change.
func (m *Manager) ExpectColorSchemeEcho(scheme string) {
	var value uint32
	switch scheme {
	case "prefer-dark":
		value = 1
	case "prefer-light":
		value = 2
	}
	m.selfEchoMu.Lock()
	m.selfEchoes = append(m.selfEchoes, colorSchemeEcho{value: value, expires: time.Now().Add(10 * time.Second)})
	m.selfEchoMu.Unlock()
}

func (m *Manager) consumeSelfEcho(value uint32) bool {
	m.selfEchoMu.Lock()
	defer m.selfEchoMu.Unlock()

	now := time.Now()
	kept := m.selfEchoes[:0]
	consumed := false
	for _, echo := range m.selfEchoes {
		if now.After(echo.expires) {
			continue
		}
		if !consumed && echo.value == value {
			consumed = true
			continue
		}
		kept = append(kept, echo)
	}
	m.selfEchoes = kept
	return consumed
}

func settingChangedMatch() []dbus.MatchOption {
	return []dbus.MatchOption{
		dbus.WithMatchSender(dbusPortalDest),
		dbus.WithMatchObjectPath(dbusPortalPath),
		dbus.WithMatchInterface(dbusPortalSettingsInterface),
		dbus.WithMatchMember("SettingChanged"),
	}
}

func portalOwnerMatch() []dbus.MatchOption {
	return []dbus.MatchOption{
		dbus.WithMatchSender(dbusBusName),
		dbus.WithMatchInterface(dbusBusName),
		dbus.WithMatchMember("NameOwnerChanged"),
		dbus.WithMatchArg(0, dbusPortalDest),
	}
}

func (m *Manager) subscribeSettingsChanges() chan *dbus.Signal {
	if m.sessionConn == nil {
		return nil
	}
	conn := m.sessionConn

	if err := conn.AddMatchSignal(settingChangedMatch()...); err != nil {
		log.Warnf("Failed to watch portal settings changes: %v", err)
		return nil
	}
	if err := conn.AddMatchSignal(portalOwnerMatch()...); err != nil {
		log.Warnf("Failed to watch the settings portal owner: %v", err)
	}

	signals := make(chan *dbus.Signal, 64)
	m.stateMutex.Lock()
	m.settingsSignals = signals
	m.stateMutex.Unlock()
	conn.Signal(signals)

	ctx, cancel := context.WithTimeout(context.Background(), portalCallTimeout)
	defer cancel()
	var owner string
	if err := conn.BusObject().CallWithContext(ctx, dbusBusName+".GetNameOwner", 0, dbusPortalDest).Store(&owner); err != nil {
		log.Warnf("Failed to look up the settings portal owner: %v", err)
	}
	m.portalOwner = owner
	return signals
}

func (m *Manager) watchSettingsChanges(signals chan *dbus.Signal) {
	for sig := range signals {
		m.handlePortalSignal(sig)
	}
}

func (m *Manager) handlePortalSignal(sig *dbus.Signal) {
	if owner, ok := portalOwnerChange(sig); ok {
		m.adoptPortalOwner(owner)
		return
	}
	namespace, key, variant, ok := m.portalSetting(sig)
	if !ok || m.coveredByRead(namespace, key, sig.Sequence) {
		return
	}

	if source, ok := findMotionSource(namespace, key); ok {
		m.handleMotionChange(source, variant)
		return
	}
	if namespace == gnomeInterfaceSchema && key == gnomeIconThemeKey {
		m.handleIconThemeChange(variant)
		return
	}
	if namespace == portalAppearanceNamespace && key == portalColorSchemeKey {
		m.handleColorSchemeChange(variant)
	}
}

// The session connection is shared, so its channel also carries other senders' signals.
func (m *Manager) portalSetting(sig *dbus.Signal) (namespace, key string, variant dbus.Variant, ok bool) {
	if sig.Name != dbusPortalSettingsInterface+".SettingChanged" || sig.Path != dbusPortalPath {
		return "", "", dbus.Variant{}, false
	}
	if m.portalOwner == "" || sig.Sender != m.portalOwner {
		return "", "", dbus.Variant{}, false
	}
	if len(sig.Body) < 3 {
		return "", "", dbus.Variant{}, false
	}
	namespace, _ = sig.Body[0].(string)
	key, _ = sig.Body[1].(string)
	variant, ok = sig.Body[2].(dbus.Variant)
	return namespace, key, variant, ok
}

func portalOwnerChange(sig *dbus.Signal) (string, bool) {
	if sig.Name != dbusBusName+".NameOwnerChanged" || sig.Sender != dbusBusName || len(sig.Body) < 3 {
		return "", false
	}
	name, _ := sig.Body[0].(string)
	owner, ok := sig.Body[2].(string)
	if !ok || name != dbusPortalDest {
		return "", false
	}
	return owner, true
}

// For a read whose value is applied the way a notice would be.
func (m *Manager) readSetting(dest, namespace, key string) (dbus.Variant, error) {
	variant, sequence, err := m.readUnrecorded(dest, namespace, key)
	if err == nil {
		m.recordRead(namespace, key, sequence)
	}
	return variant, err
}

// Notices received before a read's reply are already in its value, so the watcher skips them.
func (m *Manager) recordRead(namespace, key string, sequence dbus.Sequence) {
	m.stateMutex.Lock()
	defer m.stateMutex.Unlock()
	if m.settingReads == nil {
		m.settingReads = map[string]dbus.Sequence{}
	}
	m.settingReads[namespace+"/"+key] = sequence
}

func (m *Manager) readUnrecorded(dest, namespace, key string) (dbus.Variant, dbus.Sequence, error) {
	if m.readPortal != nil {
		return m.readPortal(dest, namespace, key)
	}
	ctx, cancel := context.WithTimeout(context.Background(), portalCallTimeout)
	defer cancel()
	var variant dbus.Variant
	call := m.sessionConn.Object(dest, dbus.ObjectPath(dbusPortalPath)).CallWithContext(ctx, dbusPortalSettingsInterface+".ReadOne", 0, namespace, key)
	err := call.Store(&variant)
	return variant, call.ResponseSequence, err
}

func (m *Manager) coveredByRead(namespace, key string, sequence dbus.Sequence) bool {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	read, ok := m.settingReads[namespace+"/"+key]
	return ok && sequence != dbus.NoSequence && sequence < read
}

func (m *Manager) handleColorSchemeChange(variant dbus.Variant) {
	colorScheme, ok := dbusutil.As[uint32](variant)
	if !ok {
		return
	}

	selfInflicted := m.consumeSelfEcho(colorScheme)

	m.stateMutex.Lock()
	changed := m.state.Settings.ColorScheme != colorScheme || !m.state.Settings.Available
	m.state.Settings.ColorScheme = colorScheme
	m.state.Settings.Available = true
	m.stateMutex.Unlock()

	if changed && !selfInflicted {
		m.NotifySubscribers()
	}
}

func (m *Manager) updateAccountsState() error {
	user, err := m.accountsUser()
	if err != nil {
		return err
	}

	props, err := getAccountProperties(context.Background(), user)
	if err != nil {
		return err
	}

	m.stateMutex.Lock()
	defer m.stateMutex.Unlock()

	m.state.Accounts.IconFile = dbusutil.GetOr(props, "IconFile", "")
	m.state.Accounts.RealName = dbusutil.GetOr(props, "RealName", "")
	m.state.Accounts.UserName = dbusutil.GetOr(props, "UserName", "")
	m.state.Accounts.AccountType = dbusutil.GetOr(props, "AccountType", int32(0))
	m.state.Accounts.HomeDirectory = dbusutil.GetOr(props, "HomeDirectory", "")
	m.state.Accounts.Shell = dbusutil.GetOr(props, "Shell", "")
	m.state.Accounts.Email = dbusutil.GetOr(props, "Email", "")
	m.state.Accounts.Language = dbusutil.GetOr(props, "Language", "")
	m.state.Accounts.Location = dbusutil.GetOr(props, "Location", "")
	m.state.Accounts.Locked = dbusutil.GetOr(props, "Locked", false)
	m.state.Accounts.PasswordMode = dbusutil.GetOr(props, "PasswordMode", int32(0))

	return nil
}

func (m *Manager) updateSettingsState(record bool) error {
	if !m.state.Settings.Available || m.settingsObj == nil {
		return fmt.Errorf("settings portal not available")
	}

	variant, sequence, err := m.readUnrecorded(dbusPortalDest, portalAppearanceNamespace, portalColorSchemeKey)
	if err == nil && record {
		m.recordRead(portalAppearanceNamespace, portalColorSchemeKey, sequence)
	}
	if err != nil {
		// Older xdg-desktop-portal versions only expose the deprecated Read.
		var nested dbus.Variant
		if rerr := m.settingsObj.Call(dbusPortalSettingsInterface+".Read", 0, "org.freedesktop.appearance", "color-scheme").Store(&nested); rerr != nil {
			log.Warnf("color-scheme: ReadOne (%v) and Read (%v) both failed", err, rerr)
			return err
		}
		variant = nested
	}

	colorScheme, ok := dbusutil.As[uint32](variant)
	if !ok {
		// Read double-wraps the value in a variant.
		if inner, innerOk := variant.Value().(dbus.Variant); innerOk {
			colorScheme, ok = dbusutil.As[uint32](inner)
		}
	}
	if ok {
		m.stateMutex.Lock()
		m.state.Settings.ColorScheme = colorScheme
		m.stateMutex.Unlock()
	}

	return nil
}

func getAccountProperties(ctx context.Context, user dbus.BusObject) (map[string]dbus.Variant, error) {
	var props map[string]dbus.Variant
	err := user.CallWithContext(ctx, dbusPropsInterface+".GetAll", 0, dbusAccountsUserInterface).Store(&props)
	if err != nil {
		return nil, err
	}
	return props, nil
}

func (m *Manager) GetState() FreedeskState {
	m.stateMutex.RLock()
	defer m.stateMutex.RUnlock()
	return *m.state
}

func (m *Manager) Subscribe(id string) chan FreedeskState {
	return m.subscribers.Subscribe(id)
}

func (m *Manager) Unsubscribe(id string, ch chan FreedeskState) {
	m.subscribers.Unsubscribe(id, ch)
}

func (m *Manager) NotifySubscribers() {
	m.subscribers.PublishLatest(m.GetState())
}

func (m *Manager) Close() {
	m.subscribers.Close()
	m.screensaverSubscribers.Close()

	if m.sessionConn != nil {
		m.sessionConn.RemoveMatchSignal(settingChangedMatch()...)
		m.sessionConn.RemoveMatchSignal(portalOwnerMatch()...)
		m.stateMutex.Lock()
		signals := m.settingsSignals
		m.settingsSignals = nil
		m.stateMutex.Unlock()
		if signals != nil {
			m.sessionConn.RemoveSignal(signals)
		}
	}
}
