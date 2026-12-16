package freedesktop

import (
	"fmt"
	"testing"

	"github.com/godbus/dbus/v5"
	"github.com/stretchr/testify/assert"
)

func TestManager_SelfEcho_ConsumesRegisteredWrites(t *testing.T) {
	manager := &Manager{state: &FreedeskState{}}

	manager.ExpectColorSchemeEcho("prefer-dark")
	manager.ExpectColorSchemeEcho("default")

	assert.True(t, manager.consumeSelfEcho(1))
	assert.True(t, manager.consumeSelfEcho(0))
	assert.False(t, manager.consumeSelfEcho(1))
	assert.False(t, manager.consumeSelfEcho(0))
}

func TestManager_SelfEcho_ExternalChangePassesThrough(t *testing.T) {
	manager := &Manager{state: &FreedeskState{}}

	manager.ExpectColorSchemeEcho("prefer-dark")

	assert.False(t, manager.consumeSelfEcho(2))
	assert.True(t, manager.consumeSelfEcho(1))
}

func TestManager_SelfEcho_ConsumesOnePerRegistration(t *testing.T) {
	manager := &Manager{state: &FreedeskState{}}

	manager.ExpectColorSchemeEcho("prefer-dark")
	manager.ExpectColorSchemeEcho("prefer-dark")

	assert.True(t, manager.consumeSelfEcho(1))
	assert.True(t, manager.consumeSelfEcho(1))
	assert.False(t, manager.consumeSelfEcho(1))
}

func TestManager_SelfEcho_SchemeMapping(t *testing.T) {
	manager := &Manager{state: &FreedeskState{}}

	manager.ExpectColorSchemeEcho("prefer-light")
	assert.True(t, manager.consumeSelfEcho(2))

	manager.ExpectColorSchemeEcho("default")
	assert.True(t, manager.consumeSelfEcho(0))
}

func TestManager_IconThemeChange_NotifiesOnlyOnChange(t *testing.T) {
	manager := &Manager{state: &FreedeskState{}}
	updates := manager.Subscribe("test")
	defer manager.subscribers.Unsubscribe("test", updates)

	manager.handleIconThemeChange(dbus.MakeVariant("Papirus"))
	assert.Equal(t, "Papirus", manager.GetState().Settings.IconTheme)
	select {
	case state := <-updates:
		assert.Equal(t, "Papirus", state.Settings.IconTheme)
	default:
		t.Fatal("a changed icon theme was not pushed")
	}

	manager.handleIconThemeChange(dbus.MakeVariant("Papirus"))
	manager.handleIconThemeChange(dbus.MakeVariant(uint32(1)))
	select {
	case <-updates:
		t.Fatal("an unchanged or malformed icon theme was pushed")
	default:
	}
	assert.Equal(t, "Papirus", manager.GetState().Settings.IconTheme)
}

func TestManager_SettingChangedMatch_ScopedToPortal(t *testing.T) {
	rule := fmt.Sprint(settingChangedMatch())
	assert.Contains(t, rule, "sender "+dbusPortalDest)
	assert.Contains(t, rule, "path "+dbusPortalPath)
	assert.Contains(t, rule, "interface "+dbusPortalSettingsInterface)
}

func TestManager_PortalSetting_AcceptsOnlyThePortal(t *testing.T) {
	manager := &Manager{state: &FreedeskState{}, portalOwner: ":1.7"}
	signal := func(sender string, path dbus.ObjectPath) *dbus.Signal {
		return &dbus.Signal{
			Sender: sender,
			Path:   path,
			Name:   dbusPortalSettingsInterface + ".SettingChanged",
			Body:   []any{gnomeInterfaceSchema, gnomeIconThemeKey, dbus.MakeVariant("Papirus")},
		}
	}

	namespace, key, variant, ok := manager.portalSetting(signal(":1.7", dbusPortalPath))
	assert.True(t, ok)
	assert.Equal(t, gnomeInterfaceSchema, namespace)
	assert.Equal(t, gnomeIconThemeKey, key)
	assert.Equal(t, "Papirus", variant.Value())

	_, _, _, ok = manager.portalSetting(signal(":1.99", dbusPortalPath))
	assert.False(t, ok, "another sender")
	_, _, _, ok = manager.portalSetting(signal(":1.7", "/org/example/settings"))
	assert.False(t, ok, "another object path")
	_, _, _, ok = (&Manager{state: &FreedeskState{}}).portalSetting(signal(":1.7", dbusPortalPath))
	assert.False(t, ok, "an unknown portal owner")
}

func TestManager_PortalOwnerChange_FollowsOnlyThePortalName(t *testing.T) {
	ownerChanged := func(sender, name, owner string) *dbus.Signal {
		return &dbus.Signal{Sender: sender, Name: dbusBusName + ".NameOwnerChanged", Body: []any{name, ":1.7", owner}}
	}

	owner, ok := portalOwnerChange(ownerChanged(dbusBusName, dbusPortalDest, ":1.8"))
	assert.True(t, ok)
	assert.Equal(t, ":1.8", owner)

	_, ok = portalOwnerChange(ownerChanged(dbusBusName, "org.example.Other", ":1.8"))
	assert.False(t, ok)
	_, ok = portalOwnerChange(ownerChanged(":1.42", dbusPortalDest, ":1.42"))
	assert.False(t, ok)
}
