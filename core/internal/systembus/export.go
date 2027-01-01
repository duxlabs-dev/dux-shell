package systembus

import (
	"sync"

	"github.com/godbus/dbus/v5"
)

// godbus reads its object map without locking in Export, and the managers all
// export on the same connection when it returns.
var exportMu sync.Mutex

func Export(conn *dbus.Conn, v any, path dbus.ObjectPath, iface string) error {
	return ExportWithMap(conn, v, nil, path, iface)
}

func ExportWithMap(conn *dbus.Conn, v any, mapping map[string]string, path dbus.ObjectPath, iface string) error {
	exportMu.Lock()
	defer exportMu.Unlock()
	return conn.ExportWithMap(v, mapping, path, iface)
}
