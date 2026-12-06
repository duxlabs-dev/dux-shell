pragma Singleton
pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/OutputModel.js" as OutputModel

Singleton {
    id: root
    readonly property var log: Log.scoped("RefreshRateService")

    readonly property int refreshRateTolerance: 1000

    property int _resumeRecoveryAttempt: 0
    readonly property var _resumeRecoveryIntervals: [1000, 5000, 15000, 30000]
    property var _lastAppliedTargets: ({})
    // VRR mode this service set per niri output; niri drops it on a config reload.
    property var _appliedVrr: ({})

    Timer {
        id: cascadeGuard
        interval: Timing.holdMedium
        repeat: false
        onTriggered: root._lastAppliedTargets = ({})
    }

    property string _pendingReason: ""

    FileView {
        id: niriOutputsFile
        path: CompositorService.isNiri ? Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation)) + "/niri/dms/outputs.kdl" : ""
        blockLoading: true
        watchChanges: true
        onFileChanged: reload()
    }

    Timer {
        id: syncDebounce
        interval: Timing.debounceSlow
        repeat: false
        onTriggered: root._runSync()
    }

    Component.onCompleted: {
        if (SettingsData.powerProfileDisplayInUse)
            requestSync("startup");
    }

    Timer {
        id: resumeRecoveryTimer
        interval: root._resumeRecoveryIntervals[0]
        repeat: false
        onTriggered: {
            root.requestSync("resume-reconcile");
            root._resumeRecoveryAttempt++;
            if (root._resumeRecoveryAttempt < root._resumeRecoveryIntervals.length) {
                interval = root._resumeRecoveryIntervals[root._resumeRecoveryAttempt];
                restart();
                return;
            }
            root._resumeRecoveryAttempt = 0;
            interval = root._resumeRecoveryIntervals[0];
        }
    }

    Connections {
        target: SessionService
        enabled: SettingsData.powerProfileDisplayInUse
        function onSessionResumed() {
            root._resumeRecoveryAttempt = 0;
            resumeRecoveryTimer.interval = root._resumeRecoveryIntervals[0];
            resumeRecoveryTimer.restart();
        }
    }

    Connections {
        target: SettingsData
        function onActiveMaxRefreshRateChanged() {
            resumeRecoveryTimer.stop();
            root.requestSync("power-profile");
        }

        function onPowerProfileDisplayBuiltinOnlyChanged() {
            root.requestSync("power-profile");
        }

        function onActiveVrrModeChanged() {
            resumeRecoveryTimer.stop();
            root.requestSync("power-profile");
        }
    }

    Connections {
        target: SessionData
        enabled: SettingsData.powerProfileDisplayInUse
        function onActiveDisplayProfileChanged() {
            root.requestSync("profile-change");
        }

        function onActiveDisplayProfileModesChanged() {
            root.requestSync("profile-change");
        }
    }

    Connections {
        target: NiriService
        enabled: SettingsData.powerProfileDisplayInUse
        function onOutputsChanged() {
            root.requestSync("output-change");
        }

        function onConfigReloaded() {
            root._appliedVrr = ({});
            root.requestSync("config-reload");
        }
    }

    Connections {
        target: WlrOutputService
        enabled: SettingsData.powerProfileDisplayInUse
        function onStateChanged() {
            root.requestSync("output-change");
        }
    }

    function syncRefreshRates(reason) {
        const vrr = vrrTargets();
        const cap = SettingsData.activeMaxRefreshRate * 1000;
        if (cap > 0)
            applyCapTargets(cap, vrr);
        applyConfiguredTargets("power profile", reason, vrr, name => cap === 0 || !managesOutput(name));
        applyVrrTargets(vrr);
    }

    // The profile display settings touch only the built-in panel unless the user widens them.
    function managesOutput(name) {
        return !SettingsData.powerProfileDisplayBuiltinOnly || OutputModel.isBuiltinOutput(name);
    }

    // Refresh rates (Hz) the managed displays offer at their current resolution, highest first.
    readonly property var refreshRateChoices: {
        const outputs = CompositorService.isNiri ? Object.keys(NiriService.outputs || {}).map(name => Object.assign({
                "name": name
            }, NiriService.outputs[name])) : (WlrOutputService.outputs || []);
        const rates = [];
        for (const output of outputs) {
            if (!managesOutput(output.name))
                continue;
            const current = CompositorService.isNiri ? OutputModel.niriCurrentMode(output) : output.currentMode;
            if (!current)
                continue;
            for (const mode of output.modes || []) {
                const hz = Math.round(OutputModel.modeRefresh(mode) / 1000);
                if (OutputModel.modeWidth(mode) === OutputModel.modeWidth(current) && OutputModel.modeHeight(mode) === OutputModel.modeHeight(current) && !rates.includes(hz))
                    rates.push(hz);
            }
        }
        return rates.sort((a, b) => b - a);
    }

    // For the display settings: the cap (Hz) and VRR mode a power profile puts on this output right now.
    function profileCapFor(name) {
        return managesOutput(name) ? SettingsData.activeMaxRefreshRate : 0;
    }

    function profileVrrFor(name) {
        return CompositorService.isNiri && managesOutput(name) ? SettingsData.activeVrrMode : "";
    }

    // Puts back the configured mode and VRR in live output data, so saving display settings never stores a profile override.
    function withConfiguredState(outputsData) {
        for (const name in outputsData) {
            const data = outputsData[name];
            const previous = profileCapFor(name) > 0 ? findPreviousRefreshMode(name, data) : "";
            const index = previous ? (data.modes || []).indexOf(OutputModel.findModeByString(data.modes || [], previous, refreshRateTolerance)) : -1;
            if (index >= 0)
                data.current_mode = index;
            if (root._appliedVrr[name] !== undefined) {
                const configured = configuredVrrConfig(name, data);
                data.vrr_enabled = configured.vrrOnDemand === true || configured.vrr === true;
            }
        }
        return outputsData;
    }

    // niri only: other compositors take VRR from their own config.
    function vrrTargets() {
        const result = ({});
        if (!CompositorService.isNiri)
            return result;
        const mode = SettingsData.activeVrrMode;
        const outputs = NiriService.outputs || {};
        for (const name in outputs) {
            if (!outputs[name].vrr_supported)
                continue;
            const wanted = managesOutput(name) ? mode : "";
            if (wanted === "") {
                if (root._appliedVrr[name] === undefined)
                    continue;
                delete root._appliedVrr[name];
                result[name] = configuredVrrConfig(name, outputs[name]);
                log.info("Restored display VRR: ", name, " (power profile)");
                continue;
            }
            if (root._appliedVrr[name] === wanted)
                continue;
            root._appliedVrr[name] = wanted;
            result[name] = wanted === "on-demand" ? {
                "vrrOnDemand": true
            } : {
                "vrr": wanted === "on"
            };
            log.info("Updated display VRR: ", name, " ", wanted, " (power profile)");
        }
        return result;
    }

    // A mode change for the same output carries its VRR config: niri output commands share one debounced process.
    function withVrrConfig(name, config, vrrConfigs) {
        const merged = Object.assign(config, vrrConfigs[name] || {});
        delete vrrConfigs[name];
        return merged;
    }

    function applyVrrTargets(vrrConfigs) {
        for (const name in vrrConfigs)
            NiriService.applyOutputConfig(name, vrrConfigs[name]);
    }

    // niri reloads an unchanged output config without touching it, so VRR is put back from the saved file.
    function configuredVrrConfig(name, output) {
        const configured = OutputModel.parseNiriOutputs(niriOutputsFile.text());
        for (const identifier of outputIdentifiers(name, output)) {
            const entry = configured[identifier];
            if (entry)
                return entry.vrr_on_demand ? {
                    "vrrOnDemand": true
                } : {
                    "vrr": entry.vrr_enabled
                };
        }
        // shortcut: an output missing from outputs.kdl gets niri's default (off), read config.kdl if users report it.
        return {
            "vrr": false
        };
    }

    function requestSync(reason) {
        _pendingReason = reason || _pendingReason;
        syncDebounce.restart();
    }

    function _runSync() {
        syncRefreshRates(_pendingReason || "sync");
        _pendingReason = "";
    }

    function identifierHead(output) {
        return {
            "make": output?.make || "",
            "model": output?.model || "",
            "serial": output?.serial || output?.serialNumber || ""
        };
    }

    function withIdentifiers(identifiers, candidates) {
        for (const id of candidates) {
            if (!identifiers.includes(id))
                identifiers.push(id);
        }
        return identifiers;
    }

    function outputIdentifiers(outputName, output) {
        const head = identifierHead(output);
        if (!head.make || !head.model)
            return [outputName];
        return withIdentifiers([outputName], [OutputModel.niriIdentifier(head, outputName, "model"), OutputModel.modelIdentifier(head), OutputModel.hyprlandIdentifier(head, outputName, "model")]);
    }

    function previousRefreshModes() {
        return SettingsData.displayPreviousRefreshModes?.[CompositorService.compositor] || {};
    }

    function findPreviousRefreshMode(outputName, output) {
        const modes = previousRefreshModes();
        for (const identifier of outputIdentifiers(outputName, output)) {
            const entry = modes[identifier];
            const mode = typeof entry === "string" ? entry : entry?.mode;
            if (mode)
                return mode;
        }
        return "";
    }

    function storePreviousRefreshMode(outputName, output, mode) {
        const modeString = OutputModel.formatModeString(mode);
        if (!modeString)
            return;
        const modes = JSON.parse(JSON.stringify(previousRefreshModes()));
        for (const identifier of outputIdentifiers(outputName, output)) {
            modes[identifier] = {
                "mode": modeString
            };
        }
        SettingsData.setDisplayPreviousRefreshModes(CompositorService.compositor, modes);
    }

    function clearPreviousRefreshMode(outputName, output) {
        const modes = JSON.parse(JSON.stringify(previousRefreshModes()));
        let changed = false;
        for (const identifier of outputIdentifiers(outputName, output)) {
            if (modes[identifier] === undefined)
                continue;
            delete modes[identifier];
            changed = true;
        }
        if (changed)
            SettingsData.setDisplayPreviousRefreshModes(CompositorService.compositor, modes);
    }

    function applyConfiguredTargets(context, reason, vrrConfigs, include) {
        if (CompositorService.isNiri) {
            const outputs = NiriService.outputs || {};
            const applied = [];
            for (const name in outputs) {
                if (!include(name))
                    continue;
                const currentMode = OutputModel.niriCurrentMode(outputs[name]);
                const target = computeTargetMode(name, outputs[name], "niri");
                if (!target || !target.value || (!managesOutput(name) && target.source !== "previous"))
                    continue;
                if (OutputModel.modeAlreadyCurrent(currentMode, target.mode, refreshRateTolerance)) {
                    if (target.source === "previous")
                        clearPreviousRefreshMode(name, outputs[name]);
                    continue;
                }
                if (root._lastAppliedTargets[name] === target.value)
                    continue;
                root._lastAppliedTargets[name] = target.value;
                cascadeGuard.restart();
                NiriService.applyOutputConfig(name, withVrrConfig(name, {
                    "mode": target.value
                }, vrrConfigs), success => {
                    if (success && target.source === "previous")
                        clearPreviousRefreshMode(name, outputs[name]);
                });
                applied.push(name + " " + (OutputModel.modeRefresh(target.mode) / 1000).toFixed(0) + "Hz (" + target.source + ")");
            }
            if (applied.length > 0)
                log.info("Updated display refresh rate: ", applied.join(", "), " (", context, ")");
            return;
        }

        if (!WlrOutputService.wlrOutputAvailable)
            return;

        const outputs = WlrOutputService.outputs || [];
        const modeOverrides = ({});
        const restoredOutputs = [];
        const applied = [];

        for (const output of outputs) {
            if (!include(output.name))
                continue;
            const target = computeTargetMode(output.name, output, "wlr");
            if (!target || !target.value || (!managesOutput(output.name) && target.source !== "previous"))
                continue;
            if (OutputModel.modeAlreadyCurrent(output.currentMode, target.mode, refreshRateTolerance)) {
                if (target.source === "previous")
                    clearPreviousRefreshMode(output.name, output);
                continue;
            }
            if (root._lastAppliedTargets[output.name] === target.value)
                continue;
            root._lastAppliedTargets[output.name] = target.value;
            cascadeGuard.restart();
            modeOverrides[output.name] = target;
            if (target.source === "previous")
                restoredOutputs.push(output);
            applied.push(output.name + " " + (OutputModel.modeRefresh(target.mode) / 1000).toFixed(0) + "Hz (" + target.source + ")");
        }

        if (applied.length > 0) {
            log.info("Updated display refresh rate: ", applied.join(", "), " (", context, ")");
            applyWlrModeOverrides(modeOverrides, success => {
                if (!success)
                    return;
                for (const output of restoredOutputs)
                    clearPreviousRefreshMode(output.name, output);
            });
        }
    }

    // The mode to run under the cap: from the mode the user had before any cap, so raising the cap can go back up.
    function cappedTarget(name, output, currentMode, backend, cap) {
        const stored = findPreviousRefreshMode(name, output);
        const base = (stored && OutputModel.findModeByString(output.modes || [], stored, refreshRateTolerance)) || currentMode;
        const want = OutputModel.cappedRefreshMode(output, base, backend, cap, refreshRateTolerance) || base;
        if (OutputModel.modeAlreadyCurrent(currentMode, want, refreshRateTolerance))
            return null;
        if (!stored)
            storePreviousRefreshMode(name, output, currentMode);
        return want;
    }

    function applyCapTargets(cap, vrrConfigs) {
        if (CompositorService.isNiri) {
            const outputs = NiriService.outputs || {};
            const applied = [];
            for (const name in outputs) {
                if (!managesOutput(name))
                    continue;
                const currentMode = OutputModel.niriCurrentMode(outputs[name]);
                if (!currentMode)
                    continue;
                const target = cappedTarget(name, outputs[name], currentMode, "niri", cap);
                if (!target)
                    continue;
                const targetValue = OutputModel.formatNiriMode(target);
                if (root._lastAppliedTargets[name] === targetValue)
                    continue;
                root._lastAppliedTargets[name] = targetValue;
                cascadeGuard.restart();
                NiriService.applyOutputConfig(name, withVrrConfig(name, {
                    "mode": targetValue
                }, vrrConfigs));
                applied.push(name + " " + (OutputModel.modeRefresh(currentMode) / 1000).toFixed(0) + "\u2192" + (OutputModel.modeRefresh(target) / 1000).toFixed(0) + "Hz");
            }
            if (applied.length > 0)
                log.info("Updated display refresh rate: ", applied.join(", "), " (power profile)");
            return;
        }

        if (!WlrOutputService.wlrOutputAvailable)
            return;

        const outputs = WlrOutputService.outputs || [];
        const modeOverrides = ({});
        const applied = [];

        for (const output of outputs) {
            if (!managesOutput(output.name) || !output.currentMode)
                continue;
            const target = cappedTarget(output.name, output, output.currentMode, "wlr", cap);
            if (!target)
                continue;
            if (root._lastAppliedTargets[output.name] === target.id)
                continue;
            root._lastAppliedTargets[output.name] = target.id;
            cascadeGuard.restart();
            modeOverrides[output.name] = {
                "value": target.id,
                "mode": target,
                "source": "power-profile"
            };
            applied.push(output.name + " " + (OutputModel.modeRefresh(output.currentMode) / 1000).toFixed(0) + "\u2192" + (OutputModel.modeRefresh(target) / 1000).toFixed(0) + "Hz");
        }

        if (applied.length > 0) {
            log.info("Updated display refresh rate: ", applied.join(", "), " (power profile)");
            applyWlrModeOverrides(modeOverrides);
        }
    }

    function buildWlrHeads(modeOverrides) {
        const outputs = WlrOutputService.outputs || [];
        const heads = [];

        for (const output of outputs) {
            const enabled = output.enabled !== false;
            const head = {
                "name": output.name,
                "enabled": enabled
            };

            if (enabled) {
                const modeId = modeOverrides[output.name] !== undefined ? modeOverrides[output.name].value : output.currentMode?.id;
                if (modeId !== undefined)
                    head.modeId = modeId;

                head.position = {
                    "x": output.x ?? 0,
                    "y": output.y ?? 0
                };
                head.scale = output.scale ?? 1.0;
                head.transform = output.transform ?? 0;

                if (output.adaptiveSyncSupported)
                    head.adaptiveSync = output.adaptiveSync ?? 0;
            }

            heads.push(head);
        }

        return heads;
    }

    function applyWlrModeOverrides(modeOverrides, callback) {
        if (CompositorService.isHyprland || CompositorService.isMango) {
            applyModeOverridesWithoutReload(modeOverrides, callback);
            return;
        }

        WlrOutputService.applyConfiguration(buildWlrHeads(modeOverrides), callback);
    }

    // apply live and persist without a compositor config reload — full reloads
    // are a suspected trigger for IME input lockups (#3073)
    function applyModeOverridesWithoutReload(modeOverrides, callback) {
        WlrOutputService.applyConfiguration(buildWlrHeads(modeOverrides), success => {
            if (!success) {
                persistOutputsConfig(modeOverrides, callback, false);
                return;
            }
            persistOutputsConfig(modeOverrides, null, true);
            if (callback)
                callback(true);
        });
    }

    function persistOutputsConfig(modeOverrides, callback, skipReload) {
        if (CompositorService.isHyprland) {
            HyprlandService.generateOutputsConfig(buildWlrOutputsData(modeOverrides), SessionData.hyprlandOutputSettings, callback, skipReload);
            return;
        }
        MangoService.generateOutputsConfig(buildWlrOutputsData(modeOverrides), callback, skipReload);
    }

    function buildWlrOutputsData(modeOverrides) {
        const outputs = WlrOutputService.outputs || [];
        const data = ({});

        for (const output of outputs) {
            const target = modeOverrides[output.name]?.mode || output.currentMode;
            const normalizedModes = (output.modes || []).map(mode => ({
                        "id": mode.id,
                        "width": OutputModel.modeWidth(mode),
                        "height": OutputModel.modeHeight(mode),
                        "refresh_rate": OutputModel.modeRefresh(mode),
                        "preferred": mode.preferred === true || mode.is_preferred === true
                    }));
            const currentMode = target ? normalizedModes.findIndex(mode => OutputModel.modeWidth(mode) === OutputModel.modeWidth(target) && OutputModel.modeHeight(mode) === OutputModel.modeHeight(target) && Math.abs(OutputModel.modeRefresh(mode) - OutputModel.modeRefresh(target)) <= refreshRateTolerance) : -1;

            // No enabled flag: a head asleep via sleep_monitor reports enabled=false, and Mango would persist that as disable:1.
            data[output.name] = {
                "name": output.name,
                "make": output.make || "",
                "model": output.model || "",
                "serial": output.serial || output.serialNumber || "",
                "modes": normalizedModes,
                "current_mode": currentMode,
                "configured_mode": target ? OutputModel.formatModeString(target) : "",
                "vrr_supported": output.adaptiveSyncSupported ?? output.vrr_supported ?? false,
                "vrr_enabled": OutputModel.outputVrrEnabled(output),
                "logical": {
                    "x": output.x ?? 0,
                    "y": output.y ?? 0,
                    "width": OutputModel.modeWidth(target || output.currentMode) || 1920,
                    "height": OutputModel.modeHeight(target || output.currentMode) || 1080,
                    "scale": output.scale ?? 1.0,
                    "transform": OutputModel.transformName(output.transform)
                }
            };
        }

        OutputModel.markSharedIdentities(data);
        return data;
    }

    function computeTargetMode(outputName, output, backend) {
        const profileMode = findActiveProfileMode(outputName, output);
        if (profileMode) {
            const mode = OutputModel.findModeByString(output?.modes || [], profileMode, refreshRateTolerance);
            if (mode) {
                return {
                    "value": OutputModel.restoreModeValue(mode, backend),
                    "mode": mode,
                    "source": "profile"
                };
            }
        }

        const previousMode = findPreviousRefreshMode(outputName, output);
        if (previousMode) {
            const mode = OutputModel.findModeByString(output?.modes || [], previousMode, refreshRateTolerance);
            if (mode) {
                return {
                    "value": OutputModel.restoreModeValue(mode, backend),
                    "mode": mode,
                    "source": "previous"
                };
            }
        }

        return {
            "value": null,
            "mode": null,
            "source": "none"
        };
    }

    function findActiveProfileMode(outputName, output) {
        const compositor = CompositorService.compositor;
        const profileModes = SessionData.activeDisplayProfileModes?.[compositor] || {};
        if (Object.keys(profileModes).length === 0)
            return "";

        const head = identifierHead(output);
        const identifiers = head.make && head.model ? withIdentifiers([outputName], [OutputModel.niriIdentifier(head, outputName, "model"), OutputModel.modelIdentifier(head)]) : [outputName];

        for (const identifier of identifiers) {
            const mode = profileModes[identifier]?.mode;
            if (mode)
                return mode;
        }

        return "";
    }
}
