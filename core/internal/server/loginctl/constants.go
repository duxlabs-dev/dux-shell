package loginctl

import "time"

const (
	dbusDest             = "org.freedesktop.login1"
	dbusPath             = "/org/freedesktop/login1"
	dbusManagerInterface = "org.freedesktop.login1.Manager"
	dbusSessionInterface = "org.freedesktop.login1.Session"
	dbusUserInterface    = "org.freedesktop.login1.User"
	dbusPropsInterface   = "org.freedesktop.DBus.Properties"

	remoteRecheckInterval = 10 * time.Second
)
