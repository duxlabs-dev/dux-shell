pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Wayland
import qs.Services
import "../../../Common/PluginGrants.js" as PluginGrants

// Whether the user is away, for the plugins of one worker, and what keeps the screen on for
// them. A worker has no line to the user's compositor, which knows. For a worker that is shown the
// session's state, which says as much.
QtObject {
    id: root

    // The SandboxWorker this works for.
    required property var session

    readonly property bool allowed: session.open || PluginGrants.stateAllowed(session.granted, "session")
    readonly property int maxMonitors: 8
    // Shorter, and it would tell when a key is pressed.
    readonly property int leastTimeout: 5
    // The worker's name for each -> the monitor, and the inhibitors that are on.
    property var monitors: ({})
    property var inhibitors: ({})
    // The shell's own is the user's to turn on and off: only one that was turned on here is
    // turned off here.
    property bool inhibits: false

    function handle(request) {
        return false;
    }

    function message(name, data) {
        if (!name.startsWith("idle."))
            return false;
        const id = data?.id;
        if (!allowed || typeof id !== "string" || !/^[a-z0-9]{1,32}$/.test(id))
            return true;
        switch (name) {
        case "idle.watch":
            _unwatch(id);
            if (Object.keys(monitors).length >= maxMonitors || !Number.isFinite(data.timeout))
                return true;
            monitors[id] = monitor.createObject(root, {
                name: id,
                timeout: Math.max(leastTimeout, Math.min(86400, data.timeout)),
                respectInhibitors: data.respectInhibitors !== false
            });
            return true;
        case "idle.unwatch":
            _unwatch(id);
            return true;
        case "idle.inhibit":
            if (data.on !== true)
                delete inhibitors[id];
            else if (Object.keys(inhibitors).length < maxMonitors)
                inhibitors[id] = true;
            _inhibit();
            return true;
        }
        return true;
    }

    function _unwatch(id) {
        monitors[id]?.destroy();
        delete monitors[id];
    }

    function _inhibit() {
        const wanted = Object.keys(inhibitors).length > 0;
        if (wanted && !inhibits && !SessionService.idleInhibited) {
            inhibits = true;
            SessionService.enableIdleInhibit();
        } else if (!wanted && inhibits) {
            inhibits = false;
            SessionService.disableIdleInhibit();
        }
    }

    function release() {
        for (const id of Object.keys(monitors))
            _unwatch(id);
        inhibitors = ({});
        _inhibit();
    }

    readonly property Component monitor: Component {
        IdleMonitor {
            required property string name

            onIsIdleChanged: root.session.send("idle.changed", {
                id: name,
                idle: isIdle
            })
        }
    }

    // The user turned it off meanwhile.
    readonly property Connections inhibited: Connections {
        target: root.inhibits ? SessionService : null

        function onIdleInhibitedChanged() {
            if (!SessionService.idleInhibited)
                root.inhibits = false;
        }
    }

    readonly property Connections stopped: Connections {
        target: root.session.sandbox

        function onRunningChanged() {
            if (!root.session.sandbox.running)
                root.release();
        }
    }

    Component.onDestruction: release()
}
