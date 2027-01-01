package timedate

import (
	"github.com/duxlabs-dev/dux-go/dbusutil"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/propwatch"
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
	*propwatch.Watcher[State]
}

func NewManager() (*Manager, error) {
	// NTPSynchronized does not emit changes, so every GetState reads fresh values.
	w, err := propwatch.New(dbusDest, dbusPath, State{}, fetch)
	if err != nil {
		return nil, err
	}
	return &Manager{w}, nil
}

func fetch(obj dbus.BusObject) (State, error) {
	var props map[string]dbus.Variant
	if err := obj.Call(propsIface+".GetAll", 0, dbusInterface).Store(&props); err != nil {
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
	obj, err := m.Object()
	if err != nil {
		return nil, err
	}
	var zones []string
	if err := obj.Call(dbusInterface+".ListTimezones", 0).Store(&zones); err != nil {
		return nil, err
	}
	return zones, nil
}

// SetTimezone without interactive fails instead of opening a polkit prompt when the change needs authentication.
func (m *Manager) SetTimezone(tz string, interactive bool) error {
	return m.Call(dbusInterface+".SetTimezone", tz, interactive)
}

// SetTime sets the clock to an absolute UTC time. timedated rejects it while NTP is on.
func (m *Manager) SetTime(usec int64) error {
	return m.Call(dbusInterface+".SetTime", usec, false, true)
}

func (m *Manager) SetNTP(enabled bool) error {
	return m.Call(dbusInterface+".SetNTP", enabled, true)
}
