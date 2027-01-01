pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/QmlUtils.js" as QmlUtils

Singleton {
    id: root
    readonly property var log: Log.scoped("BrightnessService")

    property bool brightnessAvailable: devices.length > 0
    property var devices: []
    property var deviceBrightness: ({})
    property var deviceBrightnessUserSet: ({})
    property var deviceMaxCache: ({})
    property var userControlledDevices: ({})
    property var pendingOsdDevices: ({})
    property int brightnessVersion: 0
    property string currentDevice: ""
    property string lastIpcDevice: ""
    property var lastIpcGroup: []
    property var _groupWriteTargets: []
    property int brightnessLevel: {
        brightnessVersion;
        const deviceToUse = lastIpcDevice === "" ? getDefaultDevice() : (lastIpcDevice || currentDevice);
        if (!deviceToUse) {
            return 50;
        }

        return getDeviceBrightness(deviceToUse);
    }
    property bool brightnessInitialized: false
    property bool suppressOsd: true

    signal brightnessChanged(bool showOsd, var deviceIds)
    signal deviceSwitched

    function markDeviceUserControlled(deviceId) {
        const newControlled = Object.assign({}, userControlledDevices);
        newControlled[deviceId] = Date.now();
        userControlledDevices = newControlled;
    }

    function isDeviceUserControlled(deviceId) {
        const controlTime = userControlledDevices[deviceId];
        if (!controlTime) {
            return false;
        }
        return (Date.now() - controlTime) < 1000;
    }

    function clearDeviceUserControlled(deviceId) {
        const newControlled = Object.assign({}, userControlledDevices);
        delete newControlled[deviceId];
        userControlledDevices = newControlled;
    }

    function markDevicePendingOsd(deviceId) {
        const newPending = Object.assign({}, pendingOsdDevices);
        newPending[deviceId] = Date.now();
        pendingOsdDevices = newPending;
    }

    function isDevicePendingOsd(deviceId) {
        const pending = pendingOsdDevices[deviceId];
        if (!pending) {
            return false;
        }
        return (Date.now() - pending) < 2000;
    }

    function clearDevicePendingOsd(deviceId) {
        const newPending = Object.assign({}, pendingOsdDevices);
        delete newPending[deviceId];
        pendingOsdDevices = newPending;
    }

    function updateSingleDevice(device) {
        if (device.class === "leds") {
            return;
        }

        const isUserControlled = isDeviceUserControlled(device.id);
        if (isUserControlled) {
            return;
        }

        const deviceIndex = devices.findIndex(d => d.id === device.id);
        if (deviceIndex !== -1) {
            const cachedMax = deviceMaxCache[device.id];

            let displayMax = cachedMax || (device.class === "ddc" ? device.max : 100);
            if (displayMax > 0 && !cachedMax) {
                const newCache = Object.assign({}, deviceMaxCache);
                newCache[device.id] = displayMax;
                deviceMaxCache = newCache;
            }

            const newDevices = [...devices];
            newDevices[deviceIndex] = {
                "id": device.id,
                "name": device.id,
                "class": device.class,
                "current": device.current,
                "percentage": device.currentPercent,
                "max": device.max,
                "backend": device.backend,
                "displayMax": displayMax
            };
            devices = newDevices;
        }

        const isExponential = supportsExponential(device) && SessionData.getBrightnessExponential(device.id);
        const userSetValue = deviceBrightnessUserSet[device.id];

        let displayValue = device.currentPercent;
        if (isExponential) {
            if (userSetValue !== undefined) {
                const exponent = SessionData.getBrightnessExponent(device.id);
                const expectedHardware = Math.round(Math.pow(userSetValue / 100.0, exponent) * 100.0);
                if (Math.abs(device.currentPercent - expectedHardware) > 2) {
                    const newUserSet = Object.assign({}, deviceBrightnessUserSet);
                    delete newUserSet[device.id];
                    deviceBrightnessUserSet = newUserSet;
                    SessionData.clearBrightnessUserSetValue(device.id);
                    displayValue = linearToExponential(device.currentPercent, device.id);
                } else {
                    displayValue = userSetValue;
                }
            } else {
                displayValue = linearToExponential(device.currentPercent, device.id);
            }
        }

        const oldValue = deviceBrightness[device.id];
        const newBrightness = Object.assign({}, deviceBrightness);
        newBrightness[device.id] = displayValue;
        deviceBrightness = newBrightness;
        brightnessVersion++;

        const isPendingOsd = isDevicePendingOsd(device.id);
        if (isPendingOsd) {
            clearDevicePendingOsd(device.id);
            if (lastIpcDevice === device.id && lastIpcGroup.length > 1 && lastIpcGroup[0] === device.id) {
                brightnessChanged(true, lastIpcGroup);
            } else {
                lastIpcDevice = device.id;
                if (lastIpcGroup.length > 0)
                    lastIpcGroup = [];
                brightnessChanged(true, [device.id]);
            }
            return;
        }
        if (pendingOsdDevices[device.id]) {
            clearDevicePendingOsd(device.id);
        }

        if (!brightnessInitialized || oldValue === displayValue) {
            return;
        }
        if (suppressOsd) {
            return;
        }
        lastIpcDevice = device.id;
        if (lastIpcGroup.length > 0)
            lastIpcGroup = [];
        brightnessChanged(SettingsData.osdBrightnessExternalEnabled !== false, [device.id]);
    }

    function updateFromBrightnessState(state) {
        if (!state || !state.devices) {
            return;
        }

        const newMaxCache = Object.assign({}, deviceMaxCache);
        devices = state.devices.map(d => {
            const cachedMax = deviceMaxCache[d.id];
            let displayMax = cachedMax || (d.class === "ddc" ? d.max : 100);
            if (displayMax > 0 && !cachedMax) {
                newMaxCache[d.id] = displayMax;
            }
            return {
                "id": d.id,
                "name": d.id,
                "class": d.class,
                "current": d.current,
                "percentage": d.currentPercent,
                "max": d.max,
                "backend": d.backend,
                "displayMax": displayMax
            };
        });
        deviceMaxCache = newMaxCache;

        const newBrightness = {};
        const changedIds = [];

        for (const device of state.devices) {
            const isExponential = supportsExponential(device) && SessionData.getBrightnessExponential(device.id);
            const userSetValue = deviceBrightnessUserSet[device.id];
            const oldValue = deviceBrightness[device.id];

            if (isExponential) {
                if (userSetValue !== undefined) {
                    newBrightness[device.id] = userSetValue;
                } else {
                    newBrightness[device.id] = linearToExponential(device.currentPercent, device.id);
                }
            } else {
                newBrightness[device.id] = device.currentPercent;
            }

            const newValue = newBrightness[device.id];
            if (oldValue !== undefined && oldValue !== newValue) {
                changedIds.push(device.id);
            }
        }
        deviceBrightness = newBrightness;
        brightnessVersion++;

        brightnessAvailable = devices.length > 0;

        if (devices.length > 0 && !currentDevice) {
            const lastDevice = SessionData.lastBrightnessDevice || "";
            const deviceExists = devices.some(d => d.id === lastDevice);
            if (deviceExists) {
                setCurrentDevice(lastDevice, false);
            } else {
                const nonLedDevice = devices.find(d => !isLedDevice(d));
                const defaultDevice = internalPanelDevice() || nonLedDevice || devices[0];
                setCurrentDevice(defaultDevice.id, false);
            }
        }

        const shouldShowOsd = brightnessInitialized && changedIds.length > 0 && !suppressOsd;

        if (!brightnessInitialized) {
            brightnessInitialized = true;
        }

        let hasPendingOsd = false;
        for (const id of changedIds) {
            if (isDevicePendingOsd(id)) {
                clearDevicePendingOsd(id);
                hasPendingOsd = true;
            } else if (pendingOsdDevices[id]) {
                clearDevicePendingOsd(id);
            }
        }

        if (shouldShowOsd) {
            brightnessChanged(hasPendingOsd || SettingsData.osdBrightnessExternalEnabled !== false, changedIds);
        }
    }

    function setBrightness(percentage, device, suppressOsd) {
        const actualDevice = device === "" ? getDefaultDevice() : (device || currentDevice || getDefaultDevice());
        if (!actualDevice) {
            log.warn("No device selected for brightness change");
            return;
        }

        const isGroupFollower = _groupWriteTargets.length > 1 && _groupWriteTargets[0] !== actualDevice && _groupWriteTargets.includes(actualDevice);
        const groupTargets = _groupWriteTargets.length > 1 && _groupWriteTargets[0] === actualDevice ? _groupWriteTargets : [];
        if (!isGroupFollower) {
            if (actualDevice !== lastIpcDevice) {
                lastIpcDevice = actualDevice;
            }
            if (groupTargets.length > 0) {
                lastIpcGroup = groupTargets;
            } else if (lastIpcGroup.length > 0) {
                lastIpcGroup = [];
            }
        }

        const deviceInfo = getCurrentDeviceInfoByName(actualDevice);
        const isExponential = supportsExponential(deviceInfo) && SessionData.getBrightnessExponential(actualDevice);
        const maxValue = brightnessMaximum(deviceInfo);

        if (maxValue <= 0) {
            log.warn("Invalid max value for device", actualDevice, "- skipping brightness change");
            return;
        }

        const clampedValue = quantizeDeviceBrightness(percentage, deviceInfo);

        if (!DMSService.isConnected) {
            log.warn("Not connected to DMS");
            return;
        }

        const showsOsdAtOnce = ["leds", "ddc", "software"].includes(deviceInfo?.class);

        if (suppressOsd) {
            markDeviceUserControlled(actualDevice);
        } else if (!showsOsdAtOnce) {
            markDevicePendingOsd(actualDevice);
        }

        const newBrightness = Object.assign({}, deviceBrightness);
        newBrightness[actualDevice] = clampedValue;
        deviceBrightness = newBrightness;
        brightnessVersion++;

        if (showsOsdAtOnce && !suppressOsd) {
            brightnessChanged(true, groupTargets.length > 0 ? groupTargets : [actualDevice]);
        }

        if (isExponential) {
            const newUserSet = Object.assign({}, deviceBrightnessUserSet);
            newUserSet[actualDevice] = clampedValue;
            deviceBrightnessUserSet = newUserSet;
            SessionData.setBrightnessUserSetValue(actualDevice, clampedValue);
        }

        const params = {
            "device": actualDevice,
            "percent": clampedValue
        };
        if (isExponential) {
            params.exponential = true;
            params.exponent = SessionData.getBrightnessExponent(actualDevice);
        }

        DMSService.sendRequest("brightness.setBrightness", params, response => {
            if (response.error) {
                clearDevicePendingOsd(actualDevice);
                log.error("Failed to set brightness:", response.error);
                ToastService.showError(I18n.tr("Failed to set brightness"), response.error, "", "brightness");
            } else {
                ToastService.dismissCategory("brightness");
            }
        });
    }

    function setGroupBrightness(percentage, deviceIds, suppressOsd) {
        const lead = getCurrentDeviceInfoByName(deviceIds[0]);
        const leadMin = brightnessMinimum(lead);
        const leadMax = brightnessMaximum(lead);
        const ratio = leadMax > leadMin ? Math.max(0, Math.min(1, (percentage - leadMin) / (leadMax - leadMin))) : 1;

        _groupWriteTargets = deviceIds;
        try {
            for (const id of deviceIds.slice(1)) {
                const info = getCurrentDeviceInfoByName(id);
                const min = brightnessMinimum(info);
                setBrightness(Math.round(min + ratio * (brightnessMaximum(info) - min)), id, true);
            }
            setBrightness(percentage, deviceIds[0], suppressOsd);
        } finally {
            _groupWriteTargets = [];
        }
        lastIpcGroup = deviceIds;
    }

    function lastIpcTargets() {
        return lastIpcGroup.length > 1 && lastIpcGroup[0] === lastIpcDevice ? lastIpcGroup : [lastIpcDevice];
    }

    function setCurrentDevice(deviceName, saveToSession = false) {
        if (currentDevice === deviceName) {
            return;
        }

        currentDevice = deviceName;
        lastIpcDevice = deviceName;

        if (saveToSession) {
            SessionData.setLastBrightnessDevice(deviceName);
        }

        deviceSwitched();
    }

    function getDeviceBrightness(deviceName) {
        if (!deviceName) {
            return 50;
        }

        if (deviceName in deviceBrightness) {
            return deviceBrightness[deviceName];
        }

        return 50;
    }

    function linearToExponential(linearPercent, deviceName) {
        const exponent = SessionData.getBrightnessExponent(deviceName);
        const hardwarePercent = linearPercent / 100.0;
        const normalizedPercent = Math.pow(hardwarePercent, 1.0 / exponent);
        return Math.round(normalizedPercent * 100.0);
    }

    function internalPanelActive() {
        return Quickshell.screens.some(s => isInternalPanelName(s.name));
    }

    function isInternalPanelName(name) {
        return /^(eDP|LVDS|DSI)/i.test(name);
    }

    function internalPanelDevice() {
        if (!internalPanelActive())
            return null;
        return devices.find(d => d.class === "backlight") || devices.find(d => d.class === "software" && isInternalPanelName(d.id.split(":").pop())) || null;
    }

    function getDefaultDevice() {
        const internal = internalPanelDevice();
        if (internal)
            return internal.id;
        const nonLedDevice = devices.find(d => d.class !== "backlight" && !isLedDevice(d));
        if (nonLedDevice)
            return nonLedDevice.id;
        return devices.length > 0 ? devices[0].id : "";
    }

    function pinnedDevices(pinKey) {
        if (!pinKey)
            return [];
        const pinned = QmlUtils.normalizePinList((CacheData.brightnessDevicePins || {})[pinKey]);
        return pinned.filter(id => devices.some(d => d.id === id));
    }

    function resolveScreen(screen) {
        if (typeof screen !== "string")
            return screen ?? null;
        return (Quickshell.screens || []).find(s => s.name === screen) ?? null;
    }

    function screenPinKeys(screen) {
        const resolved = resolveScreen(screen);
        if (!resolved)
            return typeof screen === "string" && screen ? [screen] : [];
        return SettingsData.getScreenKeys(resolved);
    }

    function screenPinnedDevices(screen) {
        const pins = CacheData.brightnessDevicePins || {};
        for (const key of screenPinKeys(screen)) {
            if (pins[key] !== undefined)
                return pinnedDevices(key);
        }
        return [];
    }

    function migrateScreenPins(screen) {
        const resolved = resolveScreen(screen);
        if (!resolved)
            return typeof screen === "string" ? screen : "";
        const canonical = SettingsData.getScreenDisplayName(resolved);
        const keys = screenPinKeys(resolved);
        const migrationKeys = typeof SettingsData.getScreenMigrationKeys === "function" ? SettingsData.getScreenMigrationKeys(resolved) : keys;
        const pins = JSON.parse(JSON.stringify(CacheData.brightnessDevicePins || {}));
        let merged = QmlUtils.normalizePinList(pins[canonical]);
        let changed = false;
        if (pins[canonical] === undefined) {
            const sourceKey = keys.find(key => pins[key] !== undefined);
            if (sourceKey !== undefined) {
                merged = QmlUtils.normalizePinList(pins[sourceKey]);
                changed = true;
            }
        }
        for (const key of migrationKeys) {
            if (key === canonical || pins[key] === undefined)
                continue;
            for (const id of QmlUtils.normalizePinList(pins[key])) {
                if (!merged.includes(id))
                    merged.push(id);
            }
            delete pins[key];
            changed = true;
        }
        if (changed) {
            if (merged.length > 0)
                pins[canonical] = merged;
            else
                delete pins[canonical];
            CacheData.set("brightnessDevicePins", pins);
        }
        return canonical;
    }

    function _screenHasSharedPins(screen, pinKey, pins) {
        return screenPinKeys(screen).some(key => key !== pinKey && pins[key] !== undefined);
    }

    function toggleScreenPin(screen, deviceName) {
        const pinKey = migrateScreenPins(screen);
        if (!pinKey || !deviceName)
            return;
        const pins = QmlUtils.togglePinEntry(CacheData.brightnessDevicePins, pinKey, deviceName, Infinity);
        if (pins[pinKey] === undefined && _screenHasSharedPins(screen, pinKey, pins))
            pins[pinKey] = [];
        CacheData.set("brightnessDevicePins", pins);
    }

    function clearScreenPins(screen) {
        const pinKey = migrateScreenPins(screen);
        if (!pinKey)
            return;
        const pins = JSON.parse(JSON.stringify(CacheData.brightnessDevicePins || {}));
        delete pins[pinKey];
        if (_screenHasSharedPins(screen, pinKey, pins))
            pins[pinKey] = [];
        CacheData.set("brightnessDevicePins", pins);
    }

    function screenMatchedDevice(screen) {
        const resolved = resolveScreen(screen);
        const screenName = resolved?.name || (typeof screen === "string" ? screen : "");
        if (!screenName)
            return "";
        if (isInternalPanelName(screenName)) {
            const internal = internalPanelDevice();
            if (internal)
                return internal.id;
        }
        const software = devices.find(d => d.class === "software" && d.id.split(":").pop() === screenName);
        if (software)
            return software.id;
        if (!isInternalPanelName(screenName)) {
            const externalScreens = (Quickshell.screens || []).filter(s => !isInternalPanelName(s.name));
            const ddcDevices = devices.filter(d => d.class === "ddc");
            if (externalScreens.length === 1 && ddcDevices.length === 1)
                return ddcDevices[0].id;
        }
        return "";
    }

    function screenAutoTargets(screen) {
        const pinned = screenPinnedDevices(screen);
        if (pinned.length > 0)
            return pinned;
        const matched = screenMatchedDevice(screen);
        return matched ? [matched] : [];
    }

    function screenBrightnessTargets(screen) {
        const targets = screenAutoTargets(screen);
        if (targets.length > 0)
            return targets;
        const fallback = getDefaultDevice();
        return fallback ? [fallback] : [];
    }

    function sliderDefaultTargets(screen, widgetDeviceName, explicitDevice = false) {
        if (!brightnessAvailable || !devices || devices.length === 0)
            return [];
        if (explicitDevice && widgetDeviceName && getCurrentDeviceInfoByName(widgetDeviceName))
            return [widgetDeviceName];
        const targets = screenAutoTargets(screen);
        if (targets.length > 0)
            return targets;
        if (widgetDeviceName && getCurrentDeviceInfoByName(widgetDeviceName))
            return [widgetDeviceName];
        const currentInfo = currentDevice ? getCurrentDeviceInfoByName(currentDevice) : null;
        if (currentInfo && !isLedDevice(currentInfo))
            return [currentDevice];
        const fallback = getDefaultDevice();
        return fallback ? [fallback] : [];
    }

    function adjustScreenBrightness(screen, step, direction) {
        if (!brightnessAvailable || !direction)
            return false;
        const targets = screenBrightnessTargets(screen);
        const lead = targets[0] ?? "";
        if (!lead)
            return false;
        const info = getCurrentDeviceInfoByName(lead);
        const current = getDeviceBrightness(lead);
        const stepValue = Math.max(1, Math.round(step));
        const next = stepDeviceBrightness(current, stepValue, direction, info);

        if (lead !== currentDevice)
            setCurrentDevice(lead, false);
        lastIpcDevice = lead;
        lastIpcGroup = targets;
        if (next === current) {
            if (!suppressOsd)
                brightnessChanged(true, targets);
            return true;
        }
        setGroupBrightness(next, targets, false);
        return true;
    }

    function isLedDevice(device) {
        return device?.class === "leds";
    }

    function isKeyboardBacklight(device) {
        return isLedDevice(device) && deviceTail(device).toLowerCase().includes("kbd");
    }

    function keyboardBacklightDevices() {
        return (devices || []).filter(d => isKeyboardBacklight(d)).map(d => d.id);
    }

    function resolveIpcTargets(device) {
        if (!device) {
            const preferred = getPreferredDevices();
            if (preferred.length > 0)
                return preferred;
            return currentDevice ? [currentDevice] : [];
        }
        if (device === "kbd")
            return keyboardBacklightDevices();
        return [device];
    }

    function isDiscreteLedDevice(deviceInfo) {
        return Boolean(deviceInfo && deviceInfo.class === "leds" && deviceInfo.max > 0 && deviceInfo.max < 100);
    }

    function supportsExponential(deviceInfo) {
        return Boolean(deviceInfo && deviceInfo.class !== "software" && !isDiscreteLedDevice(deviceInfo));
    }

    function quantizeDeviceBrightness(percentage, deviceInfo) {
        const minValue = brightnessMinimum(deviceInfo);
        const maxValue = brightnessMaximum(deviceInfo);
        const clamped = Math.max(minValue, Math.min(maxValue, percentage));
        if (!isDiscreteLedDevice(deviceInfo))
            return Math.round(clamped);
        const unit = Math.max(0, Math.min(deviceInfo.max, Math.round(clamped * deviceInfo.max / 100)));
        return Math.max(minValue, Math.min(maxValue, Math.round(unit * 100 / deviceInfo.max)));
    }

    function sliderStep(deviceInfo) {
        if (!isDiscreteLedDevice(deviceInfo))
            return 1;
        return deviceInfo.max < 10 ? 100 : 10;
    }

    function sliderMaximum(deviceInfo) {
        if (!isDiscreteLedDevice(deviceInfo))
            return brightnessMaximum(deviceInfo);
        return deviceInfo.max * sliderStep(deviceInfo);
    }

    function sliderShowStops(deviceInfo) {
        return isDiscreteLedDevice(deviceInfo) && deviceInfo.max <= 10;
    }

    function toSliderValue(percentage, deviceInfo) {
        if (!isDiscreteLedDevice(deviceInfo))
            return Math.round(percentage);
        const unit = Math.max(0, Math.min(deviceInfo.max, Math.round(percentage * deviceInfo.max / 100)));
        return unit * sliderStep(deviceInfo);
    }

    function fromSliderValue(sliderValue, deviceInfo) {
        if (!isDiscreteLedDevice(deviceInfo))
            return Math.round(sliderValue);
        const step = sliderStep(deviceInfo);
        const unit = Math.max(0, Math.min(deviceInfo.max, Math.round(sliderValue / step)));
        return Math.round(unit * 100 / deviceInfo.max);
    }

    function stepDeviceBrightness(currentBrightness, stepValue, direction, deviceInfo) {
        if (!Number.isFinite(stepValue) || stepValue <= 0 || !direction)
            return currentBrightness;
        const minValue = brightnessMinimum(deviceInfo);
        const maxValue = brightnessMaximum(deviceInfo);
        const step = Math.max(1, stepValue);
        // Low-step LEDs (1..3 levels on laptops) must advance at least one hardware level per keypress
        if (isDiscreteLedDevice(deviceInfo)) {
            const deltaUnits = Math.max(1, Math.round(step * deviceInfo.max / 100));
            const currentUnit = Math.round(currentBrightness * deviceInfo.max / 100);
            const nextUnit = Math.max(0, Math.min(deviceInfo.max, currentUnit + direction * deltaUnits));
            return Math.max(minValue, Math.min(maxValue, Math.round(nextUnit * 100 / deviceInfo.max)));
        }
        return Math.max(minValue, Math.min(maxValue, currentBrightness + direction * step));
    }

    function getPreferredDevices() {
        return screenBrightnessTargets(CompositorService.getFocusedScreen());
    }

    function screenTargets(screen) {
        const pinned = screenPinnedDevices(screen);
        if (pinned.length > 0)
            return pinned;
        const lastInfo = lastIpcDevice ? getCurrentDeviceInfoByName(lastIpcDevice) : null;
        if (lastInfo && !isLedDevice(lastInfo))
            return lastIpcTargets();
        return screenBrightnessTargets(screen);
    }

    function screenShowsOsd(screen, deviceIds) {
        const pinned = screenPinnedDevices(screen);
        if (pinned.length === 0)
            return true;
        const ids = deviceIds || [];
        if (ids.some(id => pinned.includes(id)))
            return true;
        return ids.length > 0 && ids.every(id => isLedDevice(getCurrentDeviceInfoByName(id)));
    }

    function screenLeadDevice(screen) {
        return screenTargets(screen)[0] ?? "";
    }

    function getCurrentDeviceInfo() {
        const deviceToUse = lastIpcDevice === "" ? getDefaultDevice() : (lastIpcDevice || currentDevice);
        if (!deviceToUse) {
            return null;
        }

        for (const device of devices) {
            if (device.id === deviceToUse) {
                return device;
            }
        }
        return null;
    }

    function isCurrentDeviceReady() {
        const deviceToUse = lastIpcDevice === "" ? getDefaultDevice() : (lastIpcDevice || currentDevice);
        return deviceToUse !== "";
    }

    function getCurrentDeviceInfoByName(deviceName) {
        if (!deviceName) {
            return null;
        }

        for (const device of devices) {
            if (device.id === deviceName) {
                return device;
            }
        }
        return null;
    }

    function getDeviceMax(deviceName) {
        return brightnessMaximum(getCurrentDeviceInfoByName(deviceName));
    }

    function brightnessMinimum(deviceInfo) {
        if (!deviceInfo)
            return 1;
        return (deviceInfo.class === "leds" || deviceInfo.class === "software") ? 0 : 1;
    }

    function brightnessMaximum(deviceInfo) {
        if (!deviceInfo || (supportsExponential(deviceInfo) && SessionData.getBrightnessExponential(deviceInfo.id)))
            return 100;
        return deviceInfo.displayMax || 100;
    }

    function brightnessUnit(deviceInfo) {
        if (!deviceInfo || (supportsExponential(deviceInfo) && SessionData.getBrightnessExponential(deviceInfo.id)))
            return "%";
        return deviceInfo.class === "ddc" ? "" : "%";
    }

    function deviceTail(device) {
        if (!device)
            return "";
        const raw = device.id || device.name || "";
        const cls = device.class || "";
        if (cls && raw.startsWith(cls + ":"))
            return raw.slice(cls.length + 1);
        return raw;
    }

    function deviceTitle(device) {
        if (!device)
            return "";
        const tail = deviceTail(device);
        switch (device.class || "") {
        case "software": {
            const screens = Quickshell.screens || [];
            const screen = screens.find(s => s.name === tail);
            const model = SettingsData.getScreenModel(screen);
            if (!model)
                return tail;
            const duplicateModel = screens.filter(s => SettingsData.getScreenModel(s) === model).length > 1;
            return duplicateModel ? model + " (" + tail + ")" : model;
        }
        case "backlight": {
            const backlights = (devices || []).filter(d => d.class === "backlight");
            const label = I18n.tr("Built-in display", "brightness device title for an internal laptop or tablet panel");
            return backlights.length > 1 && tail ? label + " (" + tail + ")" : label;
        }
        case "ddc": {
            const screens = Quickshell.screens || [];
            const externalScreens = screens.filter(s => !isInternalPanelName(s.name));
            const ddcDevices = (devices || []).filter(d => d.class === "ddc");
            const externalModel = externalScreens.length === 1 ? SettingsData.getScreenModel(externalScreens[0]) : "";
            if (externalScreens.length === 1 && ddcDevices.length === 1 && externalModel) {
                const softwareCoversScreen = (devices || []).some(d => d.class === "software" && deviceTail(d) === externalScreens[0].name);
                if (!softwareCoversScreen)
                    return externalModel;
            }
            return tail;
        }
        case "leds": {
            if (!isKeyboardBacklight(device))
                return tail;
            const kbdDevices = (devices || []).filter(d => isKeyboardBacklight(d));
            const label = I18n.tr("Keyboard backlight", "brightness device title for keyboard illumination");
            if (kbdDevices.length <= 1)
                return label;
            const sep = tail.indexOf("::");
            const prefix = sep > 0 ? tail.slice(0, sep) : "";
            if (!prefix)
                return label + " (" + tail + ")";
            const samePrefix = kbdDevices.filter(d => {
                const dt = deviceTail(d);
                const ds = dt.indexOf("::");
                return ds > 0 && dt.slice(0, ds) === prefix;
            }).length > 1;
            return label + " (" + (samePrefix ? tail : prefix) + ")";
        }
        default:
            return tail;
        }
    }

    function deviceClassLabel(device) {
        switch (device?.class || "") {
        case "backlight":
            return I18n.tr("Backlight device", "brightness device class label");
        case "ddc":
            return I18n.tr("DDC/CI monitor", "brightness device class label");
        case "leds":
            return I18n.tr("LED device", "brightness device class label");
        case "software":
            return I18n.tr("Software dimming", "brightness device class label, dimmed through the gamma ramp");
        default:
            return device?.class || "";
        }
    }

    function deviceDetail(device, title) {
        if (!device)
            return "";
        const resolvedTitle = title || deviceTitle(device);
        const tail = deviceTail(device);
        const classLabel = deviceClassLabel(device);
        switch (device.class || "") {
        case "software":
            if (tail && resolvedTitle !== tail && !resolvedTitle.includes("(" + tail + ")"))
                return tail + " · " + classLabel;
            return classLabel;
        case "backlight":
            if (tail && resolvedTitle !== tail && !resolvedTitle.includes("(" + tail + ")"))
                return tail + " · " + classLabel;
            return classLabel;
        case "ddc":
            if (tail && resolvedTitle !== tail)
                return tail + " · " + classLabel;
            return classLabel;
        case "leds":
            if (tail.toLowerCase().includes("kbd")) {
                const sep = tail.indexOf("::");
                const prefix = sep > 0 ? tail.slice(0, sep) : "";
                if (prefix && !resolvedTitle.includes("(" + prefix + ")") && !resolvedTitle.includes("(" + tail + ")"))
                    return prefix + " · " + classLabel;
            }
            return classLabel;
        default:
            return classLabel;
        }
    }

    function brightnessIconName(deviceInfo, level) {
        if (!deviceInfo)
            return "brightness_medium";
        switch (deviceInfo.class) {
        case "backlight":
        case "ddc":
        case "software":
            break;
        default:
            return deviceTail(deviceInfo).toLowerCase().includes("kbd") ? "keyboard" : "lightbulb";
        }
        if (level === undefined)
            return "brightness_medium";
        const ratio = level / brightnessMaximum(deviceInfo);
        if (ratio <= 0.33)
            return "brightness_low";
        return ratio <= 0.66 ? "brightness_medium" : "brightness_high";
    }

    function brightnessLevelIconName(deviceInfo, level) {
        if (isKeyboardBacklight(deviceInfo)) {
            if (level === undefined)
                return "backlight_high";
            if (!(level > 0))
                return "backlight_high_off";
            const max = brightnessMaximum(deviceInfo);
            return max > 0 && (level / max) <= 0.5 ? "backlight_low" : "backlight_high";
        }
        if (!deviceInfo || level === undefined)
            return "brightness_medium";
        const max = brightnessMaximum(deviceInfo);
        const ratio = max > 0 ? level / max : 0;
        if (ratio <= 0.33)
            return "brightness_low";
        return ratio <= 0.66 ? "brightness_medium" : "brightness_high";
    }

    function rescanDevices() {
        if (!DMSService.isConnected) {
            return;
        }

        DMSService.sendRequest("brightness.rescan", null, response => {
            if (response.error) {
                log.error("Failed to rescan brightness devices:", response.error);
            }
        });
    }

    function requestBrightnessState() {
        if (!DMSService.isConnected) {
            return;
        }

        DMSService.sendRequest("brightness.getState", null, response => {
            if (response.error) {
                log.error("Failed to request brightness state:", response.error);
                return;
            }
            if (response.result) {
                updateFromBrightnessState(response.result);
            }
        });
    }

    function updateDeviceBrightnessDisplay(deviceName) {
        brightnessVersion++;
        brightnessChanged();
    }

    Connections {
        target: SessionData

        function onBrightnessDisplayHintChanged(deviceName) {
            root.updateDeviceBrightnessDisplay(deviceName);
        }
    }

    Timer {
        id: osdSuppressTimer
        interval: Timing.hold
        running: true
        onTriggered: suppressOsd = false
    }

    Component.onCompleted: {
        deviceBrightnessUserSet = Object.assign({}, SessionData.brightnessUserSetValues);
        if (DMSService.isConnected) {
            requestBrightnessState();
        }
    }

    Timer {
        id: rescanTimer
        property var schedule: []
        property int attempt: 0
        repeat: false
        function run(intervals) {
            schedule = intervals;
            attempt = 0;
            interval = intervals[0];
            restart();
        }
        onTriggered: {
            rescanDevices();
            attempt++;
            if (attempt < schedule.length) {
                interval = schedule[attempt];
                restart();
                return;
            }
            osdSuppressTimer.restart();
        }
    }

    Connections {
        target: Quickshell

        function onScreensChanged() {
            suppressOsd = true;
            rescanTimer.run(Timing.brightnessHotplugRescanSchedule);
        }
    }

    Connections {
        target: DMSService

        function onConnectionStateChanged() {
            if (!DMSService.isConnected) {
                brightnessAvailable = false;
                return;
            }
            requestBrightnessState();
        }

        function onBrightnessStateUpdate(data) {
            updateFromBrightnessState(data);
        }

        function onBrightnessDeviceUpdate(device) {
            updateSingleDevice(device);
        }
    }

    Connections {
        target: SessionService

        function onSessionResumed() {
            suppressOsd = true;
            osdSuppressTimer.restart();
            rescanTimer.run(Timing.resumeRecoverySchedule);
        }
    }

    IpcHandler {
        function set(percentage: string, device: string): string {
            if (!root.brightnessAvailable)
                return "Brightness control not available";

            const value = parseInt(percentage);
            if (isNaN(value))
                return "Invalid brightness value: " + percentage;

            const targets = root.resolveIpcTargets(device);
            const actualDevice = targets[0] ?? "";

            if (device === "kbd" && !actualDevice)
                return "No keyboard backlight available";
            if (actualDevice && !root.devices.some(d => d.id === actualDevice))
                return "Device not found: " + actualDevice;

            const deviceInfo = actualDevice ? root.getCurrentDeviceInfoByName(actualDevice) : null;
            const appliedValue = deviceInfo ? root.quantizeDeviceBrightness(value, deviceInfo) : Math.max(0, Math.min(100, value));

            root.lastIpcDevice = actualDevice;
            if (actualDevice && actualDevice !== root.currentDevice && !root.isLedDevice(deviceInfo))
                root.setCurrentDevice(actualDevice, false);

            root.setGroupBrightness(appliedValue, targets);

            return targets.length > 0 && actualDevice ? "Brightness set to " + appliedValue + "% on " + targets.join(", ") : "Brightness set to " + appliedValue + "%";
        }

        function increment(step: string, device: string): string {
            if (!root.brightnessAvailable)
                return "Brightness control not available";

            const targets = root.resolveIpcTargets(device);
            const actualDevice = targets[0] ?? "";

            if (device === "kbd" && !actualDevice)
                return "No keyboard backlight available";
            if (actualDevice && !root.devices.some(d => d.id === actualDevice))
                return "Device not found: " + actualDevice;

            const stepValue = parseInt(step || "5");
            if (isNaN(stepValue) || stepValue <= 0)
                return "Invalid step value: " + step;

            const currentBrightness = root.getDeviceBrightness(actualDevice);
            const deviceInfo = root.getCurrentDeviceInfoByName(actualDevice);
            root.lastIpcDevice = actualDevice;
            if (actualDevice && actualDevice !== root.currentDevice && !root.isLedDevice(deviceInfo))
                root.setCurrentDevice(actualDevice, false);
            const newBrightness = root.stepDeviceBrightness(currentBrightness, stepValue, 1, deviceInfo);
            const appliedDelta = root.isDiscreteLedDevice(deviceInfo) ? Math.abs(newBrightness - currentBrightness) : stepValue;

            root.setGroupBrightness(newBrightness, targets);

            return "Brightness increased by " + appliedDelta + "%" + (device ? " on " + targets.join(", ") : "");
        }

        function decrement(step: string, device: string): string {
            if (!root.brightnessAvailable)
                return "Brightness control not available";

            const targets = root.resolveIpcTargets(device);
            const actualDevice = targets[0] ?? "";

            if (device === "kbd" && !actualDevice)
                return "No keyboard backlight available";
            if (actualDevice && !root.devices.some(d => d.id === actualDevice))
                return "Device not found: " + actualDevice;

            const stepValue = parseInt(step || "5");
            if (isNaN(stepValue) || stepValue <= 0)
                return "Invalid step value: " + step;

            const currentBrightness = root.getDeviceBrightness(actualDevice);
            const deviceInfo = root.getCurrentDeviceInfoByName(actualDevice);
            root.lastIpcDevice = actualDevice;
            if (actualDevice && actualDevice !== root.currentDevice && !root.isLedDevice(deviceInfo))
                root.setCurrentDevice(actualDevice, false);
            const newBrightness = root.stepDeviceBrightness(currentBrightness, stepValue, -1, deviceInfo);
            const appliedDelta = root.isDiscreteLedDevice(deviceInfo) ? Math.abs(newBrightness - currentBrightness) : stepValue;

            root.setGroupBrightness(newBrightness, targets);

            return "Brightness decreased by " + appliedDelta + "%" + (device ? " on " + targets.join(", ") : "");
        }

        function status(): string {
            if (!root.brightnessAvailable) {
                return "Brightness control not available";
            }

            const dev = root.currentDevice || root.getDefaultDevice();
            return "Device: " + dev + " - Brightness: " + root.getDeviceBrightness(dev) + "%";
        }

        function list(): string {
            if (!root.brightnessAvailable) {
                return "No brightness devices available";
            }

            let result = "Available devices:\n";
            for (const device of root.devices) {
                const isExp = root.supportsExponential(device) && SessionData.getBrightnessExponential(device.id);
                result += device.id + " (" + device.class + ")" + (isExp ? " [exponential]" : "") + "\n";
            }
            return result;
        }

        function enableExponential(device: string): string {
            if (!root.brightnessAvailable)
                return "Brightness control not available";
            const targets = root.resolveIpcTargets(device);
            if (targets.length === 0)
                return device === "kbd" ? "No keyboard backlight available" : "No device specified";
            const unknown = targets.find(id => !root.devices.some(d => d.id === id));
            if (unknown)
                return "Device not found: " + unknown;
            const supported = targets.filter(id => root.supportsExponential(root.getCurrentDeviceInfoByName(id)));
            if (supported.length === 0)
                return "Exponential mode not supported for " + targets.join(", ");

            for (const id of supported)
                SessionData.setBrightnessExponential(id, true);
            root.brightnessVersion++;
            return "Exponential mode enabled for " + supported.join(", ");
        }

        function disableExponential(device: string): string {
            if (!root.brightnessAvailable)
                return "Brightness control not available";
            const targets = root.resolveIpcTargets(device);
            if (targets.length === 0)
                return device === "kbd" ? "No keyboard backlight available" : "No device specified";
            const unknown = targets.find(id => !root.devices.some(d => d.id === id));
            if (unknown)
                return "Device not found: " + unknown;
            const supported = targets.filter(id => root.supportsExponential(root.getCurrentDeviceInfoByName(id)));
            if (supported.length === 0)
                return "Exponential mode not supported for " + targets.join(", ");

            for (const id of supported)
                SessionData.setBrightnessExponential(id, false);
            root.brightnessVersion++;
            return "Exponential mode disabled for " + supported.join(", ");
        }

        function toggleExponential(device: string): string {
            if (!root.brightnessAvailable)
                return "Brightness control not available";
            const targets = root.resolveIpcTargets(device);
            if (targets.length === 0)
                return device === "kbd" ? "No keyboard backlight available" : "No device specified";
            const unknown = targets.find(id => !root.devices.some(d => d.id === id));
            if (unknown)
                return "Device not found: " + unknown;
            const supported = targets.filter(id => root.supportsExponential(root.getCurrentDeviceInfoByName(id)));
            if (supported.length === 0)
                return "Exponential mode not supported for " + targets.join(", ");

            const nextState = !SessionData.getBrightnessExponential(supported[0]);
            for (const id of supported)
                SessionData.setBrightnessExponential(id, nextState);
            root.brightnessVersion++;
            return "Exponential mode " + (nextState ? "enabled" : "disabled") + " for " + supported.join(", ");
        }

        target: "brightness"
    }
}
