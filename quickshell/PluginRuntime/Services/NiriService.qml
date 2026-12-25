pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's NiriService as a sandboxed plugin sees it, with the `compositor` state grant:
// niri's workspaces, outputs and windows as the shell knows them, and the calls that move
// the focus and a window. Not the rest of `send`: niri starts programs for whoever asks it to.
Singleton {
    id: root

    readonly property var d: Bridge.shared.NiriService ?? ({})
    readonly property var workspaces: d.workspaces ?? ({})
    readonly property var allWorkspaces: d.allWorkspaces ?? []
    readonly property int focusedWorkspaceIndex: d.focusedWorkspaceIndex ?? 0
    readonly property string focusedWorkspaceId: d.focusedWorkspaceId ?? ""
    readonly property var currentOutputWorkspaces: d.currentOutputWorkspaces ?? []
    readonly property string currentOutput: d.currentOutput ?? ""
    readonly property var outputs: d.outputs ?? ({})
    readonly property var windows: d.windows ?? []
    readonly property bool titleOnlyWindowsUpdate: d.titleOnlyWindowsUpdate ?? false
    readonly property var displayScales: d.displayScales ?? ({})
    readonly property var lastFocusedWindowId: d.lastFocusedWindowId ?? null
    readonly property bool inOverview: d.inOverview ?? false
    readonly property int currentKeyboardLayoutIndex: d.currentKeyboardLayoutIndex ?? 0
    readonly property var keyboardLayoutNames: d.keyboardLayoutNames ?? []
    readonly property bool hasInitialConnection: d.hasInitialConnection ?? false

    signal windowUrgentChanged

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "shared.signal" && data.service === "NiriService" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }

    function getCurrentOutputWorkspaces() {
        return currentOutputWorkspaces;
    }

    function getCurrentWorkspaceNumber() {
        if (focusedWorkspaceIndex >= 0 && focusedWorkspaceIndex < allWorkspaces.length)
            return allWorkspaces[focusedWorkspaceIndex].idx;
        return 1;
    }

    function getCurrentKeyboardLayoutName() {
        if (currentKeyboardLayoutIndex >= 0 && currentKeyboardLayoutIndex < keyboardLayoutNames.length)
            return keyboardLayoutNames[currentKeyboardLayoutIndex];
        return "";
    }

    // Whether it was asked for. The actions known here are asked of the shell under their own
    // names, or as the command of niri's that does the same.
    function send(request) {
        const focus = request?.Action?.FocusWorkspace?.reference;
        const move = request?.Action?.MoveWindowToMonitor;
        if (Number.isInteger(focus?.Id)) {
            const workspace = allWorkspaces.find(candidate => candidate.id === focus.Id);
            return !!workspace && send({
                "Action": {
                    "FocusWorkspace": {
                        "reference": workspace.name ? {
                            "Name": workspace.name
                        } : {
                            "Index": workspace.idx
                        }
                    }
                }
            });
        }
        if (Number.isInteger(focus?.Index) || typeof focus?.Name === "string") {
            Quickshell.execDetached(["niri", "msg", "action", "focus-workspace", String(focus.Index ?? focus.Name)]);
            return true;
        }
        if (Number.isInteger(move?.id) && typeof move.output === "string") {
            Quickshell.execDetached(["niri", "msg", "action", "move-window-to-monitor", "--id", String(move.id), move.output]);
            return true;
        }
        return false;
    }

    function fetchOutputs() {
        Bridge.act("NiriService", "fetchOutputs", []);
    }

    function focusWindow(windowId) {
        Bridge.act("NiriService", "focusWindow", [Number(windowId)]);
        return true;
    }

    function switchToWorkspace(workspaceId) {
        Bridge.act("NiriService", "switchToWorkspace", [Number(workspaceId)]);
        return true;
    }

    function focusMonitor(outputName) {
        Bridge.act("NiriService", "focusMonitor", [String(outputName ?? "")]);
        return true;
    }

    function toggleOverview() {
        Bridge.act("NiriService", "toggleOverview", []);
        return true;
    }

    function closeOverview() {
        Bridge.act("NiriService", "closeOverview", []);
        return true;
    }

    function cycleKeyboardLayout() {
        Bridge.act("NiriService", "cycleKeyboardLayout", []);
        return true;
    }
}
