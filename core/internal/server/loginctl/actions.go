package loginctl

import (
	"errors"
	"fmt"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
)

var (
	errLockBeforeSuspendManaged = errors.New("lock before suspend is managed by administrator policy")
	errSleepInhibitorManaged    = errors.New("the sleep inhibitor is managed by administrator policy")
)

func (m *Manager) callSession(method string, args ...any) error {
	session := m.session()
	if session == nil {
		return fmt.Errorf("session object not available")
	}
	err := session.Call(dbusSessionInterface+"."+method, 0, args...).Err
	if err == nil {
		return nil
	}
	if m.refreshSessionBinding() != nil {
		return err
	}
	return m.session().Call(dbusSessionInterface+"."+method, 0, args...).Err
}

func (m *Manager) Lock() error {
	if err := m.callSession("Lock"); err != nil {
		return fmt.Errorf("failed to lock session: %w", err)
	}
	return nil
}

// lockOrRequest tells the shell to lock even when logind cannot be reached.
func (m *Manager) lockOrRequest() {
	if err := m.Lock(); err != nil {
		log.Warnf("loginctl: locking without logind: %v", err)
		m.lockRequested()
	}
}

func (m *Manager) Unlock() error {
	if err := m.callSession("Unlock"); err != nil {
		return fmt.Errorf("failed to unlock session: %w", err)
	}
	return nil
}

func (m *Manager) Activate() error {
	if err := m.callSession("Activate"); err != nil {
		return fmt.Errorf("failed to activate session: %w", err)
	}
	return nil
}

func (m *Manager) SetLockedHint(locked bool) error {
	hint := &locked
	m.missedLockedHint.Store(hint)
	if !locked {
		m.lockerReleased()
	}

	m.hintMu.Lock()
	defer m.hintMu.Unlock()
	if err := m.callSession("SetLockedHint", locked); err != nil {
		return fmt.Errorf("failed to set locked hint: %w", err)
	}
	m.missedLockedHint.CompareAndSwap(hint, nil)
	return nil
}

func (m *Manager) lockerReleased() {
	m.prelockedReady.Store(false)
	m.handledSuspend.Store(int64(utils.TimeSuspended()))
	m.stateMutex.Lock()
	m.state.Locked = false
	m.stateMutex.Unlock()
	m.notifySubscribers()
}

func (m *Manager) SetIdleHint(idle bool) error {
	if err := m.callSession("SetIdleHint", idle); err != nil {
		return fmt.Errorf("failed to set idle hint: %w", err)
	}
	return nil
}

func (m *Manager) Terminate() error {
	if err := m.callSession("Terminate"); err != nil {
		return fmt.Errorf("failed to terminate session: %w", err)
	}
	return nil
}

// applyLockPolicy starts from the managed settings, before the shell connects.
func (m *Manager) applyLockPolicy() {
	if managed := m.lockPolicy.LockBeforeSuspend; managed != nil {
		m.lockBeforeSuspend.Store(*managed)
	}
	enabled, managed := m.lockPolicy.sleepInhibitor()
	m.sleepInhibitorEnabled.Store(enabled || !managed)
}

func (m *Manager) SetLockBeforeSuspend(enabled bool) error {
	if managed := m.lockPolicy.LockBeforeSuspend; managed != nil && *managed != enabled {
		return errLockBeforeSuspendManaged
	}
	m.lockBeforeSuspend.Store(enabled)
	return nil
}

func (m *Manager) markLockerReady() {
	m.lockTimerMu.Lock()
	if m.lockTimer != nil {
		m.lockTimer.Stop()
		m.lockTimer = nil
	}
	m.lockTimerMu.Unlock()

	id := m.sleepCycleID.Load()
	m.releaseForCycle(id)

	if m.inSleepCycle.Load() {
		m.signalLockerReady()
		return
	}
	m.prelockedReady.Store(true)
}

func (m *Manager) SetKeepAwake(enabled bool) error {
	if !enabled {
		m.releaseKeepAwake()
		return nil
	}

	m.keepAwakeMu.Lock()
	defer m.keepAwakeMu.Unlock()

	if m.keepAwakeFile != nil {
		return nil
	}
	if m.logind() == nil {
		return fmt.Errorf("manager object not available")
	}

	file, err := m.inhibit("sleep:handle-lid-switch", "Dux Shell", "Keep Awake", "block")
	if err != nil {
		return fmt.Errorf("failed to inhibit sleep: %w", err)
	}
	m.keepAwakeFile = file
	return nil
}

func (m *Manager) releaseKeepAwake() {
	m.keepAwakeMu.Lock()
	f := m.keepAwakeFile
	m.keepAwakeFile = nil
	m.keepAwakeMu.Unlock()
	if f != nil {
		f.Close()
	}
}

func (m *Manager) SetSleepInhibitorEnabled(enabled bool) error {
	if managedValue, managed := m.lockPolicy.sleepInhibitor(); managed && managedValue != enabled {
		return errSleepInhibitorManaged
	}
	m.sleepInhibitorEnabled.Store(enabled)
	if enabled {
		// Re-acquire inhibitor if enabled
		m.acquireSleepInhibitor()
	} else {
		// Release inhibitor if disabled
		m.releaseSleepInhibitor()
	}
	return nil
}
