pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's SessionService as a sandboxed plugin sees it. The values are the shell's for a plugin
// with the `session` state grant, and these defaults for any other.
Singleton {
    id: root

    readonly property var d: Bridge.shared.SessionService ?? ({})
    readonly property bool idleInhibited: d.idleInhibited ?? false
    readonly property bool locked: d.locked ?? false
    readonly property bool preparingForSleep: d.preparingForSleep ?? false

    function enableIdleInhibit(durationMinutes) {
        Bridge.act("SessionService", "enableIdleInhibit", Number.isFinite(durationMinutes) ? [durationMinutes] : []);
    }

    function disableIdleInhibit() {
        Bridge.act("SessionService", "disableIdleInhibit", []);
    }

    function toggleIdleInhibit(durationMinutes) {
        Bridge.act("SessionService", "toggleIdleInhibit", Number.isFinite(durationMinutes) ? [durationMinutes] : []);
    }

    // By the entry's id: the shell starts what it knows under it, without arguments of the
    // plugin's.
    function launchDesktopEntry(desktopEntry, useNvidia, args) {
        if (desktopEntry?.id)
            Bridge.act("SessionService", "launchDesktopEntry", [String(desktopEntry.id), useNvidia === true]);
    }

    function launchDesktopAction(desktopEntry, action, useNvidia) {
        if (desktopEntry?.id && action?.id)
            Bridge.act("SessionService", "launchDesktopAction", [String(desktopEntry.id), String(action.id), useNvidia === true]);
    }

    signal sessionLocked
    signal sessionUnlocked
    signal sessionResumed
    signal inhibitorChanged
    signal lidOpened
    signal loginctlStateChanged

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "shared.signal" && data.service === "SessionService" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }
}
