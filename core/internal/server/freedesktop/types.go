package freedesktop

import (
	"sync"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/godbus/dbus/v5"
)

type ReducedMotionResult struct {
	Revision uint64 `json:"revision"`
}

type motionSourceState struct {
	reduce bool
	// our own write is still echoing through the portal backends until then
	settlesAt time.Time
	// last value signalled while settling; our own echoes end on reduce, anything else is external
	settlingSignal *bool
}

type colorSchemeEcho struct {
	value   uint32
	expires time.Time
}

type AccountsState struct {
	Available     bool   `json:"available"`
	UserPath      string `json:"userPath"`
	IconFile      string `json:"iconFile"`
	RealName      string `json:"realName"`
	UserName      string `json:"userName"`
	AccountType   int32  `json:"accountType"`
	HomeDirectory string `json:"homeDirectory"`
	Shell         string `json:"shell"`
	Email         string `json:"email"`
	Language      string `json:"language"`
	Location      string `json:"location"`
	Locked        bool   `json:"locked"`
	PasswordMode  int32  `json:"passwordMode"`
	UID           uint64 `json:"uid"`
}

type SettingsState struct {
	Available     bool   `json:"available"`
	ColorScheme   uint32 `json:"colorScheme"`
	ReducedMotion bool   `json:"reducedMotion"`
	// bumped on every shell push and every external change, so the shell can order a snapshot against its own push
	ReducedMotionRevision uint64 `json:"reducedMotionRevision"`
	// org.gnome.desktop.interface icon-theme as the portal serves it; empty when it does not
	IconTheme string `json:"iconTheme"`
	// bumped only when the theme changes outside the shell, so a late or reordered push cannot replay an older one
	IconThemeRevision uint64 `json:"iconThemeRevision"`
}

type ScreensaverInhibitor struct {
	Cookie    uint32 `json:"cookie"`
	AppName   string `json:"appName"`
	Reason    string `json:"reason"`
	Peer      string `json:"peer"`
	StartTime int64  `json:"startTime"`
}

type ScreensaverState struct {
	Available  bool                   `json:"available"`
	Active     bool                   `json:"active"`
	Inhibited  bool                   `json:"inhibited"`
	Inhibitors []ScreensaverInhibitor `json:"inhibitors"`
}

type FreedeskState struct {
	Accounts    AccountsState    `json:"accounts"`
	Settings    SettingsState    `json:"settings"`
	Screensaver ScreensaverState `json:"screensaver"`
}

type Manager struct {
	state                         *FreedeskState
	stateMutex                    sync.RWMutex
	systemConn                    busObjectSource
	sessionConn                   *dbus.Conn
	accountsObj                   dbus.BusObject
	settingsObj                   dbus.BusObject
	currentUID                    uint64
	subscribers                   pubsub.Broker[FreedeskState]
	screensaverSubscribers        pubsub.Broker[ScreensaverState]
	screensaverCookieCounter      uint32
	screensaverFreedesktopClaimed bool
	screensaverGnomeClaimed       bool
	selfEchoMu                    sync.Mutex
	selfEchoes                    []colorSchemeEcho
	motionMu                      sync.Mutex
	motionSeen                    map[string]motionSourceState
	// registered on sessionConn by subscribeSettingsChanges; guarded by stateMutex
	settingsSignals chan *dbus.Signal
	// unique bus name of the settings portal; owned by the settings watcher
	portalOwner string
	// reply sequence of the last read of each setting; guarded by stateMutex
	settingReads map[string]dbus.Sequence
	// test seam for portal reads
	readPortal func(dest, namespace, key string) (dbus.Variant, dbus.Sequence, error)
	// held across a whole icon theme write, so writes land in the order they were made
	iconThemeWriteMu sync.Mutex
	iconThemeMu      sync.Mutex
	iconThemeWrites  []*iconThemeWrite
}

// busObjectSource is the part of *dbus.Conn the accounts lookups use.
type busObjectSource interface {
	Object(dest string, path dbus.ObjectPath) dbus.BusObject
}

type UserInfo struct {
	IconFile string `json:"iconFile"`
	Locked   bool   `json:"locked"`
}
