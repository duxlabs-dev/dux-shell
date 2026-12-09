package network

import (
	"github.com/godbus/dbus/v5"
)

const (
	nmConnFlagGenerated uint32 = 0x2
	nmConnFlagVolatile  uint32 = 0x4

	// Profiles NM owns or can't persist, so a zone written to them is lost.
	nmConnFlagNotManaged = nmConnFlagGenerated | nmConnFlagVolatile | nmConnFlagExternal
)

// SetInterfaceZone writes zone into the profile iface is connected with. It
// reports false when there is no profile NM manages for it, so the caller can
// fall back to firewalld itself.
func SetInterfaceZone(conn *dbus.Conn, iface, zone string) (bool, error) {
	obj := func(path dbus.ObjectPath) dbus.BusObject { return conn.Object(dbusNMInterface, path) }

	var device dbus.ObjectPath
	if err := obj(dbusNMPath).Call(dbusNMInterface+".GetDeviceByIpIface", 0, iface).Store(&device); err != nil {
		return false, nil
	}
	connPath, ok := nmPathProperty(obj(device), dbusNMDeviceInterface+".ActiveConnection")
	if !ok {
		return false, nil
	}
	if connPath, ok = nmPathProperty(obj(connPath), dbusNMActiveConnInterface+".Connection"); !ok {
		return false, nil
	}
	profile := obj(connPath)
	flags, err := connectionFlags(profile)
	if err != nil || flags&nmConnFlagNotManaged != 0 {
		return false, nil
	}

	found := false
	err = UpdateConnectionProfile(profile, flags&nmConnFlagUnsaved == 0, func(s nmSettings) error {
		if s["connection"] == nil {
			return nil
		}
		found = true
		setSettingValue(s, "connection", "zone", zone)
		return nil
	})
	return found && err == nil, err
}

func nmPathProperty(obj dbus.BusObject, prop string) (dbus.ObjectPath, bool) {
	v, err := obj.GetProperty(prop)
	if err != nil {
		return "", false
	}
	path, _ := v.Value().(dbus.ObjectPath)
	return path, path != "" && path != "/"
}
