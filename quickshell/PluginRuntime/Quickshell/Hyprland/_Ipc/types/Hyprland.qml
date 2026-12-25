pragma Singleton

import QtQml
import qs.Common
import qs.Runtime

// Hyprland's workspaces, monitors and windows as the shell knows them. A dispatch goes through
// hyprctl, which the shell runs for a plugin that may control windows.
QtObject {
    id: root

    readonly property var d: Bridge.shared.Hyprland ?? ({})
    readonly property bool usingLua: d.usingLua ?? false
    // The sockets take any request, and a worker cannot reach them.
    readonly property string requestSocketPath: ""
    readonly property string eventSocketPath: ""
    readonly property Rows workspaces: Rows {
        type: "file:///Quickshell/Hyprland/_Ipc/types/HyprlandWorkspace.qml"
        rows: root.d.workspaces ?? []
    }
    readonly property Rows monitors: Rows {
        type: "file:///Quickshell/Hyprland/_Ipc/types/HyprlandMonitor.qml"
        key: "name"
        rows: root.d.monitors ?? []
    }
    readonly property Rows toplevels: Rows {
        type: "file:///Quickshell/Hyprland/_Ipc/types/HyprlandToplevel.qml"
        key: "address"
        rows: root.d.toplevels ?? []
    }
    readonly property HyprlandMonitor focusedMonitor: monitors.values.find(monitor => monitor.focused) ?? null
    readonly property HyprlandWorkspace focusedWorkspace: workspaces.values.find(workspace => workspace.focused) ?? null
    readonly property HyprlandToplevel activeToplevel: toplevels.values.find(toplevel => toplevel.activated) ?? null

    signal rawEvent(var event)

    readonly property Connections _events: Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name !== "shared.signal" || data.service !== "Hyprland" || data.signal !== "rawEvent")
                return;
            const event = data.args?.[0];
            if (!event)
                return;
            root.rawEvent({
                name: event.name,
                data: event.data,
                parse: count => {
                    const parts = event.data.split(",");
                    return parts.length <= count ? parts : parts.slice(0, count - 1).concat([parts.slice(count - 1).join(",")]);
                }
            });
        }
    }

    function dispatch(request) {
        const text = String(request ?? "").trim();
        Proc.runCommand(null, ["hyprctl", "dispatch"].concat(text.startsWith("hl.") ? [text] : text.split(/\s+/)), null, 0);
    }

    function monitorFor(screen) {
        return monitors.find(screen?.name ?? "");
    }

    function refreshMonitors() {
        Bridge.act("Hyprland", "refreshMonitors", []);
    }

    function refreshWorkspaces() {
        Bridge.act("Hyprland", "refreshWorkspaces", []);
    }

    function refreshToplevels() {
        Bridge.act("Hyprland", "refreshToplevels", []);
    }
}
