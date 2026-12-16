package freedesktop

import (
	"errors"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func stubIconThemeWriter(t *testing.T, write func(string) error) *time.Time {
	t.Helper()
	now := time.Unix(1000, 0)
	savedWrite, savedNow := writeIconTheme, iconThemeNow
	writeIconTheme = write
	iconThemeNow = func() time.Time { return now }
	t.Cleanup(func() { writeIconTheme, iconThemeNow = savedWrite, savedNow })
	return &now
}

func iconThemeNotice(m *Manager, theme string) {
	m.handleIconThemeChange(dbus.MakeVariant(theme))
}

func pushed(updates chan FreedeskState) (FreedeskState, bool) {
	select {
	case state := <-updates:
		return state, true
	default:
		return FreedeskState{}, false
	}
}

func TestIconTheme_ReorderedAndRepeatedEchoesStayOwn(t *testing.T) {
	stubIconThemeWriter(t, func(string) error { return nil })
	m := &Manager{state: &FreedeskState{Settings: SettingsState{IconTheme: "Papirus"}}}
	updates := m.Subscribe("test")
	defer m.subscribers.Unsubscribe("test", updates)

	require.NoError(t, m.SetIconTheme("Adwaita"))
	require.NoError(t, m.SetIconTheme("Breeze"))
	// Two portal backends, the second lagging: Breeze first, Adwaita late.
	for _, theme := range []string{"Breeze", "Adwaita", "Breeze", "Adwaita", "Breeze"} {
		iconThemeNotice(m, theme)
	}

	_, ok := pushed(updates)
	assert.False(t, ok, "an echo of the shell's own write was pushed as an outside change")
	state := m.GetState().Settings
	assert.Equal(t, "Breeze", state.IconTheme)
	assert.Zero(t, state.IconThemeRevision)
}

func TestIconTheme_EchoBeforeTheWriteReturnsIsOwn(t *testing.T) {
	var m *Manager
	stubIconThemeWriter(t, func(theme string) error {
		iconThemeNotice(m, theme)
		return nil
	})
	m = &Manager{state: &FreedeskState{Settings: SettingsState{IconTheme: "Papirus"}}}

	require.NoError(t, m.SetIconTheme("Breeze"))
	assert.Zero(t, m.GetState().Settings.IconThemeRevision)
	assert.Equal(t, "Breeze", m.GetState().Settings.IconTheme)
}

func TestIconTheme_FailedOrSettledWritesNoLongerMaskOutsideChanges(t *testing.T) {
	fail := false
	now := stubIconThemeWriter(t, func(string) error {
		if fail {
			return errors.New("no gsettings")
		}
		return nil
	})
	m := &Manager{state: &FreedeskState{Settings: SettingsState{IconTheme: "Papirus"}}}
	updates := m.Subscribe("test")
	defer m.subscribers.Unsubscribe("test", updates)

	fail = true
	assert.Error(t, m.SetIconTheme("Adwaita"))
	iconThemeNotice(m, "Adwaita")
	state, ok := pushed(updates)
	assert.True(t, ok, "a failed write sends no echo, so this notice came from outside")
	assert.Equal(t, "Adwaita", state.Settings.IconTheme)
	assert.Equal(t, uint64(1), state.Settings.IconThemeRevision)

	fail = false
	require.NoError(t, m.SetIconTheme("Papirus"))
	iconThemeNotice(m, "Papirus")
	require.NoError(t, m.SetIconTheme("Breeze"))
	iconThemeNotice(m, "Breeze")
	_, ok = pushed(updates)
	assert.False(t, ok)

	*now = now.Add(iconThemeSettleWindow + time.Millisecond)
	iconThemeNotice(m, "Papirus")
	state, ok = pushed(updates)
	assert.True(t, ok, "a theme the shell once wrote, chosen again outside it after the writes settled")
	assert.Equal(t, "Papirus", state.Settings.IconTheme)
	assert.Equal(t, uint64(2), state.Settings.IconThemeRevision)
	assert.Empty(t, m.iconThemeWrites)
}

type portalStub map[string]map[string]any

func (p portalStub) reader(t *testing.T, sequence dbus.Sequence, dests *[]string) func(string, string, string) (dbus.Variant, dbus.Sequence, error) {
	t.Helper()
	return func(dest, namespace, key string) (dbus.Variant, dbus.Sequence, error) {
		*dests = append(*dests, dest)
		value, ok := p[dest][namespace+"/"+key]
		if !ok {
			return dbus.Variant{}, 0, errors.New("not served")
		}
		return dbus.MakeVariant(value), sequence, nil
	}
}

func ownerChanged(oldOwner, newOwner string) *dbus.Signal {
	return &dbus.Signal{Sender: dbusBusName, Name: dbusBusName + ".NameOwnerChanged", Body: []any{dbusPortalDest, oldOwner, newOwner}}
}

func settingChanged(sender string, sequence dbus.Sequence, namespace, key string, value any) *dbus.Signal {
	return &dbus.Signal{
		Sender:   sender,
		Path:     dbusPortalPath,
		Name:     dbusPortalSettingsInterface + ".SettingChanged",
		Body:     []any{namespace, key, dbus.MakeVariant(value)},
		Sequence: sequence,
	}
}

func TestPortalOwnerChange_ReadsTheNewOwnersState(t *testing.T) {
	stubIconThemeWriter(t, func(string) error { return nil })
	var dests []string
	portal := portalStub{":1.9": {gnomeInterfaceSchema + "/" + gnomeIconThemeKey: "breeze", portalAppearanceNamespace + "/" + portalColorSchemeKey: uint32(1)}}
	m := &Manager{
		state:       &FreedeskState{Settings: SettingsState{Available: true, IconTheme: "Adwaita"}},
		portalOwner: ":1.7",
		motionSeen:  map[string]motionSourceState{},
	}
	m.readPortal = portal.reader(t, 20, &dests)
	updates := m.Subscribe("test")
	defer m.subscribers.Unsubscribe("test", updates)

	require.NoError(t, m.SetIconTheme("Papirus"))
	m.handlePortalSignal(ownerChanged(":1.7", ""))
	assert.Empty(t, dests, "no owner, nothing to read")
	m.handlePortalSignal(settingChanged(":1.7", 15, gnomeInterfaceSchema, gnomeIconThemeKey, "Yaru"))
	assert.Equal(t, "Papirus", m.GetState().Settings.IconTheme, "the old owner is gone")

	m.handlePortalSignal(ownerChanged("", ":1.9"))
	assert.NotEmpty(t, dests)
	for _, dest := range dests {
		assert.Equal(t, ":1.9", dest, "reads go to the new owner itself")
	}
	state, ok := pushed(updates)
	require.True(t, ok, "a theme changed while the portal was down was never pushed")
	assert.Equal(t, "breeze", state.Settings.IconTheme)
	assert.Equal(t, uint64(1), state.Settings.IconThemeRevision)
	assert.Equal(t, uint32(1), m.GetState().Settings.ColorScheme)

	// The new owner never echoes a write made before it.
	m.handlePortalSignal(settingChanged(":1.9", 25, gnomeInterfaceSchema, gnomeIconThemeKey, "Papirus"))
	assert.Equal(t, "Papirus", m.GetState().Settings.IconTheme)
	assert.Equal(t, uint64(2), m.GetState().Settings.IconThemeRevision)
}

func TestPortalSignal_QueuedBeforeAReadIsNotReplayed(t *testing.T) {
	var dests []string
	portal := portalStub{":1.7": {gnomeInterfaceSchema + "/" + gnomeIconThemeKey: "breeze"}}
	m := &Manager{state: &FreedeskState{}, portalOwner: ":1.7"}
	m.readPortal = portal.reader(t, 10, &dests)

	m.readSystemIconTheme(":1.7")
	assert.Equal(t, "breeze", m.GetState().Settings.IconTheme)
	revision := m.GetState().Settings.IconThemeRevision

	m.handlePortalSignal(settingChanged(":1.7", 9, gnomeInterfaceSchema, gnomeIconThemeKey, "Adwaita"))
	assert.Equal(t, "breeze", m.GetState().Settings.IconTheme, "a notice the read already covers was replayed")
	assert.Equal(t, revision, m.GetState().Settings.IconThemeRevision)

	m.handlePortalSignal(settingChanged(":1.7", 11, gnomeInterfaceSchema, gnomeIconThemeKey, "Adwaita"))
	assert.Equal(t, "Adwaita", m.GetState().Settings.IconTheme)
	assert.Equal(t, revision+1, m.GetState().Settings.IconThemeRevision)
}
