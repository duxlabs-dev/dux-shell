pragma Singleton
pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import "../Common/OutputModel.js" as OutputModel
import "../Common/BlurStrength.js" as BlurStrength
import "../Common/CompositorAnimations.js" as CompositorAnimations

Singleton {
    id: root
    readonly property var log: Log.scoped("NiriService")

    readonly property string socketPath: Quickshell.env("NIRI_SOCKET")

    property var workspaces: ({})
    property var allWorkspaces: []
    property int focusedWorkspaceIndex: 0
    property string focusedWorkspaceId: ""
    property var currentOutputWorkspaces: []
    property string currentOutput: ""

    property var outputs: ({})
    property var windows: []
    property bool titleOnlyWindowsUpdate: false
    property var displayScales: ({})
    property var lastFocusedWindowId: null

    property var _realOutputs: ({})

    property bool inOverview: false

    property var casts: []
    property bool hasCasts: casts.length > 0
    property bool hasActiveCast: casts.some(c => c.is_active)

    property int currentKeyboardLayoutIndex: 0
    property var keyboardLayoutNames: []

    property bool touchpadEnabled: true
    property bool _touchpadStateInitialized: false
    signal touchpadToggled

    // Not bound to capabilities: they empty on every socket drop and would rewrite input.kdl twice.
    property var configFeatures: []

    property string configValidationOutput: ""
    property bool hasInitialConnection: false
    property bool suppressConfigToast: true
    property bool matugenSuppression: false
    property bool configGenerationPending: false
    property int _layoutRequestRevision: 0
    property int _layoutAppliedRevision: 0
    property int _frameTransitionRevision: 0
    property int _awaitingLayoutReloadRevision: 0
    property string _lastGeneratedAlttabContent: ""
    readonly property bool frameLayoutReady: _layoutAppliedRevision >= _frameTransitionRevision

    // dms/layout.kdl is the source of truth for xray; parsed once before the first regeneration
    property bool layoutXrayEnabled: true
    property bool layoutBarXrayEnabled: true
    property bool _layoutXrayLoaded: false
    property bool _layoutXrayLoading: false

    readonly property string screenshotsDir: Paths.strip(StandardPaths.writableLocation(StandardPaths.PicturesLocation)) + "/Screenshots"
    property string pendingScreenshotPath: ""

    signal windowUrgentChanged
    signal configReloaded

    function setWorkspaces(newMap) {
        root.workspaces = newMap;
        root.allWorkspaces = Object.values(newMap).sort((a, b) => a.idx - b.idx);
    }

    function updateWorkspace(workspaceId, changes) {
        const ws = root.workspaces[workspaceId];
        if (!ws)
            return;
        if (Object.keys(changes).every(key => ws[key] === changes[key]))
            return;
        const updatedWorkspaces = Object.assign({}, root.workspaces);
        updatedWorkspaces[workspaceId] = Object.assign({}, ws, changes);
        setWorkspaces(updatedWorkspaces);
    }

    function validate() {
        validateProcess.running = true;
    }

    function reportedFeatures() {
        return DMSService.capabilities.filter(capability => capability.startsWith("niri."));
    }

    // Each post-26.04 syntax is probed on its own, so a niri git build gets the ones it accepts.
    function supports(feature) {
        return configFeatures.includes("niri." + feature);
    }

    function reportConfigWrite(name, path, exitCode, output) {
        if (exitCode === 0) {
            log.info("Generated", name, "config at", path);
            return;
        }
        log.warn("Failed to write", name, "config, exit code:", exitCode, output);
        const details = output.trim();
        if (details.length > 0)
            ToastService.showError(I18n.tr("Config validation failed"), details, "", "niri-config");
    }

    Component.onCompleted: {
        configFeatures = reportedFeatures();
        fetchOutputs();
        generateNiriInputConfig();
    }

    Connections {
        target: Theme
        enabled: CompositorService.isNiri

        function onScreenTransitionNeeded() {
            root.doScreenTransition();
        }

        function onThemeGenerationStarting() {
            root.suppressNextToast();
        }
    }

    Binding {
        target: Theme
        property: "matugenToastSuppressed"
        value: root.matugenSuppression
    }

    Timer {
        id: suppressToastTimer
        interval: Timing.holdMedium
        onTriggered: root.suppressConfigToast = false
    }

    Timer {
        id: suppressResetTimer
        interval: Timing.holdLong
        onTriggered: root.matugenSuppression = false
    }

    DeferredAction {
        id: configGenerationAction
        onTriggered: root.doGenerateNiriLayoutConfig()
    }

    property int _lastGapValue: -1

    Connections {
        target: SettingsData
        enabled: CompositorService.isNiri
        function onBarConfigsChanged() {
            const newGaps = Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4));
            if (newGaps === root._lastGapValue)
                return;
            root._lastGapValue = newGaps;
            generateNiriLayoutConfig();
        }
    }

    Connections {
        target: DMSService
        function onCapabilitiesReceived() {
            const features = root.reportedFeatures();
            const changed = features.join() !== root.configFeatures.join();
            if (changed)
                root.configFeatures = features;
            if (changed || root.configGenerationPending)
                root.generateNiriLayoutConfig();
            if (root._overviewRulePending) {
                root._overviewRulePending = false;
                root.ensureOverviewRule();
            }
            if (!changed)
                return;
            // input.kdl is first written before the DMS socket reports capabilities
            if (SettingsData.touchpadPinchSensitivity !== 1.0 || SettingsData.niriTabletMapToFocusedWindow || (SettingsData.focusFollowsMouse === 1 && SettingsData.niriFocusFollowsMouseOutputsOnly))
                root.generateNiriInputConfig();
        }
    }

    Connections {
        target: CompositorService
        function onIsNiriChanged() {
            if (!CompositorService.isNiri)
                return;
            generateNiriInputConfig();
            generateNiriLayoutConfig();
        }
    }

    Process {
        id: validateProcess
        command: ["niri", "validate"]
        running: false

        stderr: StdioCollector {
            onStreamFinished: {
                const lines = text.split('\n');
                const trimmedLines = lines.map(line => line.replace(/\s+$/, '')).filter(line => line.length > 0);
                configValidationOutput = trimmedLines.join('\n').trim();
            }
        }

        onExited: exitCode => {
            if (exitCode === 0) {
                configValidationOutput = "";
            } else if (hasInitialConnection && configValidationOutput.length > 0) {
                ToastService.showError(I18n.tr("niri: failed to load config"), configValidationOutput, "", "niri-config");
            }
        }
    }

    Process {
        id: writeConfigProcess
        property string configContent: ""
        property string configPath: ""
        property int requestRevision: 0

        stdout: StdioCollector {
            id: layoutWriteOutput
        }

        onExited: exitCode => {
            root.reportConfigWrite("layout", configPath, exitCode, layoutWriteOutput.text);
            if (exitCode !== 0) {
                if (root._awaitingLayoutReloadRevision === requestRevision)
                    root._awaitingLayoutReloadRevision = 0;
                // Best-effort ack so a failed write can't wedge frame transitions
                root._layoutAppliedRevision = Math.max(root._layoutAppliedRevision, requestRevision);
            }
            if (root.configGenerationPending && root._awaitingLayoutReloadRevision <= root._layoutAppliedRevision)
                configGenerationAction.schedule();
        }
    }

    Process {
        id: writeAlttabProcess
        property string alttabContent: ""
        property string alttabPath: ""

        stdout: StdioCollector {
            id: alttabWriteOutput
        }

        onExited: exitCode => {
            root.reportConfigWrite("alttab", alttabPath, exitCode, alttabWriteOutput.text);
        }
    }

    Process {
        id: writeBlurruleProcess
        property string blurrulePath: ""

        stdout: StdioCollector {
            id: blurruleWriteOutput
        }

        onExited: exitCode => {
            root.reportConfigWrite("wpblur", blurrulePath, exitCode, blurruleWriteOutput.text);
        }
    }

    Process {
        id: writeInputProcess
        property string inputContent: ""
        property string inputPath: ""

        stdout: StdioCollector {
            id: inputWriteOutput
        }

        onExited: exitCode => {
            root.reportConfigWrite("input", inputPath, exitCode, inputWriteOutput.text);
        }
    }

    Process {
        id: writeCursorProcess
        property string cursorContent: ""
        property string cursorPath: ""

        stdout: StdioCollector {
            id: cursorWriteOutput
        }

        onExited: exitCode => {
            root.reportConfigWrite("cursor", cursorPath, exitCode, cursorWriteOutput.text);
        }
    }

    DCommon.DSocket {
        id: eventStreamSocket
        path: root.socketPath
        connected: CompositorService.isNiri

        onConnectionStateChanged: {
            root._touchpadStateInitialized = false;
            if (linkUp) {
                send('"EventStream"');
                fetchOutputs();
            }
        }

        parser: SplitParser {
            onRead: line => {
                try {
                    const event = JSON.parse(line);
                    handleNiriEvent(event);
                } catch (e) {
                    log.warn("Failed to parse event:", line, e);
                }
            }
        }
    }

    DCommon.DSocket {
        id: requestSocket
        path: root.socketPath
        connected: CompositorService.isNiri
    }

    Loader {
        id: outputCycleLoader
        active: CompositorService.isNiri
        sourceComponent: NiriOutputCycle {
            wlrOutputService: WlrOutputService
            socket: requestSocket
            isNiri: CompositorService.isNiri
            currentOutput: root.currentOutput
        }
    }

    function fetchOutputs() {
        if (!CompositorService.isNiri)
            return;
        Proc.runCommand("niri-fetch-outputs", ["niri", "msg", "-j", "outputs"], (output, exitCode) => {
            if (exitCode !== 0) {
                log.warn("Failed to fetch outputs, exit code:", exitCode);
                return;
            }
            try {
                const outputsData = JSON.parse(output);
                outputs = outputsData;
                log.info("Loaded", Object.keys(outputsData).length, "outputs");
                updateDisplayScales();
                if (windows.length > 0) {
                    windows = sortWindowsByLayout(windows);
                }
            } catch (e) {
                log.warn("Failed to parse outputs:", e);
            }
        });
    }

    function cycleSingleOutput() {
        if (!outputCycleLoader.item)
            return "OUTPUT_CYCLE_UNSUPPORTED";
        return outputCycleLoader.item.cycleSingleOutput();
    }

    function updateDisplayScales() {
        if (!outputs || Object.keys(outputs).length === 0)
            return;
        const scales = {};
        for (const outputName in outputs) {
            const output = outputs[outputName];
            if (output.logical && output.logical.scale !== undefined) {
                scales[outputName] = output.logical.scale;
            }
        }

        if (sameScales(displayScales, scales))
            return;
        displayScales = scales;
    }

    function sameScales(a, b) {
        const names = Object.keys(a);
        if (names.length !== Object.keys(b).length)
            return false;
        return names.every(name => a[name] === b[name]);
    }

    function sortWindowsByLayout(windowList) {
        const enriched = windowList.map(w => {
            const ws = workspaces[w.workspace_id];
            if (!ws) {
                return {
                    "window": w,
                    "outputX": 999999,
                    "outputY": 999999,
                    "wsIdx": 999999,
                    "col": 999999,
                    "row": 999999
                };
            }

            const outputInfo = outputs[ws.output];
            const outputX = (outputInfo && outputInfo.logical) ? outputInfo.logical.x : 999999;
            const outputY = (outputInfo && outputInfo.logical) ? outputInfo.logical.y : 999999;

            const pos = w.layout?.pos_in_scrolling_layout;
            const col = (pos && pos.length >= 2) ? pos[0] : 999999;
            const row = (pos && pos.length >= 2) ? pos[1] : 999999;

            return {
                "window": w,
                "outputX": outputX,
                "outputY": outputY,
                "wsIdx": ws.idx,
                "col": col,
                "row": row
            };
        });

        enriched.sort((a, b) => {
            if (a.outputX !== b.outputX)
                return a.outputX - b.outputX;
            if (a.outputY !== b.outputY)
                return a.outputY - b.outputY;
            if (a.wsIdx !== b.wsIdx)
                return a.wsIdx - b.wsIdx;
            if (a.col !== b.col)
                return a.col - b.col;
            if (a.row !== b.row)
                return a.row - b.row;
            return a.window.id - b.window.id;
        });

        return enriched.map(e => e.window);
    }

    function handleNiriEvent(event) {
        const eventType = Object.keys(event)[0];

        switch (eventType) {
        case 'WorkspacesChanged':
            handleWorkspacesChanged(event.WorkspacesChanged);
            break;
        case 'WorkspaceActivated':
            handleWorkspaceActivated(event.WorkspaceActivated);
            break;
        case 'WorkspaceActiveWindowChanged':
            handleWorkspaceActiveWindowChanged(event.WorkspaceActiveWindowChanged);
            break;
        case 'WindowFocusChanged':
            handleWindowFocusChanged(event.WindowFocusChanged);
            break;
        case 'WindowsChanged':
            handleWindowsChanged(event.WindowsChanged);
            break;
        case 'WindowClosed':
            handleWindowClosed(event.WindowClosed);
            break;
        case 'WindowOpenedOrChanged':
            handleWindowOpenedOrChanged(event.WindowOpenedOrChanged);
            break;
        case 'WindowLayoutsChanged':
            handleWindowLayoutsChanged(event.WindowLayoutsChanged);
            break;
        case 'OutputsChanged':
            handleOutputsChanged(event.OutputsChanged);
            break;
        case 'OverviewOpenedOrClosed':
            handleOverviewChanged(event.OverviewOpenedOrClosed);
            break;
        case 'ConfigLoaded':
            handleConfigLoaded(event.ConfigLoaded);
            break;
        case 'KeyboardLayoutsChanged':
            handleKeyboardLayoutsChanged(event.KeyboardLayoutsChanged);
            break;
        case 'KeyboardLayoutSwitched':
            handleKeyboardLayoutSwitched(event.KeyboardLayoutSwitched);
            break;
        case 'TouchpadToggled':
            handleTouchpadToggled(event.TouchpadToggled);
            break;
        case 'WorkspaceUrgencyChanged':
            handleWorkspaceUrgencyChanged(event.WorkspaceUrgencyChanged);
            break;
        case 'WindowUrgencyChanged':
            handleWindowUrgencyChanged(event.WindowUrgencyChanged);
            break;
        case 'ScreenshotCaptured':
            handleScreenshotCaptured(event.ScreenshotCaptured);
            break;
        case 'CastsChanged':
            handleCastsChanged(event.CastsChanged);
            break;
        case 'CastStartedOrChanged':
            handleCastStartedOrChanged(event.CastStartedOrChanged);
            break;
        case 'CastStopped':
            handleCastStopped(event.CastStopped);
            break;
        }
    }

    function updateTouchpadState(enabled, forceOsd) {
        const showOsd = forceOsd || (_touchpadStateInitialized && touchpadEnabled !== enabled);
        touchpadEnabled = enabled;
        _touchpadStateInitialized = true;
        if (showOsd)
            touchpadToggled();
    }

    function handleTouchpadToggled(data) {
        // Each subscription starts with a snapshot; only later changes show the OSD.
        updateTouchpadState(data.on, false);
    }

    function handleWorkspacesChanged(data) {
        const newWorkspaces = {};

        for (const ws of data.workspaces) {
            const oldWs = root.workspaces[ws.id];
            newWorkspaces[ws.id] = ws;
            if (ws.active_window_id === undefined && oldWs && oldWs.active_window_id !== undefined) {
                newWorkspaces[ws.id].active_window_id = oldWs.active_window_id;
            }
        }

        setWorkspaces(newWorkspaces);

        focusedWorkspaceIndex = allWorkspaces.findIndex(w => w.is_focused);
        if (focusedWorkspaceIndex >= 0) {
            const focusedWs = allWorkspaces[focusedWorkspaceIndex];
            focusedWorkspaceId = focusedWs.id;
            currentOutput = focusedWs.output || "";
        } else {
            focusedWorkspaceIndex = 0;
            focusedWorkspaceId = "";
        }

        updateCurrentOutputWorkspaces();
    }

    function handleWorkspaceActivated(data) {
        const ws = root.workspaces[data.id];
        if (!ws) {
            return;
        }
        const output = ws.output;

        const updatedWorkspaces = {};

        for (const id in root.workspaces) {
            const workspace = root.workspaces[id];
            const got_activated = workspace.id === data.id;

            const updatedWs = {};
            for (let prop in workspace) {
                updatedWs[prop] = workspace[prop];
            }

            if (workspace.output === output) {
                updatedWs.is_active = got_activated;
            }

            if (data.focused) {
                updatedWs.is_focused = got_activated;
            }

            updatedWorkspaces[id] = updatedWs;
        }

        setWorkspaces(updatedWorkspaces);

        if (!data.focused) {
            updateCurrentOutputWorkspaces();
            return;
        }

        focusedWorkspaceId = data.id;
        focusedWorkspaceIndex = allWorkspaces.findIndex(w => w.id === data.id);

        if (focusedWorkspaceIndex >= 0) {
            currentOutput = allWorkspaces[focusedWorkspaceIndex].output || "";
        }

        updateCurrentOutputWorkspaces();
    }

    function handleWindowFocusChanged(data) {
        const focusedWindowId = data.id;
        if (focusedWindowId !== null && focusedWindowId !== undefined)
            lastFocusedWindowId = focusedWindowId;

        // Only clone windows whose focus flag changes; skip reassignment if nothing changed.
        let focusedWindow = null;
        let changed = false;
        const updatedWindows = new Array(windows.length);

        for (var i = 0; i < windows.length; i++) {
            const w = windows[i];
            const isFocused = w.id === focusedWindowId;
            if (!!w.is_focused === isFocused) {
                updatedWindows[i] = w;
                if (isFocused)
                    focusedWindow = w;
                continue;
            }
            const updatedWindow = Object.assign({}, w, {
                "is_focused": isFocused
            });
            if (isFocused)
                focusedWindow = updatedWindow;
            updatedWindows[i] = updatedWindow;
            changed = true;
        }

        if (changed)
            windows = updatedWindows;

        if (!focusedWindow)
            return;
        updateWorkspace(focusedWindow.workspace_id, {
            "active_window_id": focusedWindowId
        });
    }

    function handleWorkspaceActiveWindowChanged(data) {
        const ws = root.workspaces[data.workspace_id];
        if (ws) {
            if (ws.is_focused && data.active_window_id !== null && data.active_window_id !== undefined)
                lastFocusedWindowId = data.active_window_id;
            updateWorkspace(data.workspace_id, {
                "active_window_id": data.active_window_id
            });
        }

        if (!ws?.is_focused)
            return;

        let changed = false;
        const updatedWindows = new Array(windows.length);

        for (var i = 0; i < windows.length; i++) {
            const w = windows[i];
            let isFocused;
            if (data.active_window_id !== null && data.active_window_id !== undefined) {
                isFocused = (w.id == data.active_window_id);
            } else {
                isFocused = w.workspace_id == data.workspace_id ? false : !!w.is_focused;
            }
            if (!!w.is_focused === isFocused) {
                updatedWindows[i] = w;
                continue;
            }
            updatedWindows[i] = Object.assign({}, w, {
                "is_focused": isFocused
            });
            changed = true;
        }

        if (changed)
            windows = updatedWindows;
    }

    function handleWindowsChanged(data) {
        windows = sortWindowsByLayout(data.windows);
    }

    function handleWindowClosed(data) {
        windows = windows.filter(w => w.id !== data.id);
    }

    function differsOnlyInTitle(previous, next) {
        if (previous.title === next.title)
            return false;
        const keys = new Set([...Object.keys(previous), ...Object.keys(next)]);
        for (const key of keys) {
            if (key !== "title" && JSON.stringify(previous[key]) !== JSON.stringify(next[key]))
                return false;
        }
        return true;
    }

    function handleWindowOpenedOrChanged(data) {
        if (!data.window)
            return;
        const window = data.window;
        const existingIndex = windows.findIndex(w => w.id === window.id);
        if (existingIndex < 0) {
            windows = sortWindowsByLayout([...windows, window]);
            return;
        }

        const updatedWindows = [...windows];
        updatedWindows[existingIndex] = window;
        if (!differsOnlyInTitle(windows[existingIndex], window)) {
            windows = sortWindowsByLayout(updatedWindows);
            return;
        }
        titleOnlyWindowsUpdate = true;
        windows = updatedWindows;
        titleOnlyWindowsUpdate = false;
    }

    function handleWindowLayoutsChanged(data) {
        if (!data.changes)
            return;
        const updatedWindows = [...windows];
        let hasChanges = false;

        for (const change of data.changes) {
            const windowId = change[0];
            const layoutData = change[1];

            const windowIndex = updatedWindows.findIndex(w => w.id === windowId);
            if (windowIndex < 0)
                continue;
            const updatedWindow = {};
            for (var prop in updatedWindows[windowIndex]) {
                updatedWindow[prop] = updatedWindows[windowIndex][prop];
            }
            updatedWindow.layout = layoutData;
            updatedWindows[windowIndex] = updatedWindow;
            hasChanges = true;
        }

        if (!hasChanges)
            return;
        windows = sortWindowsByLayout(updatedWindows);
    }

    function handleOutputsChanged(data) {
        if (!data.outputs)
            return;
        outputs = data.outputs;
        updateDisplayScales();
        windows = sortWindowsByLayout(windows);
    }

    function handleOverviewChanged(data) {
        inOverview = data.is_open;
    }

    function handleConfigLoaded(data) {
        if (data.failed) {
            validateProcess.running = true;
            // Best-effort ack: a rejected reload must not wedge frame transitions
            if (_awaitingLayoutReloadRevision > _layoutAppliedRevision) {
                _layoutAppliedRevision = _awaitingLayoutReloadRevision;
                _awaitingLayoutReloadRevision = 0;
            }
            if (configGenerationPending)
                configGenerationAction.schedule();
            return;
        }

        configValidationOutput = "";
        ToastService.dismissCategory("niri-config");
        fetchOutputs();
        if (_awaitingLayoutReloadRevision > _layoutAppliedRevision) {
            _layoutAppliedRevision = _awaitingLayoutReloadRevision;
            _awaitingLayoutReloadRevision = 0;
        }
        if (configGenerationPending)
            configGenerationAction.schedule();
        configReloaded();

        if (hasInitialConnection && !suppressConfigToast && !matugenSuppression && SessionData.showConfigReloadToast)
            ToastService.showInfo(I18n.tr("niri: config reloaded"), "", "", "niri-config");

        if (!hasInitialConnection) {
            hasInitialConnection = true;
            suppressToastTimer.start();
        }
    }

    function handleKeyboardLayoutsChanged(data) {
        keyboardLayoutNames = data.keyboard_layouts.names;
        currentKeyboardLayoutIndex = data.keyboard_layouts.current_idx;
    }

    function handleKeyboardLayoutSwitched(data) {
        currentKeyboardLayoutIndex = data.idx;
    }

    function handleWorkspaceUrgencyChanged(data) {
        if (!root.workspaces[data.id])
            return;
        updateWorkspace(data.id, {
            "is_urgent": data.urgent
        });

        windowUrgentChanged();
    }

    function handleWindowUrgencyChanged(data) {
        const windowIndex = windows.findIndex(w => w.id === data.id);
        if (windowIndex < 0)
            return;
        const updatedWindows = [...windows];
        const updatedWindow = {};
        for (let prop in updatedWindows[windowIndex]) {
            updatedWindow[prop] = updatedWindows[windowIndex][prop];
        }
        updatedWindow.is_urgent = data.urgent;
        updatedWindows[windowIndex] = updatedWindow;
        windows = updatedWindows;

        windowUrgentChanged();
    }

    function handleScreenshotCaptured(data) {
        if (!data.path)
            return;
        if (pendingScreenshotPath && data.path === pendingScreenshotPath) {
            const editor = Quickshell.env("DMS_SCREENSHOT_EDITOR");
            let command;
            if (editor === "satty" || !editor) {
                command = ["satty", "-f", data.path];
            } else if (editor === "swappy") {
                command = ["swappy", "-f", data.path];
            } else {
                // Custom command with %path% placeholder
                command = editor.split(" ").map(arg => arg === "%path%" ? data.path : arg);
            }
            Quickshell.execDetached({
                "command": command
            });
            pendingScreenshotPath = "";
        }
    }

    // Background screen readers that niri lists as casts but that share nothing.
    readonly property var backgroundCastProcesses: ["wluma"]

    FileView {
        id: castProcessName
        blockAllReads: true
        printErrors: false
    }

    // niri reports the shell's own window previews as casts once they request a second frame.
    function isHiddenCast(cast) {
        if (cast.pid === Quickshell.processId)
            return true;
        castProcessName.path = "/proc/" + cast.pid + "/comm";
        return backgroundCastProcesses.includes(castProcessName.text().trim());
    }

    function handleCastsChanged(data) {
        casts = (data.casts || []).filter(cast => !isHiddenCast(cast));
    }

    function handleCastStartedOrChanged(data) {
        if (!data.cast || isHiddenCast(data.cast))
            return;
        const cast = data.cast;
        const existingIndex = casts.findIndex(c => c.stream_id === cast.stream_id);
        if (existingIndex >= 0) {
            const updatedCasts = [...casts];
            updatedCasts[existingIndex] = cast;
            casts = updatedCasts;
        } else {
            casts = [...casts, cast];
        }
    }

    function handleCastStopped(data) {
        casts = casts.filter(c => c.stream_id !== data.stream_id);
    }

    function updateCurrentOutputWorkspaces() {
        if (!currentOutput) {
            currentOutputWorkspaces = allWorkspaces;
            return;
        }

        const outputWs = allWorkspaces.filter(w => w.output === currentOutput);
        currentOutputWorkspaces = outputWs;
    }

    function send(request) {
        if (!CompositorService.isNiri || !requestSocket.connected)
            return false;
        requestSocket.send(request);
        return true;
    }

    function doScreenTransition() {
        return send({
            "Action": {
                "DoScreenTransition": {
                    "delay_ms": 0
                }
            }
        });
    }

    function toggleOverview() {
        return send({
            "Action": {
                "ToggleOverview": {}
            }
        });
    }

    function closeOverview() {
        return send({
            "Action": {
                "CloseOverview": {}
            }
        });
    }

    function focusMonitor(outputName) {
        return send({
            "Action": {
                "FocusMonitor": {
                    "output": outputName
                }
            }
        });
    }

    function focusColumnLeft(outputName) {
        if (outputName && outputName !== currentOutput)
            focusMonitor(outputName);
        return send({
            "Action": {
                "FocusColumnLeft": {}
            }
        });
    }

    function focusColumnRight(outputName) {
        if (outputName && outputName !== currentOutput)
            focusMonitor(outputName);
        return send({
            "Action": {
                "FocusColumnRight": {}
            }
        });
    }

    function switchToWorkspace(workspaceId) {
        return send({
            "Action": {
                "FocusWorkspace": {
                    "reference": {
                        "Id": workspaceId
                    }
                }
            }
        });
    }

    function focusWindow(windowId) {
        return send({
            "Action": {
                "FocusWindow": {
                    "id": windowId
                }
            }
        });
    }

    function powerOffMonitors() {
        return send({
            "Action": {
                "PowerOffMonitors": {}
            }
        });
    }

    function powerOnMonitors() {
        return send({
            "Action": {
                "PowerOnMonitors": {}
            }
        });
    }

    function cycleKeyboardLayout() {
        return send({
            "Action": {
                "SwitchLayout": {
                    "layout": "Next"
                }
            }
        });
    }

    function quit() {
        return send({
            "Action": {
                "Quit": {
                    "skip_confirmation": true
                }
            }
        });
    }

    function screenshot() {
        Paths.mkdir(screenshotsDir);
        pendingScreenshotPath = "";
        const timestamp = Date.now();
        const path = `${screenshotsDir}/dms-screenshot-${timestamp}.png`;
        pendingScreenshotPath = path;

        return send({
            "Action": {
                "Screenshot": {
                    "show_pointer": true,
                    "path": path
                }
            }
        });
    }

    function screenshotScreen() {
        Paths.mkdir(screenshotsDir);
        pendingScreenshotPath = "";
        const timestamp = Date.now();
        const path = `${screenshotsDir}/dms-screenshot-${timestamp}.png`;
        pendingScreenshotPath = path;

        return send({
            "Action": {
                "ScreenshotScreen": {
                    "write_to_disk": true,
                    "show_pointer": true,
                    "path": path
                }
            }
        });
    }

    function screenshotWindow() {
        Paths.mkdir(screenshotsDir);
        pendingScreenshotPath = "";
        const timestamp = Date.now();
        const path = `${screenshotsDir}/dms-screenshot-${timestamp}.png`;
        pendingScreenshotPath = path;

        return send({
            "Action": {
                "ScreenshotWindow": {
                    "write_to_disk": true,
                    "show_pointer": true,
                    "path": path
                }
            }
        });
    }

    function getCurrentOutputWorkspaces() {
        return currentOutputWorkspaces.slice();
    }

    function getCurrentWorkspaceNumber() {
        if (focusedWorkspaceIndex >= 0 && focusedWorkspaceIndex < allWorkspaces.length) {
            return allWorkspaces[focusedWorkspaceIndex].idx;
        }
        return 1;
    }

    function getCurrentKeyboardLayoutName() {
        if (currentKeyboardLayoutIndex >= 0 && currentKeyboardLayoutIndex < keyboardLayoutNames.length) {
            return keyboardLayoutNames[currentKeyboardLayoutIndex];
        }
        return "";
    }

    function suppressNextToast() {
        matugenSuppression = true;
        suppressResetTimer.restart();
    }

    function sortToplevels(toplevels) {
        if (!toplevels || toplevels.length === 0 || !CompositorService.isNiri || windows.length === 0) {
            return [...toplevels];
        }

        return _matchAndEnrichToplevels(toplevels, sortWindowsByLayout(windows), true);
    }

    function _matchAndEnrichToplevels(toplevels, niriWindows, includeUnmatched = false) {
        if (niriWindows.length === 0)
            return includeUnmatched ? [...toplevels] : [];

        const byAppId = new Map();
        for (const toplevel of toplevels) {
            const appId = toplevel.appId;
            const group = byAppId.get(appId);
            if (group)
                group.push(toplevel);
            else
                byAppId.set(appId, [toplevel]);
        }

        const usedToplevels = new Set();
        const result = [];

        for (const niriWindow of niriWindows) {
            let bestMatch = null;
            let bestScore = -1;

            for (const toplevel of byAppId.get(niriWindow.app_id) ?? []) {
                if (usedToplevels.has(toplevel))
                    continue;

                let score = 1;
                if (niriWindow.title && toplevel.title) {
                    if (toplevel.title === niriWindow.title) {
                        score = 3;
                    } else if (toplevel.title.includes(niriWindow.title) || niriWindow.title.includes(toplevel.title)) {
                        score = 2;
                    }
                }

                if (score > bestScore) {
                    bestScore = score;
                    bestMatch = toplevel;
                    if (score === 3)
                        break;
                }
            }

            if (!bestMatch)
                continue;
            usedToplevels.add(bestMatch);

            const workspace = workspaces[niriWindow.workspace_id];
            const isFocused = niriWindow.is_focused ?? (workspace && workspace.active_window_id === niriWindow.id) ?? false;

            const enrichedToplevel = {
                "appId": bestMatch.appId,
                "title": bestMatch.title,
                "sourceToplevel": bestMatch,
                "activated": isFocused,
                "niriWindowId": niriWindow.id,
                "niriWorkspaceId": niriWindow.workspace_id,
                "activate": function () {
                    return NiriService.focusWindow(niriWindow.id);
                },
                "close": function () {
                    if (bestMatch.close)
                        return bestMatch.close();
                    return false;
                }
            };

            for (let prop in bestMatch) {
                if (!(prop in enrichedToplevel))
                    enrichedToplevel[prop] = bestMatch[prop];
            }

            result.push(enrichedToplevel);
        }

        if (includeUnmatched) {
            for (const toplevel of toplevels) {
                if (!usedToplevels.has(toplevel))
                    result.push(toplevel);
            }
        }

        return result;
    }

    function filterCurrentWorkspace(toplevels, screenName) {
        let currentWorkspaceId = null;

        for (var i = 0; i < allWorkspaces.length; i++) {
            const ws = allWorkspaces[i];
            if (ws.output === screenName && ws.is_active) {
                currentWorkspaceId = ws.id;
                break;
            }
        }

        if (currentWorkspaceId === null)
            return toplevels;

        if (toplevels.length > 0 && toplevels[0].niriWorkspaceId !== undefined)
            return toplevels.filter(t => t.niriWorkspaceId === currentWorkspaceId);

        return _matchAndEnrichToplevels(toplevels, windows.filter(nw => nw.workspace_id === currentWorkspaceId));
    }

    function filterCurrentDisplay(toplevels, screenName) {
        if (!toplevels || toplevels.length === 0 || !screenName)
            return toplevels;

        const outputWorkspaceIds = new Set();
        for (var i = 0; i < allWorkspaces.length; i++) {
            const ws = allWorkspaces[i];
            if (ws.output === screenName)
                outputWorkspaceIds.add(ws.id);
        }

        if (outputWorkspaceIds.size === 0)
            return toplevels;

        if (toplevels.length > 0 && toplevels[0].niriWorkspaceId !== undefined)
            return toplevels.filter(t => outputWorkspaceIds.has(t.niriWorkspaceId));

        return _matchAndEnrichToplevels(toplevels, windows.filter(nw => outputWorkspaceIds.has(nw.workspace_id)));
    }

    function setLayoutXray(enabled) {
        layoutXrayEnabled = enabled;
        _layoutXrayLoaded = true;
        generateNiriLayoutConfig();
    }

    function setLayoutBarXray(enabled) {
        layoutBarXrayEnabled = enabled;
        _layoutXrayLoaded = true;
        generateNiriLayoutConfig();
    }

    function loadLayoutXrayState() {
        if (_layoutXrayLoading)
            return;
        _layoutXrayLoading = true;
        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        Proc.runCommand("niri-read-layout-xray", ["cat", configDir + "/niri/dms/layout.kdl"], (output, exitCode) => {
            _layoutXrayLoading = false;
            if (!_layoutXrayLoaded) {
                const content = exitCode === 0 ? output : "";
                layoutXrayEnabled = !content.includes("xray false");
                layoutBarXrayEnabled = !content.includes("// bar-xray off");
                _layoutXrayLoaded = true;
            }
            if (configGenerationPending)
                configGenerationAction.schedule();
        });
    }

    function generateNiriLayoutConfig(frameTransition) {
        if (!CompositorService.isNiri)
            return;
        _layoutRequestRevision++;
        if (frameTransition === true)
            _frameTransitionRevision = _layoutRequestRevision;
        suppressNextToast();
        configGenerationPending = true;
        configGenerationAction.schedule();
    }

    // niri's own defaults stay untouched until the user moves the shell-wide slider
    function niriBlurBlock(strength) {
        if (!(strength > 0))
            return "";
        const blur = BlurStrength.niriBlur(strength);
        return `

blur {
    passes ${blur.passes}
    offset ${blur.offset}
}`;
    }

    // niri 26.04 has no kind="hide", so the popup is blacked out instead
    function popupScreencastRule() {
        if (typeof SettingsData === "undefined" || !SettingsData.notificationHideFromScreenShare)
            return "";
        const kind = supports("layer-block-out-kind") ? ` kind="hide"` : "";
        return `

layer-rule {
    match namespace="^dms:notification-popup$"
    block-out-from "screencast"${kind}
}`;
    }

    function doGenerateNiriLayoutConfig() {
        if (writeConfigProcess.running || _awaitingLayoutReloadRevision > _layoutAppliedRevision)
            return;
        if (!_layoutXrayLoaded) {
            loadLayoutXrayState();
            return;
        }
        if (DMSService.capabilities.length === 0)
            return;
        configGenerationPending = false;
        log.debug("Generating layout config...");

        const defaultGaps = typeof SettingsData !== "undefined" ? Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4)) : 4;
        const defaultBorderSize = 2;

        const cornerRadius = Theme.windowRadius;
        const gapsOverride = typeof SettingsData !== "undefined" ? SettingsData.niriLayoutGapsOverride : -1;
        const manageGaps = gapsOverride !== -2;
        const gaps = gapsOverride >= 0 ? gapsOverride : defaultGaps;
        const borderSize = (typeof SettingsData !== "undefined" && SettingsData.niriLayoutBorderSize >= 0) ? SettingsData.niriLayoutBorderSize : defaultBorderSize;
        const frameEnabled = typeof SettingsData !== "undefined" && SettingsData.frameEnabled;
        // dms:frame only in separate mode — connected-mode frame blur overlaps windows via popouts/arcs
        const excludeNamespaces = ["dms:bar", "dms:dankisland"];
        if (frameEnabled && SettingsData.frameMode !== "connected")
            excludeNamespaces.push("dms:frame");

        let xrayRules = "";
        if (!layoutXrayEnabled) {
            const excludeLines = layoutBarXrayEnabled ? excludeNamespaces.map(ns => `\n    exclude namespace="^${ns}$"`).join("") : "";
            xrayRules += `

layer-rule {${excludeLines}
    background-effect {
        xray false
    }
}

window-rule {
    match app-id="^(dev.duxlabs.shell|com.danklinux.dms|dev.duxlabs.files|dev.duxlabs.calendar)$"
    background-effect {
        xray false
    }
}`;
        }
        // Marker persists the preference even while the rule has no target
        if (!layoutBarXrayEnabled)
            xrayRules += `

// bar-xray off`;

        const dmsWarning = `// ! DO NOT EDIT !
// ! AUTO-GENERATED BY DMS !
// ! CHANGES WILL BE OVERWRITTEN !
// ! PLACE YOUR CUSTOM CONFIGURATION ELSEWHERE !

`;

        const layoutLines = [];
        if (manageGaps)
            layoutLines.push(`    gaps ${gaps}`, "");
        layoutLines.push("    border {", `        width ${borderSize}`, "    }", "", "    focus-ring {", `        width ${borderSize}`, "    }");
        if (supports("transparent-fullscreen-backdrop") && typeof SettingsData !== "undefined" && SettingsData.niriLayoutTransparentBackdrop)
            layoutLines.push("", "    fullscreen-backdrop-color \"transparent\"");

        const configContent = dmsWarning + `layout {
${layoutLines.join("\n")}
}

window-rule {
    geometry-corner-radius ${cornerRadius}
    clip-to-geometry true
    tiled-state true
    draw-border-with-background false
}` + niriBlurBlock(typeof SettingsData !== "undefined" ? SettingsData.blurStrength : 0) + xrayRules + popupScreencastRule();

        const alttabContent = dmsWarning + `recent-windows {
    highlight {
        corner-radius ${cornerRadius}
    }
}`;

        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        const niriDmsDir = configDir + "/niri/dms";
        const configPath = niriDmsDir + "/layout.kdl";
        const alttabPath = niriDmsDir + "/alttab.kdl";

        writeConfigProcess.configContent = configContent;
        writeConfigProcess.configPath = configPath;
        writeConfigProcess.requestRevision = _layoutRequestRevision;
        writeConfigProcess.command = replaceFileCommand(configPath, configContent);
        _awaitingLayoutReloadRevision = Math.max(_awaitingLayoutReloadRevision, _layoutRequestRevision);
        writeConfigProcess.running = true;

        if (_lastGeneratedAlttabContent !== alttabContent) {
            _lastGeneratedAlttabContent = alttabContent;
            writeAlttabProcess.alttabContent = alttabContent;
            writeAlttabProcess.alttabPath = alttabPath;
            writeAlttabProcess.command = replaceFileCommand(alttabPath, alttabContent);
            writeAlttabProcess.running = true;
        }

        ensureDmsConfigFiles(niriDmsDir);
    }

    property bool _dmsConfigFilesEnsured: false

    function ensureDmsConfigFiles(niriDmsDir) {
        if (_dmsConfigFilesEnsured)
            return;
        _dmsConfigFilesEnsured = true;
        const script = `mkdir -p "${niriDmsDir}" && for f in outputs binds cursor environment windowrules colors alttab layout input animations; do [ -f "${niriDmsDir}/$f.kdl" ] || touch "${niriDmsDir}/$f.kdl"; done`;
        Proc.runCommand("niri-ensure-dms-configs", ["sh", "-c", script], (output, exitCode) => {
            if (exitCode !== 0)
                log.warn("Failed to ensure dms config files, exit code:", exitCode);
        });
    }

    property bool _overviewRulePending: false

    function ensureOverviewRule() {
        if (DMSService.capabilities.length === 0) {
            _overviewRulePending = true;
            return;
        }
        if (!supports("type-in-overview"))
            return;
        Proc.runCommand("niri-ensure-overview-rule", ["sh", "-c", `grep -qs focus-on-type-in-overview "\${XDG_CONFIG_HOME:-\$HOME/.config}/niri/dms/windowrules.kdl" || "${Proc.dmsBin}" config windowrules reorder niri "[]"`]);
    }

    function generateNiriBlurrule() {
        log.debug("Generating wpblur config...");

        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        const niriDmsDir = configDir + "/niri/dms";
        const blurrulePath = niriDmsDir + "/wpblur.kdl";
        const sourceBlurrulePath = Paths.strip(Qt.resolvedUrl("niri-wpblur.kdl"));

        writeBlurruleProcess.blurrulePath = blurrulePath;
        writeBlurruleProcess.command = ["sh", "-c", `"${Proc.dmsBin}" niri-write-config "${blurrulePath}" < "${sourceBlurrulePath}" 2>&1`];
        writeBlurruleProcess.running = true;
    }

    function generateNiriAnimationsConfig() {
        if (!CompositorService.isNiri)
            return;

        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        const animationsPath = configDir + "/niri/dms/animations.kdl";
        const content = CompositorAnimations.generate("niri", typeof SettingsData !== "undefined" ? SettingsData : {});

        // Same-id calls coalesce in Proc's debounce, so a burst of setting writes is one file write
        Proc.runCommand("niri-write-animations", replaceFileCommand(animationsPath, content), (output, exitCode) => reportConfigWrite("animations", animationsPath, exitCode, output));
    }

    function generateNiriCursorConfig() {
        if (!CompositorService.isNiri)
            return;

        log.debug("Generating cursor config...");

        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        const niriDmsDir = configDir + "/niri/dms";
        const cursorPath = niriDmsDir + "/cursor.kdl";

        const settings = typeof SettingsData !== "undefined" ? SettingsData.cursorSettings : null;
        if (!settings) {
            writeCursorProcess.cursorContent = "";
            writeCursorProcess.cursorPath = cursorPath;
            writeCursorProcess.command = ["sh", "-c", `mkdir -p "${niriDmsDir}" && : > "${cursorPath}"`];
            writeCursorProcess.running = true;
            return;
        }

        const themeName = settings.theme === "System Default" ? (SettingsData.systemDefaultCursorTheme || "") : settings.theme;
        const size = Number(settings.size) || 24;
        const hideWhenTyping = settings.niri?.hideWhenTyping || false;
        const hideAfterMs = settings.niri?.hideAfterInactiveMs || 0;

        const isDefaultConfig = !themeName && size === 24 && !hideWhenTyping && hideAfterMs === 0;
        if (isDefaultConfig) {
            writeCursorProcess.cursorContent = "";
            writeCursorProcess.cursorPath = cursorPath;
            writeCursorProcess.command = ["sh", "-c", `mkdir -p "${niriDmsDir}" && : > "${cursorPath}"`];
            writeCursorProcess.running = true;
            return;
        }

        const dmsWarning = `// ! DO NOT EDIT !
// ! AUTO-GENERATED BY DMS !
// ! CHANGES WILL BE OVERWRITTEN !
// ! PLACE YOUR CUSTOM CONFIGURATION ELSEWHERE !

`;

        let cursorContent = dmsWarning + `cursor {\n`;

        if (themeName)
            cursorContent += `    xcursor-theme ${kdlString(themeName)}\n`;

        cursorContent += `    xcursor-size ${size}\n`;

        if (hideWhenTyping)
            cursorContent += `    hide-when-typing\n`;

        if (hideAfterMs > 0)
            cursorContent += `    hide-after-inactive-ms ${hideAfterMs}\n`;

        cursorContent += `}`;

        writeCursorProcess.cursorContent = cursorContent;
        writeCursorProcess.cursorPath = cursorPath;

        writeCursorProcess.command = replaceFileCommand(cursorPath, cursorContent);
        writeCursorProcess.running = true;
    }

    // value is "" (empty fragment), "qtengine" or "qt5ct". An unchanged file is left alone: rewriting it reloads niri.
    function generateNiriEnvironmentConfig(value, done) {
        if (!CompositorService.isNiri) {
            if (done)
                done(false);
            return;
        }

        const theme = CompositorService.checkedQtPlatformTheme(value);
        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        const niriDmsDir = configDir + "/niri/dms";
        const environmentPath = niriDmsDir + "/environment.kdl";
        const content = theme ? `// ! DO NOT EDIT !
// ! AUTO-GENERATED BY DMS !
// ! CHANGES WILL BE OVERWRITTEN !
// ! PLACE YOUR CUSTOM CONFIGURATION ELSEWHERE !

environment {
    QT_QPA_PLATFORMTHEME "${theme}"
}
` : "";
        const script = 'exec 2>&1; mkdir -p "$1" || exit 1; printf \'%s\' "$3" | cmp -s - "$2" && exit 3; if [ -z "$3" ]; then : > "$2"; else printf \'%s\' "$3" | "$4" niri-write-config "$2"; fi 2>&1';
        Proc.runCommand(null, ["sh", "-c", script, "sh", niriDmsDir, environmentPath, content, Proc.dmsBin], (output, exitCode) => {
            if (exitCode !== 3)
                reportConfigWrite("environment", environmentPath, exitCode, output);
            if (done)
                done(exitCode === 0 || exitCode === 3);
        });
    }

    // dms validates with the running niri and keeps the old file when niri rejects the new one.
    function replaceFileCommand(path, content) {
        const body = content.endsWith("\n") ? content : content + "\n";
        return ["sh", "-c", 'printf \'%s\' "$3" | "$1" niri-write-config "$2" 2>&1', "sh", Proc.dmsBin, path, body];
    }

    function kdlString(value) {
        return `"${String(value).replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
    }

    function applyOutputConfig(outputName, config, callback) {
        if (!CompositorService.isNiri || !outputName) {
            if (callback)
                callback(false, "Invalid config");
            return;
        }

        const commands = [];
        const add = (...args) => commands.push(["niri", "msg", "output", outputName, ...args].map(arg => SessionService.escapeShellArg(String(arg))).join(" "));

        if (config.disabled !== undefined) {
            add(config.disabled ? "off" : "on");
            if (config.disabled) {
                const fullDisableCommand = "{ " + commands.join(" && ") + "; } 2>&1";
                Proc.runCommand("niri-output-config-" + outputName, ["sh", "-c", fullDisableCommand], (output, exitCode) => {
                    if (exitCode !== 0) {
                        log.warn("Failed to apply output config:", outputName, "exit:", exitCode, output);
                        if (callback)
                            callback(false, output);
                        return;
                    }
                    fetchOutputs();
                    if (callback)
                        callback(true, "Success");
                });
                return;
            }
        }

        if (config.position !== undefined) {
            add("position", "set", config.position.x, config.position.y);
        }

        if (config.mode !== undefined) {
            add("mode", config.mode);
        }

        if (config.vrrOnDemand !== undefined) {
            add("vrr", "--on-demand", config.vrrOnDemand ? "on" : "off");
        } else if (config.vrr !== undefined) {
            add("vrr", config.vrr ? "on" : "off");
        }

        if (config.scale !== undefined) {
            add("scale", config.scale);
        }

        if (config.transform !== undefined) {
            add("transform", config.transform);
        }

        if (commands.length === 0) {
            if (callback)
                callback(true, "No changes");
            return;
        }

        const fullCommand = "{ " + commands.join(" && ") + "; } 2>&1";
        Proc.runCommand("niri-output-config-" + outputName, ["sh", "-c", fullCommand], (output, exitCode) => {
            if (exitCode !== 0) {
                log.warn("Failed to apply output config:", outputName, "exit:", exitCode, output);
                if (callback)
                    callback(false, output);
                return;
            }
            log.info("Applied output config for", outputName);
            fetchOutputs();
            if (callback)
                callback(true, "Success");
        });
    }

    function getOutputIdentifier(output, outputName) {
        if (output.explicitIdentifier)
            return outputName;
        return OutputModel.niriIdentifier(output, outputName, SettingsData.displayNameMode);
    }

    function outputSettingsFor(output, outputName, niriSettings) {
        const identifier = getOutputIdentifier(output, outputName);
        if (niriSettings)
            return niriSettings[identifier] || niriSettings[outputName] || {};
        return SessionData.getNiriOutputSettings(identifier);
    }

    // niri 26.04 rejects max-bpc in config; newer builds report the max_bpc key in IPC outputs
    function maxBpcSupported() {
        return Object.values(outputs).some(o => o && "max_bpc" in o);
    }

    function buildOutputsConfig(outputsData, niriSettings) {
        const data = outputsData || outputs;
        if (!data || Object.keys(data).length === 0)
            return "";

        let kdlContent = `// Auto-generated by DMS - do not edit manually\n\n`;

        const sortedNames = Object.keys(data).sort((a, b) => {
            const la = data[a].logical || {};
            const lb = data[b].logical || {};
            return (la.x ?? 0) - (lb.x ?? 0) || (la.y ?? 0) - (lb.y ?? 0);
        });
        for (const outputName of sortedNames) {
            const output = data[outputName];
            const identifier = getOutputIdentifier(output, outputName);
            const outputSettings = outputSettingsFor(output, outputName, niriSettings);

            kdlContent += `output ${kdlString(identifier)} {\n`;

            if (outputSettings.disabled) {
                kdlContent += `    off\n`;
            }

            if (output.configured_mode) {
                kdlContent += `    mode ${kdlString(output.configured_mode)}\n`;
            } else if (output.current_mode !== undefined && output.modes && output.modes[output.current_mode]) {
                const mode = output.modes[output.current_mode];
                kdlContent += `    mode "${mode.width}x${mode.height}@${(mode.refresh_rate / 1000).toFixed(3)}"\n`;
            }

            if (output.logical) {
                kdlContent += `    scale ${Number(output.logical.scale || 1.0)}\n`;

                if (output.logical.transform && output.logical.transform !== "Normal") {
                    kdlContent += `    transform "${OutputModel.niriTransform(output.logical.transform)}"\n`;
                }

                if (output.logical.x !== undefined && output.logical.y !== undefined) {
                    kdlContent += `    position x=${Number(output.logical.x)} y=${Number(output.logical.y)}\n`;
                }
            }

            if (output.vrr_enabled || outputSettings.vrrOnDemand) {
                const vrrOnDemand = outputSettings.vrrOnDemand ?? false;
                kdlContent += vrrOnDemand ? `    variable-refresh-rate on-demand=true\n` : `    variable-refresh-rate\n`;
            }

            const maxBpc = OutputModel.niriMaxBpc(outputSettings.maxBpc);
            if (maxBpc && maxBpcSupported()) {
                kdlContent += `    max-bpc ${maxBpc}\n`;
            }

            if (outputSettings.focusAtStartup) {
                kdlContent += `    focus-at-startup\n`;
            }

            if (outputSettings.drmLease && !outputSettings.disabled && supports("output-drm-lease")) {
                kdlContent += `    drm-lease\n`;
            }

            if (outputSettings.backdropColor) {
                kdlContent += `    backdrop-color ${kdlString(outputSettings.backdropColor)}\n`;
            }

            kdlContent += generateHotCornersBlock(outputSettings);
            kdlContent += generateLayoutBlock(outputSettings);

            kdlContent += `}\n\n`;
        }

        return kdlContent;
    }

    function generateOutputsConfig(outputsData, settingsOrCallback, maybeCallback) {
        const niriSettings = typeof settingsOrCallback === "function" ? null : settingsOrCallback;
        const callback = typeof settingsOrCallback === "function" ? settingsOrCallback : maybeCallback;
        const kdlContent = buildOutputsConfig(outputsData, niriSettings);
        if (!kdlContent) {
            if (callback)
                callback(false);
            return;
        }

        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        const niriDmsDir = configDir + "/niri/dms";
        const outputsPath = niriDmsDir + "/outputs.kdl";

        Proc.runCommand("niri-write-outputs", replaceFileCommand(outputsPath, kdlContent), (output, exitCode) => {
            if (exitCode !== 0) {
                log.warn("Failed to write outputs config:", output);
                if (callback)
                    callback(false, output);
                return;
            }
            log.info("Generated outputs config at", outputsPath);
            if (callback)
                callback(true, "");
        });
    }

    function generateHotCornersBlock(niriSettings) {
        if (!niriSettings.hotCorners)
            return "";
        const hc = niriSettings.hotCorners;
        if (hc.off)
            return `    hot-corners {\n        off\n    }\n`;
        const corners = (hc.corners || []).filter(corner => /^[a-z-]+$/.test(corner));
        if (corners.length === 0)
            return "";
        let block = `    hot-corners {\n`;
        for (const corner of corners) {
            block += `        ${corner}\n`;
        }
        block += `    }\n`;
        return block;
    }

    function generateLayoutBlock(niriSettings) {
        if (!niriSettings.layout)
            return "";
        const layout = niriSettings.layout;
        const hasSettings = layout.gaps !== undefined || layout.defaultColumnWidth || layout.presetColumnWidths || layout.alwaysCenterSingleColumn !== undefined;
        if (!hasSettings)
            return "";
        let block = `    layout {\n`;
        if (layout.gaps !== undefined)
            block += `        gaps ${Number(layout.gaps)}\n`;
        if (layout.defaultColumnWidth?.type === "proportion") {
            const val = Number(layout.defaultColumnWidth.value);
            const formatted = Number.isInteger(val) ? val.toFixed(1) : val.toString();
            block += `        default-column-width { proportion ${formatted}; }\n`;
        }
        if (layout.presetColumnWidths && layout.presetColumnWidths.length > 0) {
            block += `        preset-column-widths {\n`;
            for (const preset of layout.presetColumnWidths) {
                if (preset.type === "proportion") {
                    const val = Number(preset.value);
                    const formatted = Number.isInteger(val) ? val.toFixed(1) : val.toString();
                    block += `            proportion ${formatted}\n`;
                }
            }
            block += `        }\n`;
        }
        if (layout.alwaysCenterSingleColumn !== undefined)
            block += layout.alwaysCenterSingleColumn ? `        always-center-single-column\n` : `        always-center-single-column false\n`;
        block += `    }\n`;
        return block;
    }

    function renameWorkspace(name) {
        if (!name || name.trim() === "") {
            return send({
                "Action": {
                    "UnsetWorkspaceName": {
                        "reference": null
                    }
                }
            });
        }
        return send({
            "Action": {
                "SetWorkspaceName": {
                    "name": name,
                    "workspace": null
                }
            }
        });
    }

    function moveWorkspaceToIndex(workspaceId, targetIndex) {
        return send({
            "Action": {
                "MoveWorkspaceToIndex": {
                    "index": targetIndex,
                    "reference": {
                        "Id": workspaceId
                    }
                }
            }
        });
    }

    function generateNiriInputConfig() {
        if (!CompositorService.isNiri)
            return;

        const defaultMouseLeftHanded = false;
        const defaultMouseMiddleEmulation = false;
        const defaultMouseNaturalScroll = false;
        const defaultMouseProfile = "default";
        const defaultMouseScrollFactor = 1.0;
        const defaultMouseScrollMethod = "default";
        const defaultMouseSpeed = 0.0;

        const defaultTouchpadClickMethod = "default";
        const defaultTouchpadDisableOnExternalMouse = false;
        const defaultTouchpadDisableWhileTyping = true;
        const defaultTouchpadDragLock = false;
        const defaultTouchpadMiddleEmulation = false;
        const defaultTouchpadNaturalScroll = true;
        const defaultTouchpadProfile = "default";
        const defaultTouchpadScrollFactor = 1.0;
        const defaultTouchpadScrollMethod = "default";
        const defaultTouchpadSpeed = 0.0;
        const defaultTouchpadTap = true;
        const defaultTouchpadTapAndDrag = true;

        const mouseLeftHanded = typeof SettingsData !== "undefined" ? SettingsData.mouseLeftHanded : defaultMouseLeftHanded;
        const mouseMiddleEmulation = typeof SettingsData !== "undefined" ? SettingsData.mouseMiddleEmulation : defaultMouseMiddleEmulation;
        const mouseNaturalScroll = typeof SettingsData !== "undefined" ? SettingsData.mouseNaturalScroll : defaultMouseNaturalScroll;
        const mouseProfile = typeof SettingsData !== "undefined" ? SettingsData.mouseAccelProfile : defaultMouseProfile;
        const mouseScrollFactor = typeof SettingsData !== "undefined" ? SettingsData.mouseScrollFactor : defaultMouseScrollFactor;
        const mouseScrollMethod = typeof SettingsData !== "undefined" ? SettingsData.mouseScrollMethod : defaultMouseScrollMethod;
        const mouseSpeed = typeof SettingsData !== "undefined" ? SettingsData.mouseAccelSpeed : defaultMouseSpeed;

        const touchpadClickMethod = typeof SettingsData !== "undefined" ? SettingsData.touchpadClickMethod : defaultTouchpadClickMethod;
        const touchpadDisableOnExternalMouse = typeof SettingsData !== "undefined" ? SettingsData.touchpadDisableOnExternalMouse : defaultTouchpadDisableOnExternalMouse;
        const touchpadDisableWhileTyping = typeof SettingsData !== "undefined" ? SettingsData.touchpadDisableWhileTyping : defaultTouchpadDisableWhileTyping;
        const touchpadDragLock = typeof SettingsData !== "undefined" ? SettingsData.touchpadDragLock : defaultTouchpadDragLock;
        const touchpadMiddleEmulation = typeof SettingsData !== "undefined" ? SettingsData.touchpadMiddleEmulation : defaultTouchpadMiddleEmulation;
        const touchpadNaturalScroll = typeof SettingsData !== "undefined" ? SettingsData.touchpadNaturalScroll : defaultTouchpadNaturalScroll;
        const touchpadProfile = typeof SettingsData !== "undefined" ? SettingsData.touchpadAccelProfile : defaultTouchpadProfile;
        const touchpadScrollFactor = typeof SettingsData !== "undefined" ? SettingsData.touchpadScrollFactor : defaultTouchpadScrollFactor;
        const touchpadPinchSensitivity = typeof SettingsData !== "undefined" ? SettingsData.touchpadPinchSensitivity : 1.0;
        const touchpadScrollMethod = typeof SettingsData !== "undefined" ? SettingsData.touchpadScrollMethod : defaultTouchpadScrollMethod;
        const touchpadSpeed = typeof SettingsData !== "undefined" ? SettingsData.touchpadAccelSpeed : defaultTouchpadSpeed;
        const touchpadTap = typeof SettingsData !== "undefined" ? SettingsData.touchpadTapToClick : defaultTouchpadTap;
        const touchpadTapAndDrag = typeof SettingsData !== "undefined" ? SettingsData.touchpadTapAndDrag : defaultTouchpadTapAndDrag;

        const keyboardLayouts = typeof SettingsData !== "undefined" ? SettingsData.keyboardLayouts : "";
        const keyboardVariants = typeof SettingsData !== "undefined" ? SettingsData.keyboardVariants : "";
        const keyboardModel = typeof SettingsData !== "undefined" ? SettingsData.keyboardModel : "";
        const keyboardOptions = typeof SettingsData !== "undefined" ? SettingsData.keyboardOptions : "";
        const keyboardKeymapFile = typeof SettingsData !== "undefined" ? SettingsData.keyboardKeymapFile : "";
        const keyboardTrackLayout = typeof SettingsData !== "undefined" ? SettingsData.keyboardTrackLayout : "";
        const keyboardRepeatDelay = typeof SettingsData !== "undefined" ? SettingsData.keyboardRepeatDelay : 0;
        const keyboardRepeatRate = typeof SettingsData !== "undefined" ? SettingsData.keyboardRepeatRate : 0;
        const keyboardNumlock = typeof SettingsData !== "undefined" ? SettingsData.keyboardNumlock : false;

        const dmsWarning = `// ! DO NOT EDIT !
// ! AUTO-GENERATED BY DMS !
// ! CHANGES WILL BE OVERWRITTEN !
// ! PLACE YOUR CUSTOM CONFIGURATION ELSEWHERE !

`;

        let inputContent = dmsWarning + "input {\n";
        // Niri flags take no false, so off can only leave it out
        if (typeof SettingsData !== "undefined" && SettingsData.focusFollowsMouse === 1) {
            const outputsOnly = SettingsData.niriFocusFollowsMouseOutputsOnly && supports("focus-follows-mouse-outputs-only") ? " outputs-only=true" : "";
            inputContent += `    focus-follows-mouse max-scroll-amount="0%"${outputsOnly}\n`;
        }

        // Mouse block
        inputContent += "    mouse {\n";
        inputContent += `        accel-speed ${mouseSpeed.toFixed(1)}\n`;
        if (mouseProfile !== "default") {
            inputContent += `        accel-profile ${kdlString(mouseProfile)}\n`;
        }
        if (mouseNaturalScroll) {
            inputContent += "        natural-scroll\n";
        }
        if (mouseLeftHanded) {
            inputContent += "        left-handed\n";
        }
        if (mouseMiddleEmulation) {
            inputContent += "        middle-emulation\n";
        }
        if (mouseScrollFactor !== 1.0) {
            inputContent += `        scroll-factor ${mouseScrollFactor.toFixed(1)}\n`;
        }
        if (mouseScrollMethod !== "default") {
            inputContent += `        scroll-method ${kdlString(mouseScrollMethod)}\n`;
        }
        inputContent += "    }\n";

        // Touchpad block
        inputContent += "    touchpad {\n";
        if (touchpadTap) {
            inputContent += "        tap\n";
        }
        inputContent += `        accel-speed ${touchpadSpeed.toFixed(1)}\n`;
        if (touchpadProfile !== "default") {
            inputContent += `        accel-profile ${kdlString(touchpadProfile)}\n`;
        }
        if (touchpadClickMethod !== "default") {
            inputContent += `        click-method ${kdlString(touchpadClickMethod)}\n`;
        }
        if (touchpadNaturalScroll) {
            inputContent += "        natural-scroll\n";
        }
        if (touchpadDisableOnExternalMouse) {
            inputContent += "        disabled-on-external-mouse\n";
        }
        if (touchpadDisableWhileTyping) {
            inputContent += "        dwt\n";
        }
        if (touchpadMiddleEmulation) {
            inputContent += "        middle-emulation\n";
        }
        if (touchpadScrollFactor !== 1.0) {
            inputContent += `        scroll-factor ${touchpadScrollFactor.toFixed(1)}\n`;
        }
        if (touchpadPinchSensitivity !== 1.0 && supports("touchpad-pinch-sensitivity")) {
            inputContent += `        pinch-sensitivity ${touchpadPinchSensitivity.toFixed(1)}\n`;
        }
        if (touchpadScrollMethod !== "default") {
            inputContent += `        scroll-method ${kdlString(touchpadScrollMethod)}\n`;
        }
        if (!touchpadTapAndDrag) {
            inputContent += "        drag false\n";
        }
        if (touchpadDragLock) {
            inputContent += "        drag-lock\n";
        }
        inputContent += "    }\n";

        // niri replaces the whole tablet section across includes, so only write it when needed
        const tabletOutput = typeof SettingsData !== "undefined" ? SettingsData.niriTabletMapToOutput : "";
        const tabletFocusedWindow = typeof SettingsData !== "undefined" && SettingsData.niriTabletMapToFocusedWindow && supports("tablet-map-to-focused-window");
        const tabletLeftHanded = typeof SettingsData !== "undefined" && SettingsData.niriTabletLeftHanded;
        if (tabletOutput || tabletFocusedWindow || tabletLeftHanded) {
            inputContent += "    tablet {\n";
            if (tabletOutput)
                inputContent += `        map-to-output ${kdlString(tabletOutput)}\n`;
            if (tabletFocusedWindow)
                inputContent += "        map-to-focused-window\n";
            if (tabletLeftHanded)
                inputContent += "        left-handed\n";
            inputContent += "    }\n";
        }

        // Same whole-section replacement as tablet
        const touchOutput = typeof SettingsData !== "undefined" ? SettingsData.touchscreenMapToOutput : "";
        if (touchOutput)
            inputContent += `    touch {\n        map-to-output ${kdlString(touchOutput)}\n    }\n`;

        // Keyboard block — emitted only when configured so untouched settings keep
        // niri's locale1 fallback and any keyboard block in the user's own config.
        const keyboardConfigured = keyboardKeymapFile || keyboardLayouts || keyboardVariants || keyboardModel || keyboardOptions || keyboardTrackLayout || keyboardRepeatDelay > 0 || keyboardRepeatRate > 0 || keyboardNumlock;
        if (keyboardConfigured) {
            inputContent += "    keyboard {\n";
            if (keyboardKeymapFile) {
                inputContent += "        xkb {\n";
                inputContent += `            file ${kdlString(keyboardKeymapFile)}\n`;
                inputContent += "        }\n";
            } else if (keyboardLayouts || keyboardVariants || keyboardModel || keyboardOptions) {
                inputContent += "        xkb {\n";
                if (keyboardLayouts) {
                    inputContent += `            layout ${kdlString(keyboardLayouts)}\n`;
                }
                if (keyboardVariants) {
                    inputContent += `            variant ${kdlString(keyboardVariants)}\n`;
                }
                if (keyboardModel) {
                    inputContent += `            model ${kdlString(keyboardModel)}\n`;
                }
                if (keyboardOptions) {
                    inputContent += `            options ${kdlString(keyboardOptions)}\n`;
                }
                inputContent += "        }\n";
            }
            if (keyboardTrackLayout) {
                inputContent += `        track-layout ${kdlString(keyboardTrackLayout)}\n`;
            }
            if (keyboardRepeatDelay > 0) {
                inputContent += `        repeat-delay ${keyboardRepeatDelay}\n`;
            }
            if (keyboardRepeatRate > 0) {
                inputContent += `        repeat-rate ${keyboardRepeatRate}\n`;
            }
            if (keyboardNumlock) {
                inputContent += "        numlock\n";
            }
            inputContent += "    }\n";
        }

        inputContent += "}\n";

        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        const niriDmsDir = configDir + "/niri/dms";
        const inputPath = niriDmsDir + "/input.kdl";

        writeInputProcess.inputContent = inputContent;
        writeInputProcess.inputPath = inputPath;
        writeInputProcess.command = replaceFileCommand(inputPath, inputContent);
        writeInputProcess.running = true;
    }

    function hasNamedWorkspaces() {
        if (!CompositorService.isNiri)
            return false;

        for (var i = 0; i < allWorkspaces.length; i++) {
            var ws = allWorkspaces[i];
            if (ws.name && ws.name.trim() !== "")
                return true;
        }
        return false;
    }

    function getNamedWorkspaces() {
        var namedWorkspaces = [];
        if (!CompositorService.isNiri)
            return namedWorkspaces;

        for (const ws of allWorkspaces) {
            if (ws.name && ws.name.trim() !== "") {
                namedWorkspaces.push(ws.name);
            }
        }
        return namedWorkspaces;
    }

    IpcHandler {
        function showTouchpadOsd(enabled: bool): string {
            if (!CompositorService.isNiri)
                return "NIRI_NOT_AVAILABLE";

            root.updateTouchpadState(enabled, true);
            return "TOUCHPAD_OSD_SHOWN";
        }

        function screenshot(): string {
            if (!CompositorService.isNiri) {
                return "NIRI_NOT_AVAILABLE";
            }
            if (NiriService.screenshot()) {
                return "SCREENSHOT_SUCCESS";
            }
            return "SCREENSHOT_FAILED";
        }

        function screenshotScreen(): string {
            if (!CompositorService.isNiri) {
                return "NIRI_NOT_AVAILABLE";
            }
            if (NiriService.screenshotScreen()) {
                return "SCREENSHOT_SCREEN_SUCCESS";
            }
            return "SCREENSHOT_SCREEN_FAILED";
        }

        function screenshotWindow(): string {
            if (!CompositorService.isNiri) {
                return "NIRI_NOT_AVAILABLE";
            }
            if (NiriService.screenshotWindow()) {
                return "SCREENSHOT_WINDOW_SUCCESS";
            }
            return "SCREENSHOT_WINDOW_FAILED";
        }

        target: "niri"
    }
}
