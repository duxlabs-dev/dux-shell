pragma Singleton
pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import "../Common/CompositorAnimations.js" as CompositorAnimations
import "../Common/UmbrielConfig.js" as UmbrielConfig
import "../Common/WindowModel.js" as WindowModel
import "../Common/WorkspaceModel.js" as WorkspaceModel

Singleton {
    id: root
    readonly property var log: Log.scoped("UmbrielService")

    readonly property string socketPath: Quickshell.env("UMBRIEL_SOCKET")

    readonly property string configDir: Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation)) + "/umbriel"
    readonly property string configPath: configDir + "/config.toml"
    readonly property string dmsDir: configDir + "/dms"
    readonly property string layoutPath: dmsDir + "/layout.toml"
    readonly property string cursorPath: dmsDir + "/cursor.toml"
    readonly property string animationsPath: dmsDir + "/animations.toml"
    readonly property string writeFragmentScript: [
        "dir=$1",
        "path=$2",
        "content=$3",
        "mkdir -p -- \"$dir\" || exit 1",
        "target=$path",
        "if [ -L \"$path\" ]; then",
        "  resolved=$(readlink -f -- \"$path\" 2>/dev/null || true)",
        "  if [ -z \"$resolved\" ]; then",
        "    link=$(readlink -- \"$path\" 2>/dev/null || true)",
        "    case \"$link\" in",
        "      /*) resolved=$link ;;",
        "      \"\") resolved=\"\" ;;",
        "      *) resolved=$(dirname -- \"$path\")/$link ;;",
        "    esac",
        "  fi",
        "  if [ -n \"$resolved\" ]; then target=$resolved; fi",
        "fi",
        "target_dir=$(dirname -- \"$target\")",
        "mkdir -p -- \"$target_dir\" || exit 1",
        "tmp=$(mktemp \"$target_dir/.dms-fragment.XXXXXX\") || exit 1",
        "if ! printf \"%s\" \"$content\" > \"$tmp\"; then rm -f -- \"$tmp\"; exit 1; fi",
        "if [ -f \"$target\" ] && cmp -s -- \"$tmp\" \"$target\"; then rm -f -- \"$tmp\"; exit 3; fi",
        "if command -v umbriel >/dev/null 2>&1; then",
        "  if ! validate_out=$(umbriel config validate -c \"$tmp\" 2>&1); then",
        "    printf \"%s\\n\" \"$validate_out\"",
        "    rm -f -- \"$tmp\"",
        "    exit 4",
        "  fi",
        "fi",
        "chmod 0644 -- \"$tmp\" || { rm -f -- \"$tmp\"; exit 1; }",
        "mv -f -- \"$tmp\" \"$target\" || { rm -f -- \"$tmp\"; exit 1; }"
    ].join("\n")

    property bool active: false
    property var layoutShadowed: []
    property var cursorShadowed: []
    property var animationsShadowed: []
    property bool layoutWriteFailed: false
    property bool cursorWriteFailed: false
    property bool animationsWriteFailed: false
    property bool layoutIncluded: true
    property bool optionsWanted: false
    property bool animationsWanted: false
    property var optionSchema: null
    property var _optionSchemaWaiters: []
    property var activeOptions: ({})
    property var lockedOptions: []
    property int _shadowRevision: 0
    property int _lastGapValue: -1
    property var _fragmentWriting: ({})
    property var _fragmentPending: ({})
    property var _fragmentLastContent: ({})
    property bool overviewOpen: false
    property bool overviewSpread: false
    property var workspaces: []
    property var windows: []
    property var outputs: []
    property var scratchpads: []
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

    onActiveChanged: {
        if (active) {
            shadowRefreshTimer.restart();
            return;
        }
        shadowRefreshTimer.stop();
        shadowConfirmTimer.stop();
        _shadowRevision++;
        layoutWriteFailed = false;
        cursorWriteFailed = false;
        animationsWriteFailed = false;
        layoutShadowed = [];
        cursorShadowed = [];
        animationsShadowed = [];
        _fragmentLastContent = ({});
    }

    Timer {
        id: shadowRefreshTimer
        interval: 250
        repeat: false
        running: false
        onTriggered: {
            root.refreshShadowState();
            root.refreshScratchpads();
        }
    }

    onOptionsWantedChanged: {
        if (optionsWanted)
            _withOptionSchema(() => refreshActiveOptions(true));
        else
            optionsConfirmTimer.stop();
    }

    onAnimationsWantedChanged: {
        if (animationsWanted)
            _checkAnimationsShadow(_shadowRevision, true);
    }

    // Reset store for the option rows; keys are Umbriel config paths.
    readonly property QtObject options: QtObject {
        function defaultFor(path) {
            return root.optionSchema?.[path]?.def ?? null;
        }

        function supports(path) {
            return root.activeOptions[path] !== undefined;
        }

        function isLocked(path) {
            return root.lockedOptions.includes(path);
        }

        function setting(path) {
            const active = root.activeOptions[path] ?? defaultFor(path);
            return isLocked(path) ? active : (SettingsData.umbrielOptions?.[path] ?? active);
        }

        function apply(path, value) {
            applyAll({
                [path]: value
            });
        }

        function applyAll(values) {
            const next = Object.assign({}, SettingsData.umbrielOptions);
            const active = Object.assign({}, root.activeOptions);
            for (const path in values) {
                if (values[path] !== defaultFor(path)) {
                    next[path] = values[path];
                    continue;
                }
                delete next[path];
                // Show the default now; the check after the write corrects it if config.toml sets something else.
                if (!isLocked(path))
                    active[path] = defaultFor(path);
            }
            root.activeOptions = active;
            SettingsData.set("umbrielOptions", next);
        }

        function isDefault(paths) {
            return paths.every(path => (SettingsData.umbrielOptions?.[path] ?? defaultFor(path)) === defaultFor(path));
        }

        function resetToDefault(paths) {
            const values = {};
            for (const path of paths)
                values[path] = defaultFor(path);
            applyAll(values);
        }
    }

    Timer {
        id: optionsConfirmTimer
        interval: 400
        onTriggered: root.refreshActiveOptions(true)
    }

    // Umbriel reloads watched fragments asynchronously, so a mismatch is confirmed before warning.
    Timer {
        id: shadowConfirmTimer
        interval: 400
        repeat: false
        running: false
        onTriggered: root.refreshShadowState(true)
    }

    FileView {
        id: configWatcher
        path: CompositorService.isUmbriel ? root.configPath : ""
        watchChanges: CompositorService.isUmbriel
        printErrors: false
        onFileChanged: {
            configWatcher.reload();
            shadowRefreshTimer.restart();
        }
    }

    Connections {
        target: CompositorService
        function onIsUmbrielChanged() {
            if (!CompositorService.isUmbriel)
                return;
            root.generateLayoutConfig();
            root.generateCursorConfig();
            root.refreshShadowState();
        }
    }

    Connections {
        target: typeof SettingsData !== "undefined" ? SettingsData : null
        enabled: CompositorService.isUmbriel
        function onBarConfigsChanged() {
            const newGaps = Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4));
            if (newGaps === root._lastGapValue)
                return;
            root._lastGapValue = newGaps;
            root.generateLayoutConfig();
        }
        function onBlurEnabledChanged() {
            root.generateLayoutConfig();
        }
        function onNotificationHideFromScreenShareChanged() {
            root.generateLayoutConfig();
        }
        function on_HasLoadedChanged() {
            if (!SettingsData._hasLoaded)
                return;
            root.generateLayoutConfig();
            root.generateCursorConfig();
            root.refreshShadowState();
        }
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
        sendAction("keyboard-layout-next");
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

    // Umbriel does not announce config reloads, so callers also refresh when they need the names.
    function refreshScratchpads() {
        Proc.runCommand("umbriel-scratchpads", ["umbriel", "config", "get", "scratchpad"], (output, exitCode) => {
            // The key does not exist until a scratchpad is declared.
            let names = [];
            try {
                if (exitCode === 0)
                    names = JSON.parse(output).map(pad => pad.name);
            } catch (e) {
                log.warn("Could not read the Umbriel scratchpads:", e);
            }
            if (JSON.stringify(names) !== JSON.stringify(scratchpads))
                scratchpads = names;
        }, 0);
    }

    function activeWindow() {
        const focusedId = workspaces.find(ws => ws.focused)?.focused_window;
        return windows.find(win => win.active) ?? windows.find(win => win.id === focusedId) ?? null;
    }

    function toggleScratchpad(name) {
        return _sendScratchpadAction("scratchpad-toggle", _scratchpadTarget(name), "", "");
    }

    function moveToScratchpad(windowId, name) {
        const workspace = workspaces.find(ws => ws.focused);
        const focusedId = activeWindow()?.id ?? "";
        if (!_sendScratchpadAction("window-move-to-scratchpad", _scratchpadTarget(name), windowId, focusedId))
            return false;
        if (windowId === focusedId)
            return true;
        if (focusedId) {
            socket.send({
                "cmd": "action",
                "action": "window-focus",
                "window": focusedId
            });
            return true;
        }
        // Switching to the workspace already shown would trigger back_and_forth.
        const win = windows.find(w => w.id === windowId);
        if (workspace && win?.output === workspace.output && win.workspace !== workspace.id)
            switchWorkspace(workspace.index, workspace.output);
        return true;
    }

    function restoreFromScratchpad(win) {
        _sendScratchpadAction("window-restore-from-scratchpad", win.scratchpad, win.id, activeWindow()?.id ?? "");
    }

    function _scratchpadTarget(name) {
        const target = WindowModel.umbrielScratchpadTarget(scratchpads, name);
        if (target === null)
            refreshScratchpads();
        return target;
    }

    function _sendScratchpadAction(action, target, windowId, focusedId) {
        if (!socket.linkUp || target === null)
            return false;
        for (const message of WindowModel.umbrielScratchpadActions(action, target, windowId, focusedId))
            socket.send(Object.assign({
                "cmd": "action"
            }, message));
        return true;
    }

    function reorderWorkspace(source, target) {
        const plan = WorkspaceModel.umbrielWorkspaceReorder(workspaces, source, target);
        for (const step of plan.actions) {
            if (step.action === "workspace-switch")
                switchWorkspace(step.workspace, step.output);
            else
                sendAction(step.action);
        }
        return plan.destination;
    }

    function focusWindow(windowId) {
        const id = String(windowId ?? "");
        if (!id)
            return;
        if (!socket.linkUp) {
            action("window-focus", id);
            return;
        }
        socket.send({
            "cmd": "action",
            "action": "window-focus",
            "window": id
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

    function generateLayoutConfig() {
        if (!CompositorService.isUmbriel || !SettingsData._hasLoaded)
            return;
        if (!optionSchema && Object.keys(SettingsData.umbrielOptions ?? {}).length > 0) {
            _withOptionSchema(generateLayoutConfig);
            return;
        }
        const spacing = Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4));
        const config = UmbrielConfig.layoutConfig(SettingsData, Theme.windowRadius, spacing, optionSchema);
        writeFragment("layout", layoutPath, config.content);
    }

    function generateCursorConfig() {
        if (!CompositorService.isUmbriel || !SettingsData._hasLoaded)
            return;
        const config = UmbrielConfig.cursorConfig(SettingsData);
        writeFragment("cursor", cursorPath, config.content);
    }

    function generateAnimationsConfig() {
        if (!CompositorService.isUmbriel || !SettingsData._hasLoaded)
            return;
        delete _fragmentLastContent.animations;
        writeFragment("animations", animationsPath, CompositorAnimations.generate("umbriel", SettingsData));
    }

    function writeFragment(kind, path, content) {
        if (_fragmentLastContent[kind] === content)
            return;
        // A check still in flight would compare the new settings with values Umbriel loaded before this write.
        _shadowRevision++;
        shadowRefreshTimer.stop();
        shadowConfirmTimer.stop();
        optionsConfirmTimer.stop();
        _fragmentLastContent[kind] = content;
        if (_fragmentWriting[kind]) {
            _fragmentPending[kind] = {
                "path": path,
                "content": content
            };
            return;
        }
        _fragmentWriting[kind] = true;
        runFragmentWrite(kind, path, content);
    }

    function runFragmentWrite(kind, path, content) {
        Proc.runCommand("umbriel-write-" + kind, ["sh", "-c", writeFragmentScript, "sh", dmsDir, path, content], (output, exitCode) => {
            if (exitCode === 4) {
                log.warn("Umbriel rejected generated", kind, "config:", output);
                fragmentWriteFinished(kind, true, output);
                return;
            }
            if (exitCode !== 0 && exitCode !== 3) {
                log.warn("Failed to write", kind, "config:", output);
                fragmentWriteFinished(kind, true, output);
                return;
            }
            fragmentWriteFinished(kind, false, "");
        }, 100);
    }

    function fragmentWriteFinished(kind, failed, output) {
        if (failed) {
            delete _fragmentLastContent[kind];
            const detail = String(output || "").trim() || I18n.tr("Check that Umbriel accepts the generated config", "warning toast when a generated Umbriel config could not be written");
            ToastService.showWarning(I18n.tr("Could not update the generated %1 config", "warning toast when a generated Umbriel config could not be written, %1 is layout or cursor").arg(kind === "layout" ? I18n.tr("Layout") : kind === "cursor" ? I18n.tr("Cursor") : I18n.tr("Animations")), detail, "", "umbriel-config");
            root[kind + "WriteFailed"] = true;
            root[kind + "Shadowed"] = [];
            _shadowRevision++;
            shadowConfirmTimer.stop();
        } else {
            root[kind + "WriteFailed"] = false;
        }
        const pending = _fragmentPending[kind];
        if (pending) {
            delete _fragmentPending[kind];
            _fragmentLastContent[kind] = pending.content;
            runFragmentWrite(kind, pending.path, pending.content);
            return;
        }
        delete _fragmentWriting[kind];
        if (Object.keys(_fragmentWriting).length === 0)
            shadowRefreshTimer.restart();
    }

    function refreshShadowState(confirmed) {
        if (!CompositorService.isUmbriel || !active || !SettingsData._hasLoaded) {
            shadowConfirmTimer.stop();
            _shadowRevision++;
            layoutShadowed = [];
            cursorShadowed = [];
            return;
        }
        if (confirmed !== true)
            shadowConfirmTimer.stop();
        const revision = ++_shadowRevision;
        const spacing = Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4));
        const layout = UmbrielConfig.layoutConfig(SettingsData, Theme.windowRadius, spacing, optionSchema);
        if (!layoutWriteFailed)
            _checkShadowGroup("layout", "layout.toml", layout.expected, revision, confirmed === true);
        const cursor = UmbrielConfig.cursorConfig(SettingsData);
        if (!cursorWriteFailed)
            _checkShadowGroup("cursor", "cursor.toml", cursor.expected, revision, confirmed === true);
        _checkAnimationsShadow(revision, confirmed === true);
    }

    function _withOptionSchema(callback) {
        if (optionSchema) {
            callback();
            return;
        }
        if (!_optionSchemaWaiters.includes(callback))
            _optionSchemaWaiters.push(callback);
        Proc.runCommand("umbriel-option-schema", ["umbriel", "config", "schema", "--json"], (output, exitCode) => {
            const waiters = _optionSchemaWaiters;
            _optionSchemaWaiters = [];
            // Left null on failure: the next caller retries, and layout.toml keeps the saved options until then.
            try {
                if (exitCode !== 0)
                    throw new Error("exit code " + exitCode);
                optionSchema = UmbrielConfig.parseOptionSchema(output);
            } catch (e) {
                log.warn("Could not read the Umbriel config schema:", e);
                return;
            }
            waiters.forEach(waiter => waiter());
        }, 0);
    }

    function refreshActiveOptions(confirmed) {
        if (!optionsWanted || !optionSchema || !CompositorService.isUmbriel)
            return;
        const revision = _shadowRevision;
        Proc.runCommand("umbriel-active-options", ["sh", "-c", "for table; do umbriel config get \"$table\" || echo null; done", "sh", ...UmbrielConfig.OPTION_TABLES], (output, exitCode) => {
            if (exitCode !== 0 || revision !== _shadowRevision)
                return;
            try {
                activeOptions = UmbrielConfig.parseActiveOptions(output, optionSchema);
            } catch (e) {
                log.warn("Could not read the active Umbriel options:", e);
                return;
            }
            const locked = UmbrielConfig.lockedOptions(activeOptions, SettingsData.umbrielOptions, layoutIncluded, optionSchema);
            if (locked.length > 0 && !confirmed) {
                optionsConfirmTimer.restart();
                return;
            }
            lockedOptions = locked;
        }, 0);
    }

    function _checkAnimationsShadow(revision, confirmed) {
        if (!animationsWanted || animationsWriteFailed || !CompositorService.isUmbriel)
            return;
        Proc.runCommand("umbriel-active-animations", ["umbriel", "config", "get", "animation"], (output, exitCode) => {
            if (exitCode !== 0 || revision !== _shadowRevision)
                return;
            let entries = [];
            try {
                entries = CompositorAnimations.umbrielShadowed(JSON.parse(output), SettingsData);
            } catch (e) {
                log.warn("Could not read the active Umbriel animations:", e);
                return;
            }
            if (entries.length > 0 && !confirmed) {
                shadowConfirmTimer.restart();
                return;
            }
            animationsShadowed = entries;
        }, 0);
    }

    function _checkShadowGroup(group, fragment, expected, revision, confirmed) {
        const apply = entries => {
            if (revision !== _shadowRevision)
                return;
            if (entries.length > 0 && !confirmed) {
                shadowConfirmTimer.restart();
                return;
            }
            if (group === "layout") {
                layoutShadowed = entries;
                refreshActiveOptions(confirmed);
            } else {
                cursorShadowed = entries;
            }
        };
        Proc.runCommand(null, [Proc.dmsBin, "config", "resolve-include", "umbriel", fragment], (output, exitCode) => {
            if (revision !== _shadowRevision)
                return;
            let included = false;
            if (exitCode === 0) {
                try {
                    included = JSON.parse(String(output).trim()).included === true;
                } catch (e) {}
            }
            if (group === "layout")
                layoutIncluded = included;
            if (!included) {
                apply([]);
                return;
            }
            const keys = Object.keys(expected);
            if (keys.length === 0) {
                apply([]);
                return;
            }
            const shadowed = [];
            let index = 0;
            const next = () => {
                if (revision !== _shadowRevision)
                    return;
                if (index >= keys.length) {
                    apply(shadowed);
                    return;
                }
                const key = keys[index++];
                Proc.runCommand(null, ["umbriel", "config", "get", key], (text, code) => {
                    if (revision !== _shadowRevision)
                        return;
                    if (code === 0) {
                        const effective = String(text).trim();
                        if (!UmbrielConfig.matchesExpected(effective, expected[key]))
                            shadowed.push(key + " = " + effective);
                    }
                    next();
                }, 0);
            };
            next();
        }, 0);
    }
}
