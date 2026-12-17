pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon

Singleton {
    id: root
    readonly property var log: Log.scoped("UmbrielService")

    readonly property string socketPath: Quickshell.env("UMBRIEL_SOCKET")

    property bool active: false
    property bool overviewOpen: false
    property bool overviewSpread: false
    property var workspaces: []
    property var windows: []
    property var outputs: []
    property bool focusedOutputHorizontal: false
    property int _axisRequestId: 0
    property bool _overviewAxisReady: false
    property var _overviewAxisCache: ({})
    property string _pendingOverviewDirection: ""
    property int _overviewStepId: 0
    property bool _overviewStepPending: false
    property bool _overviewClosing: false
    property string _overviewOriginWindow: ""
    readonly property string focusedOutput: workspaces.find(ws => ws.focused)?.output ?? ""

    property int currentKeyboardLayoutIndex: 0
    property var keyboardLayoutNames: []

    onOverviewOpenChanged: {
        _overviewStepId++;
        _overviewStepPending = false;
        _pendingOverviewDirection = "";
        if (overviewOpen && SettingsData.umbrielOverviewOverlayEnabled)
            _refreshOverviewAxis();
    }

    onFocusedOutputChanged: {
        if (overviewOpen && SettingsData.umbrielOverviewOverlayEnabled)
            _refreshOverviewAxis();
    }

    onOutputsChanged: {
        if (overviewOpen && SettingsData.umbrielOverviewOverlayEnabled)
            _refreshOverviewAxis();
    }

    DCommon.DSocket {
        id: socket
        path: root.socketPath
        connected: root.active && root.socketPath !== ""

        onConnectionStateChanged: {
            if (!linkUp) {
                root._resetOverviewState();
                return;
            }
            send({
                "cmd": "subscribe",
                "events": ["workspaces", "windows", "outputs", "overview", "keyboard_layout"]
            });
        }

        parser: SplitParser {
            onRead: line => root._handleMessage(line)
        }
    }

    function _resetOverviewState() {
        _axisRequestId++;
        _overviewStepId++;
        _overviewStepPending = false;
        _overviewClosing = false;
        _overviewAxisReady = false;
        _pendingOverviewDirection = "";
        _overviewAxisCache = ({});
        overviewOpen = false;
        overviewSpread = false;
        focusedOutputHorizontal = false;
    }

    function _handleMessage(line) {
        let message;
        try {
            message = JSON.parse(line);
        } catch (e) {
            log.warn("Failed to parse message:", e);
            return;
        }
        switch (message.event) {
        case "workspaces":
            workspaces = message.data;
            return;
        case "windows":
            windows = message.data;
            return;
        case "outputs":
            outputs = message.data;
            return;
        case "overview":
            {
                const open = message.data?.open === true;
                if (open !== overviewOpen) {
                    _overviewOriginWindow = open ? (workspaces.find(ws => ws.focused)?.focused_window ?? "") : "";
                    _overviewClosing = false;
                    _overviewStepId++;
                    _overviewStepPending = false;
                    _pendingOverviewDirection = "";
                }
                overviewOpen = open;
                overviewSpread = open && message.data?.mode === "spread";
                return;
            }
        case "keyboard_layout":
            {
                keyboardLayoutNames = message.data.names;
                currentKeyboardLayoutIndex = message.data.current_index;
                return;
            }
        }
        if (message.err)
            log.debug("Request failed:", message.err);
    }

    function _tomlKey(name) {
        return '"' + String(name).replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';
    }

    function _refreshOverviewAxis() {
        const output = focusedOutput;
        _axisRequestId++;
        if (!output) {
            focusedOutputHorizontal = false;
            _overviewAxisReady = false;
            _pendingOverviewDirection = "";
            return;
        }
        const cached = _overviewAxisCache[output];
        focusedOutputHorizontal = cached === true;
        _overviewAxisReady = cached !== undefined;
        const configName = outputs.find(item => item.name === output)?.config_name ?? "";
        const keys = [];
        if (configName)
            keys.push("output." + _tomlKey(configName) + ".workspace_axis");
        keys.push("output." + _tomlKey(output) + ".workspace_axis");
        _queryOverviewAxis(keys, _axisRequestId, output);
    }

    function _setOverviewAxis(output, horizontal) {
        _overviewAxisCache[output] = horizontal;
        focusedOutputHorizontal = horizontal;
        _overviewAxisReady = true;
        if (!overviewOpen) {
            _pendingOverviewDirection = "";
            return;
        }
        const pending = _pendingOverviewDirection;
        _pendingOverviewDirection = "";
        if (pending)
            focusOverviewDirection(pending);
    }

    function _queryOverviewAxis(keys, requestId, output) {
        if (!keys.length) {
            if (requestId === _axisRequestId)
                _setOverviewAxis(output, false);
            return;
        }
        Proc.runCommand(null, ["umbriel", "config", "get", keys[0]], (text, exitCode) => {
            if (requestId !== _axisRequestId)
                return;
            if (exitCode === 0) {
                _setOverviewAxis(output, String(text).trim() === "horizontal");
                return;
            }
            _queryOverviewAxis(keys.slice(1), requestId, output);
        }, 0);
    }

    function focusOverviewDirection(direction) {
        if (!_overviewAxisReady) {
            _pendingOverviewDirection = direction;
            return;
        }
        if (!focusedOutputHorizontal) {
            switch (direction) {
            case "left":
                sendAction("window-focus-left");
                return;
            case "right":
                sendAction("window-focus-right");
                return;
            case "up":
                sendAction("window-focus-or-workspace-up");
                return;
            case "down":
                sendAction("window-focus-or-workspace-down");
                return;
            }
            return;
        }
        if (direction === "up" || direction === "down") {
            sendAction(direction === "up" ? "window-focus-up" : "window-focus-down");
            return;
        }
        if (_overviewStepPending)
            return;
        const action = direction === "left" ? "window-focus-left" : "window-focus-right";
        const stepId = ++_overviewStepId;
        _overviewStepPending = true;
        Proc.runCommand(null, ["umbriel", "msg", action], (output, exitCode) => {
            if (stepId !== _overviewStepId)
                return;
            _overviewStepPending = false;
            if (exitCode !== 0 && overviewOpen && !overviewSpread)
                _stepOverviewWorkspace(direction);
        }, 0);
    }

    function _stepOverviewWorkspace(direction) {
        const output = focusedOutput;
        const current = workspaces.find(ws => ws.output === output && ws.focused);
        if (!current)
            return;
        const index = Number(current.index) + (direction === "left" ? -1 : 1);
        if (!workspaces.some(ws => ws.output === output && Number(ws.index) === index))
            return;
        switchWorkspace(index, output);
    }

    function switchWorkspace(index, output) {
        if (!socket.linkUp) {
            action("workspace-switch", "--index", String(index), "--output", output);
            return;
        }
        socket.send({
            "cmd": "action",
            "action": "workspace-switch",
            "workspace": index,
            "output": output
        });
    }

    function getCurrentKeyboardLayoutName() {
        if (currentKeyboardLayoutIndex >= 0 && currentKeyboardLayoutIndex < keyboardLayoutNames.length) {
            return keyboardLayoutNames[currentKeyboardLayoutIndex];
        }
        return "";
    }

    function cycleKeyboardLayout() {
        return action("keyboard-layout-next");
    }

    function sendAction(name) {
        if (!socket.linkUp) {
            action(name);
            return;
        }
        socket.send({
            "cmd": "action",
            "action": name
        });
    }

    function closeOverview() {
        if (!overviewOpen || _overviewClosing)
            return;
        _overviewClosing = true;
        sendAction("overview-close");
    }

    // Umbriel has no cancel action and overview-close activates the highlighted spread window, so refocus the one the spread opened on.
    function cancelOverview() {
        if (!overviewOpen || _overviewClosing)
            return;
        const origin = overviewSpread ? _overviewOriginWindow : "";
        closeOverview();
        if (!origin || !socket.linkUp)
            return;
        socket.send({
            "cmd": "action",
            "action": "window-focus",
            "window": origin
        });
    }

    function action(...words) {
        Proc.runCommand(null, ["umbriel", "msg", ...words], (output, exitCode) => {
            if (exitCode !== 0)
                log.warn("umbriel msg", words.join(" "), "exited with", exitCode);
        }, 0);
    }
}
