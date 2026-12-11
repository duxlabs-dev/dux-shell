package timedate

import (
	"errors"
	"fmt"
	"slices"
	"sync"

	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/pubsub"
	"github.com/godbus/dbus/v5"
)

const (
	dbusDest      = "org.freedesktop.timedate1"
	dbusPath      = "/org/freedesktop/timedate1"
	dbusInterface = "org.freedesktop.timedate1"
	propsIface    = "org.freedesktop.DBus.Properties"
)

type State struct {
	Timezone        string `json:"timezone"`
	NTP             bool   `json:"ntp"`
	CanNTP          bool   `json:"canNtp"`
	NTPSynchronized bool   `json:"ntpSynchronized"`
}

type Manager struct {
	conn        *dbus.Conn
	obj         dbus.BusObject
	signals     chan *dbus.Signal
	subscribers pubsub.Broker[State]
	done        chan struct{}
	closeOnce   sync.Once

	mu    sync.RWMutex
	state State
}

func NewManager() (*Manager, error) {
	conn, err := dbus.SystemBus()
	if err != nil {
		return nil, fmt.Errorf("failed to connect to system bus: %w", err)
	}

	var activatable []string
	if err := conn.BusObject().Call("org.freedesktop.DBus.ListActivatableNames", 0).Store(&activatable); err != nil {
		return nil, err
	}
	if !slices.Contains(activatable, dbusDest) {
		return nil, errors.New("timedate1 is not available")
	}

	m := &Manager{
		conn:    conn,
		obj:     conn.Object(dbusDest, dbusPath),
		signals: make(chan *dbus.Signal, 16),
		done:    make(chan struct{}),
	}

	conn.Signal(m.signals)
	if err := conn.AddMatchSignal(
		dbus.WithMatchSender(dbusDest),
		dbus.WithMatchObjectPath(dbusPath),
		dbus.WithMatchInterface(propsIface),
		dbus.WithMatchMember("PropertiesChanged"),
	); err != nil {
		conn.RemoveSignal(m.signals)
		return nil, err
	}

	go m.watch()
	return m, nil
}

// GetState reads fresh values, since NTPSynchronized does not emit changes.
// It returns the last known state when timedated cannot be reached.
func (m *Manager) GetState() State {
	state, err := m.fetch()
	m.mu.Lock()
	defer m.mu.Unlock()
	if err != nil {
		return m.state
	}
	m.state = state
	return state
}

func (m *Manager) fetch() (State, error) {
	var props map[string]dbus.Variant
	if err := m.obj.Call(propsIface+".GetAll", 0, dbusInterface).Store(&props); err != nil {
		return State{}, err
	}
	return State{
		Timezone:        dbusutil.GetOr(props, "Timezone", ""),
		NTP:             dbusutil.GetOr(props, "NTP", false),
		CanNTP:          dbusutil.GetOr(props, "CanNTP", false),
		NTPSynchronized: dbusutil.GetOr(props, "NTPSynchronized", false),
	}, nil
}

func (m *Manager) ListTimezones() ([]string, error) {
	var zones []string
	if err := m.obj.Call(dbusInterface+".ListTimezones", 0).Store(&zones); err != nil {
		return nil, err
	}
	return zones, nil
}

func (m *Manager) SetTimezone(tz string) error {
	return m.obj.Call(dbusInterface+".SetTimezone", 0, tz, true).Err
}

// SetTime sets the clock to an absolute UTC time. timedated rejects it while NTP is on.
func (m *Manager) SetTime(usec int64) error {
	return m.obj.Call(dbusInterface+".SetTime", 0, usec, false, true).Err
}

func (m *Manager) SetNTP(enabled bool) error {
	return m.obj.Call(dbusInterface+".SetNTP", 0, enabled, true).Err
}

func (m *Manager) Subscribe(id string) chan State {
	return m.subscribers.Subscribe(id)
}

func (m *Manager) Unsubscribe(id string, ch chan State) {
	m.subscribers.Unsubscribe(id, ch)
}

func (m *Manager) Close() {
	m.closeOnce.Do(func() {
		close(m.done)
		m.conn.RemoveSignal(m.signals)
		_ = m.conn.RemoveMatchSignal(
			dbus.WithMatchSender(dbusDest),
			dbus.WithMatchObjectPath(dbusPath),
			dbus.WithMatchInterface(propsIface),
			dbus.WithMatchMember("PropertiesChanged"),
		)
		m.subscribers.Close()
	})
}

func (m *Manager) watch() {
	for {
		select {
		case <-m.done:
			return
		case sig := <-m.signals:
			if sig == nil || sig.Path != dbusPath {
				continue
			}
			m.subscribers.PublishLatest(m.GetState())
		}
	}
}
