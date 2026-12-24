pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's IdleService as a sandboxed plugin sees it. The values are the shell's for a plugin
// with the `session` state grant, and these defaults for any other.
Singleton {
    id: root

    readonly property var d: Bridge.shared.IdleService ?? ({})
    readonly property bool monitorsOff: d.monitorsOff ?? false
    readonly property bool isShellLocked: d.isShellLocked ?? false

    signal lockRequested
    signal interactiveLockRequested
    signal fadeToLockRequested
    signal cancelFadeToLock
    signal dismissFadeToLock
    signal fadeToDpmsRequested
    signal cancelFadeToDpms
    signal requestMonitorOff
    signal requestMonitorOn
    signal requestSuspend

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "shared.signal" && data.service === "IdleService" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }
}
