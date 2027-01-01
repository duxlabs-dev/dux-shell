package loginctl

import (
	"os"
	"sync"
	"sync/atomic"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/godbus/dbus/v5"
)

type SessionState struct {
	SessionID         string `json:"sessionId"`
	SessionPath       string `json:"sessionPath"`
	Locked            bool   `json:"locked"`
	LockRequests      uint64 `json:"lockRequests"`
	Active            bool   `json:"active"`
	IdleHint          bool   `json:"idleHint"`
	IdleSinceHint     uint64 `json:"idleSinceHint"`
	LockedHint        bool   `json:"lockedHint"`
	SessionType       string `json:"sessionType"`
	SessionClass      string `json:"sessionClass"`
	User              uint32 `json:"user"`
	UserName          string `json:"userName"`
	RemoteHost        string `json:"remoteHost"`
	Service           string `json:"service"`
	TTY               string `json:"tty"`
	Display           string `json:"display"`
	Remote            bool   `json:"remote"`
	Seat              string `json:"seat"`
	VTNr              uint32 `json:"vtnr"`
	PreparingForSleep bool   `json:"preparingForSleep"`
}

type EventType string

const (
	EventStateChanged EventType = "state_changed"
)

type SessionEvent struct {
	Type EventType    `json:"type"`
	Data SessionState `json:"data"`
}

type Manager struct {
	state                 *SessionState
	stateMutex            sync.RWMutex
	subscribers           pubsub.Broker[SessionState]
	stopChan              chan struct{}
	conn                  *dbus.Conn
	sessionPath           dbus.ObjectPath
	managerObj            dbus.BusObject
	sessionObj            dbus.BusObject
	followWG              sync.WaitGroup
	outageWG              sync.WaitGroup
	restored              chan struct{}
	dirty                 chan struct{}
	notifierWg            sync.WaitGroup
	sigWG                 sync.WaitGroup
	inhibitMu             sync.Mutex
	inhibitFile           *os.File
	keepAwakeMu           sync.Mutex
	keepAwakeFile         *os.File
	lockBeforeSuspend     atomic.Bool
	inSleepCycle          atomic.Bool
	sleepCycleID          atomic.Uint64
	prelockedReady        atomic.Bool
	hintMu                sync.Mutex
	missedLockedHint      atomic.Pointer[bool]
	handledSuspend        atomic.Int64
	lockerReadyChMu       sync.Mutex
	lockerReadyCh         chan struct{}
	lockTimerMu           sync.Mutex
	lockTimer             *time.Timer
	sleepInhibitorEnabled atomic.Bool
	fallbackDelay         time.Duration
	keepLockOnUnlock      bool
	lockPolicy            LockPolicy

	// Serializes changes of the connection and the session path.
	bindMu sync.Mutex
	// Guards conn, managerObj and sessionObj.
	connMu sync.RWMutex
}

// LockPolicy holds the lock settings an administrator policy manages; nil
// leaves a setting to the shell.
type LockPolicy struct {
	LockBeforeSuspend       *bool
	LoginctlLockIntegration *bool
}

// sleepInhibitor returns the inhibitor state the shell asks for,
// loginctlLockIntegration && lockBeforeSuspend, when the managed settings
// decide it on their own.
func (p LockPolicy) sleepInhibitor() (enabled, managed bool) {
	switch {
	case p.LockBeforeSuspend != nil && !*p.LockBeforeSuspend, p.LoginctlLockIntegration != nil && !*p.LoginctlLockIntegration:
		return false, true
	case p.LockBeforeSuspend != nil && p.LoginctlLockIntegration != nil:
		return true, true
	}
	return false, false
}
