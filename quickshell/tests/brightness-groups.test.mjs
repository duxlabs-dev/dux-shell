import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const SERVICE = "../Services/BrightnessService.qml";
const plain = value => JSON.parse(JSON.stringify(value));

function functionSource(file, name) {
    const source = readFileSync(new URL(file, import.meta.url), "utf8");
    const found = source.match(new RegExp(`^    function ${name}\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in ${file}`);
    return found[0];
}

function service(globals) {
    const context = vm.createContext({
        QmlUtils: loadScript(new URL("../Common/QmlUtils.js", import.meta.url)),
        I18n: { tr: text => text },
        Quickshell: { screens: [] },
        CompositorService: { getFocusedScreen: () => null },
        SettingsData: {
            getScreenDisplayName: screen => screen?.name ?? "",
            getScreenKeys: screen => [screen?.name, screen?.model].filter(Boolean)
        },
        SessionData: {
            lastBrightnessDevice: "",
            getBrightnessExponential: () => false,
            getBrightnessExponent: () => 2.0,
            clearBrightnessUserSetValue() {},
            setLastBrightnessDevice() {}
        },
        CacheData: { brightnessDevicePins: {} },
        devices: [],
        deviceBrightness: {},
        deviceBrightnessUserSet: {},
        deviceMaxCache: {},
        userControlledDevices: {},
        pendingOsdDevices: {},
        brightnessVersion: 0,
        brightnessInitialized: true,
        brightnessAvailable: true,
        suppressOsd: false,
        currentDevice: "",
        lastIpcGroup: [],
        _groupWriteTargets: [],
        lastIpcDevice: "",
        DMSService: { isConnected: true, sendRequest() {} },
        ToastService: { showError() {}, dismissCategory() {} },
        log: { warn() {}, error() {} },
        markDeviceUserControlled() {},
        linearToExponential: value => value,
        deviceSwitched() {},
        brightnessChanged() {}
    });
    context.root = context;
    for (const name of [
        "isDeviceUserControlled",
        "markDevicePendingOsd",
        "isDevicePendingOsd",
        "clearDevicePendingOsd",
        "updateSingleDevice",
        "updateFromBrightnessState",
        "getDeviceBrightness",
        "getCurrentDeviceInfoByName",
        "brightnessMinimum",
        "brightnessMaximum",
        "setCurrentDevice",
        "internalPanelActive",
        "isInternalPanelName",
        "internalPanelDevice",
        "getDefaultDevice",
        "setBrightness",
        "setGroupBrightness",
        "lastIpcTargets",
        "resolveScreen",
        "pinnedDevices",
        "screenPinKeys",
        "screenPinnedDevices",
        "migrateScreenPins",
        "_screenHasSharedPins",
        "toggleScreenPin",
        "clearScreenPins",
        "screenMatchedDevice",
        "screenAutoTargets",
        "screenBrightnessTargets",
        "sliderDefaultTargets",
        "isLedDevice",
        "isKeyboardBacklight",
        "keyboardBacklightDevices",
        "resolveIpcTargets",
        "isDiscreteLedDevice",
        "supportsExponential",
        "quantizeDeviceBrightness",
        "sliderStep",
        "sliderMaximum",
        "sliderShowStops",
        "toSliderValue",
        "fromSliderValue",
        "stepDeviceBrightness",
        "getPreferredDevices",
        "adjustScreenBrightness",
        "screenTargets",
        "screenShowsOsd",
        "screenLeadDevice",
        "deviceTail",
        "deviceTitle",
        "deviceClassLabel",
        "deviceDetail",
        "brightnessIconName",
        "brightnessLevelIconName"
    ])
        vm.runInContext(functionSource(SERVICE, name), context);
    Object.assign(context, globals);
    return context;
}

function recordingService(ranges) {
    const calls = [];
    const context = service({
        getCurrentDeviceInfoByName: id => ranges[id],
        brightnessMinimum: info => info?.min ?? 1,
        brightnessMaximum: info => info?.max ?? 100,
        setBrightness(value, id, suppressOsd) {
            calls.push([value, id, suppressOsd]);
            context.lastIpcDevice = id;
            context.lastIpcGroup = [];
        }
    });
    return { context, calls };
}

test("a group maps the lead's position onto each member's range and sets the lead last", () => {
    const { context, calls } = recordingService({
        "backlight:a": { min: 1, max: 100 },
        "ddc:i2c-11": { min: 1, max: 100 },
        "ddc:i2c-12": { min: 0, max: 50 }
    });

    context.setGroupBrightness(51, ["ddc:i2c-11", "backlight:a", "ddc:i2c-12"], false);

    assert.deepEqual(calls, [[51, "backlight:a", true], [25, "ddc:i2c-12", true], [51, "ddc:i2c-11", false]]);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "backlight:a", "ddc:i2c-12"]);
});

test("a single or default target is set once and never becomes a group", () => {
    const { context, calls } = recordingService({});

    context.setGroupBrightness(40, [""], false);

    assert.deepEqual(calls, [[40, "", false]]);
    assert.deepEqual(plain(context.lastIpcTargets()), [""]);
});

test("follow-up controls drop the group once another device became the last target", () => {
    const context = service({ lastIpcGroup: ["ddc:i2c-11", "ddc:i2c-12"], lastIpcDevice: "backlight:a" });

    assert.deepEqual(plain(context.lastIpcTargets()), ["backlight:a"]);
});

test("pins read legacy single-device strings and skip unplugged devices", () => {
    const devices = [{ id: "backlight:a" }, { id: "ddc:i2c-11" }];
    const context = service({
        devices,
        CacheData: { brightnessDevicePins: { "eDP-1": "backlight:a", "DP-1": ["ddc:i2c-12", "ddc:i2c-11", "backlight:a"] } }
    });

    assert.deepEqual(plain(context.pinnedDevices("eDP-1")), ["backlight:a"]);
    assert.deepEqual(plain(context.pinnedDevices("DP-1")), ["ddc:i2c-11", "backlight:a"]);
    assert.deepEqual(plain(context.pinnedDevices("")), []);
});

test("each screen targets its own pins and only unpinned screens follow the last target", () => {
    const context = service({
        devices: [{ id: "ddc:i2c-11" }, { id: "ddc:i2c-12" }, { id: "ddc:i2c-13" }, { id: "backlight:a" }],
        SettingsData: { getScreenDisplayName: screen => screen.name, getScreenKeys: screen => [screen?.name, screen?.model].filter(Boolean) },
        CacheData: { brightnessDevicePins: { "DP-1": ["ddc:i2c-11"], "DP-2": ["ddc:i2c-12", "ddc:i2c-13"] } },
        lastIpcDevice: "backlight:a"
    });

    assert.deepEqual(plain(context.screenTargets({ name: "DP-1" })), ["ddc:i2c-11"]);
    assert.equal(context.screenLeadDevice({ name: "DP-1" }), "ddc:i2c-11");
    assert.deepEqual(plain(context.screenTargets({ name: "DP-2" })), ["ddc:i2c-12", "ddc:i2c-13"]);
    assert.equal(context.screenLeadDevice({ name: "DP-2" }), "ddc:i2c-12");
    assert.deepEqual(plain(context.screenTargets({ name: "HDMI-1" })), ["backlight:a"]);
    assert.equal(context.screenLeadDevice({ name: "HDMI-1" }), "backlight:a");
    assert.deepEqual(plain(context.screenTargets(null)), ["backlight:a"]);
});

test("only screens that target the changed device react to it", () => {
    const context = service({
        devices: [{ id: "ddc:i2c-11" }, { id: "ddc:i2c-12" }, { id: "ddc:i2c-13" }],
        SettingsData: { getScreenDisplayName: screen => screen.name, getScreenKeys: screen => [screen?.name, screen?.model].filter(Boolean) },
        CacheData: { brightnessDevicePins: { "DP-1": ["ddc:i2c-11"], "DP-2": ["ddc:i2c-12", "ddc:i2c-13"] } }
    });

    const changed = ["ddc:i2c-11"];
    assert.equal(context.screenShowsOsd({ name: "DP-1" }, changed), true);
    assert.equal(context.screenShowsOsd({ name: "DP-2" }, changed), false);
    assert.equal(context.screenShowsOsd({ name: "HDMI-1" }, changed), true);
    assert.equal(context.screenShowsOsd(null, changed), true);
});

test("pins silence a device that changes on its own but never the keyboard backlight", () => {
    const panel = "backlight:gmux_backlight";
    const touchBar = "backlight:appletb_backlight";
    const keyboard = "leds::white:kbd_backlight";
    const devices = [{ id: panel, class: "backlight" }, { id: touchBar, class: "backlight" }, { id: keyboard, class: "leds" }];
    const context = service({
        devices,
        SettingsData: { getScreenDisplayName: screen => screen.name, getScreenKeys: screen => [screen?.name, screen?.model].filter(Boolean) },
        CacheData: { brightnessDevicePins: { "eDP-1": [panel] } },
        lastIpcDevice: panel
    });
    const screen = { name: "eDP-1" };

    assert.equal(context.screenShowsOsd(screen, [touchBar]), false);
    assert.equal(context.screenShowsOsd(screen, [panel]), true);
    assert.equal(context.screenShowsOsd(screen, [keyboard]), true);
});

test("screenBrightnessTargets resolves pins, internal panel, per-screen software, and unambiguous single external DDC", () => {
    const screens = [{ name: "eDP-1" }, { name: "DP-1" }];
    const context = service({
        Quickshell: { screens },
        devices: [
            { id: "backlight:intel_backlight", class: "backlight" },
            { id: "ddc:i2c-7", class: "ddc" },
            { id: "software:HDMI-A-1", class: "software" }
        ],
        CacheData: { brightnessDevicePins: {} }
    });

    assert.deepEqual(plain(context.screenBrightnessTargets({ name: "eDP-1" })), ["backlight:intel_backlight"]);
    assert.deepEqual(plain(context.screenBrightnessTargets("DP-1")), ["ddc:i2c-7"]);
    assert.deepEqual(plain(context.screenBrightnessTargets("HDMI-A-1")), ["software:HDMI-A-1"]);

    context.CacheData.brightnessDevicePins = { "DP-1": ["ddc:i2c-7", "backlight:intel_backlight"] };
    assert.deepEqual(plain(context.screenBrightnessTargets({ name: "DP-1" })), ["ddc:i2c-7", "backlight:intel_backlight"]);

    // With two external screens and unpinned DDC, avoid guessing the wrong external monitor
    context.CacheData.brightnessDevicePins = {};
    context.Quickshell.screens = [{ name: "eDP-1" }, { name: "DP-1" }, { name: "DP-2" }];
    assert.deepEqual(plain(context.screenBrightnessTargets({ name: "DP-1" })), ["backlight:intel_backlight"]);
});

test("adjustScreenBrightness steps groups, clamps bounds, and skips hardware writes when already at min or max", () => {
    const calls = [];
    const osdSignals = [];
    const sessionSaves = [];
    const context = service({
        Quickshell: { screens: [{ name: "DP-1" }] },
        SessionData: {
            getBrightnessExponential: () => false,
            setLastBrightnessDevice: id => sessionSaves.push(id)
        },
        devices: [
            { id: "ddc:i2c-11", class: "ddc" },
            { id: "ddc:i2c-12", class: "ddc", displayMax: 50 }
        ],
        deviceBrightness: { "ddc:i2c-11": 98, "ddc:i2c-12": 49 },
        CacheData: { brightnessDevicePins: { "DP-1": ["ddc:i2c-11", "ddc:i2c-12"] } },
        setBrightness(value, id, suppressOsd) {
            calls.push([value, id, suppressOsd]);
            context.deviceBrightness[id] = value;
            context.lastIpcDevice = id;
            context.lastIpcGroup = [];
        },
        brightnessChanged(showOsd) {
            osdSignals.push(showOsd);
        }
    });

    assert.equal(context.adjustScreenBrightness({ name: "DP-1" }, 5, 1), true);
    assert.deepEqual(calls, [[50, "ddc:i2c-12", true], [100, "ddc:i2c-11", false]]);
    assert.equal(context.currentDevice, "ddc:i2c-11");
    assert.deepEqual(sessionSaves, []);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "ddc:i2c-12"]);

    // Already at max: no duplicate I2C write, group stays intact, OSD still pings
    calls.length = 0;
    assert.equal(context.adjustScreenBrightness({ name: "DP-1" }, 5, 1), true);
    assert.deepEqual(calls, []);
    assert.deepEqual(osdSignals, [true]);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "ddc:i2c-12"]);

    // Clamp to hardware min (1 for ddc/backlight, never 0) and skip duplicate writes at min
    context.deviceBrightness = { "ddc:i2c-11": 3, "ddc:i2c-12": 2 };
    calls.length = 0;
    osdSignals.length = 0;
    assert.equal(context.adjustScreenBrightness({ name: "DP-1" }, 5, -1), true);
    assert.deepEqual(calls, [[1, "ddc:i2c-12", true], [1, "ddc:i2c-11", false]]);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "ddc:i2c-12"]);

    calls.length = 0;
    assert.equal(context.adjustScreenBrightness({ name: "DP-1" }, 5, -1), true);
    assert.deepEqual(calls, []);
    assert.deepEqual(osdSignals, [true]);
    assert.deepEqual(plain(context.lastIpcTargets()), ["ddc:i2c-11", "ddc:i2c-12"]);
});

test("screenPinnedDevices resolves screen names under displayNameMode model and raw string keys", () => {
    const dp3 = { name: "DP-3", model: "G243FW" };
    const hdmi = { name: "HDMI-A-1", model: "Mi Monitor" };
    const context = service({
        Quickshell: { screens: [dp3, hdmi] },
        SettingsData: {
            getScreenDisplayName: screen => screen?.model || screen?.name || "",
            getScreenKeys: screen => [screen?.name, screen?.model].filter(Boolean)
        },
        devices: [{ id: "software:DP-3", class: "software" }, { id: "software:HDMI-A-1", class: "software" }],
        CacheData: { brightnessDevicePins: { G243FW: ["software:DP-3"], "Mi Monitor": ["software:HDMI-A-1"], "DP-9": ["software:DP-3"] } }
    });

    assert.equal(context.resolveScreen("DP-3"), dp3);
    assert.equal(context.resolveScreen(hdmi), hdmi);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-3")), ["software:DP-3"]);
    assert.deepEqual(plain(context.screenPinnedDevices(hdmi)), ["software:HDMI-A-1"]);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-9")), ["software:DP-3"]);
});

test("screenPinnedDevices resolves legacy Unknown pin keys", () => {
    const screen = { name: "DP-3", model: "Unknown" };
    const context = service({
        Quickshell: { screens: [screen] },
        SettingsData: {
            getScreenDisplayName: () => "G243FW",
            getScreenKeys: () => ["G243FW", "DP-3", "Unknown-0", "Unknown"]
        },
        devices: [{ id: "software:DP-3", class: "software" }],
        CacheData: { brightnessDevicePins: { "Unknown-0": ["software:DP-3"] } }
    });
    assert.deepEqual(plain(context.screenPinnedDevices("DP-3")), ["software:DP-3"]);
});

test("migrateScreenPins merges legacy pins into the canonical key", () => {
    const screen = { name: "DP-3", model: "Unknown" };
    const context = service({
        Quickshell: { screens: [screen] },
        SettingsData: {
            getScreenDisplayName: () => "G243FW",
            getScreenKeys: () => ["G243FW", "DP-3", "Unknown-0", "Unknown"]
        },
        devices: [{ id: "software:DP-3", class: "software" }, { id: "ddc:i2c-11", class: "ddc" }],
        CacheData: {
            brightnessDevicePins: { "Unknown-0": ["software:DP-3"], "G243FW": ["ddc:i2c-11"] },
            set(key, value) {
                this[key] = value;
            }
        }
    });
    assert.equal(context.migrateScreenPins("DP-3"), "G243FW");
    assert.deepEqual(plain(context.CacheData.brightnessDevicePins), { "G243FW": ["ddc:i2c-11", "software:DP-3"] });
    assert.deepEqual(plain(context.screenPinnedDevices("DP-3")), ["ddc:i2c-11", "software:DP-3"]);
});

test("migrateScreenPins keeps bare model keys shared with another screen", () => {
    const screen = { name: "DP-3", model: "Unknown" };
    const context = service({
        Quickshell: { screens: [screen] },
        SettingsData: {
            getScreenDisplayName: () => "G243FW",
            getScreenKeys: () => ["G243FW", "DP-3", "Unknown-0", "Unknown"],
            getScreenMigrationKeys: () => ["Unknown-0"]
        },
        devices: [{ id: "software:DP-3", class: "software" }],
        CacheData: {
            brightnessDevicePins: { "Unknown-0": ["software:DP-3"], "Unknown": ["software:DP-4"] },
            set(key, value) {
                this[key] = value;
            }
        }
    });
    assert.equal(context.migrateScreenPins("DP-3"), "G243FW");
    assert.deepEqual(plain(context.CacheData.brightnessDevicePins), { "Unknown": ["software:DP-4"], "G243FW": ["software:DP-3"] });
});

test("toggleScreenPin seeds shared model pins and unpins one screen", () => {
    const screens = [{ name: "DP-1", model: "Panel", x: 0 }, { name: "DP-2", model: "Panel", x: 1920 }];
    const context = service({
        Quickshell: { screens },
        SettingsData: {
            getScreenDisplayName: screen => screen.name === "DP-1" ? "Panel-0" : "Panel-1",
            getScreenKeys: screen => screen.name === "DP-1" ? ["Panel-0", "DP-1", "Panel"] : ["Panel-1", "DP-2", "Panel"],
            getScreenMigrationKeys: screen => screen.name === "DP-1" ? ["Panel-0", "DP-1"] : ["Panel-1", "DP-2"]
        },
        devices: [{ id: "ddc:a" }, { id: "ddc:b" }],
        CacheData: {
            brightnessDevicePins: { "Panel": ["ddc:a"] },
            set(key, value) {
                this[key] = value;
            }
        }
    });
    assert.deepEqual(plain(context.screenPinnedDevices("DP-1")), ["ddc:a"]);
    context.toggleScreenPin("DP-1", "ddc:a");
    assert.deepEqual(plain(context.CacheData.brightnessDevicePins), { "Panel": ["ddc:a"], "Panel-0": [] });
    assert.deepEqual(plain(context.screenPinnedDevices("DP-1")), []);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-2")), ["ddc:a"]);
    context.toggleScreenPin("DP-1", "ddc:a");
    assert.deepEqual(plain(context.screenPinnedDevices("DP-1")), ["ddc:a"]);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-2")), ["ddc:a"]);
});

test("pinning a device keeps pins read from a shared model key", () => {
    const screens = [{ name: "DP-1", model: "Panel", x: 0 }, { name: "DP-2", model: "Panel", x: 1920 }];
    const context = service({
        Quickshell: { screens },
        SettingsData: {
            getScreenDisplayName: screen => screen.name === "DP-1" ? "Panel-0" : "Panel-1",
            getScreenKeys: screen => screen.name === "DP-1" ? ["Panel-0", "DP-1", "Panel"] : ["Panel-1", "DP-2", "Panel"],
            getScreenMigrationKeys: screen => screen.name === "DP-1" ? ["Panel-0", "DP-1"] : ["Panel-1", "DP-2"]
        },
        devices: [{ id: "ddc:a" }, { id: "ddc:b" }],
        CacheData: {
            brightnessDevicePins: { "Panel": ["ddc:a"] },
            set(key, value) {
                this[key] = value;
            }
        }
    });
    context.toggleScreenPin("DP-1", "ddc:b");
    assert.deepEqual(plain(context.CacheData.brightnessDevicePins["Panel-0"]), ["ddc:b", "ddc:a"]);
    assert.deepEqual(plain(context.CacheData.brightnessDevicePins["Panel"]), ["ddc:a"]);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-1")), ["ddc:b", "ddc:a"]);
});

test("clearScreenPins stops shared fallback without clearing another screen", () => {
    const screens = [{ name: "DP-1", model: "Panel", x: 0 }, { name: "DP-2", model: "Panel", x: 1920 }];
    const context = service({
        Quickshell: { screens },
        SettingsData: {
            getScreenDisplayName: screen => screen.name === "DP-1" ? "Panel-0" : "Panel-1",
            getScreenKeys: screen => screen.name === "DP-1" ? ["Panel-0", "DP-1", "Panel"] : ["Panel-1", "DP-2", "Panel"],
            getScreenMigrationKeys: screen => screen.name === "DP-1" ? ["Panel-0", "DP-1"] : ["Panel-1", "DP-2"]
        },
        devices: [{ id: "ddc:a" }],
        CacheData: {
            brightnessDevicePins: { "Panel": ["ddc:a"] },
            set(key, value) {
                this[key] = value;
            }
        }
    });
    context.clearScreenPins("DP-1");
    assert.deepEqual(plain(context.CacheData.brightnessDevicePins), { "Panel": ["ddc:a"], "Panel-0": [] });
    assert.deepEqual(plain(context.screenPinnedDevices("DP-1")), []);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-2")), ["ddc:a"]);
});

test("sliderDefaultTargets enforces explicit device, legacy fallback, and pins", () => {
    const context = service({
        Quickshell: { screens: [{ name: "DP-3" }, { name: "HDMI-A-1" }] },
        devices: [
            { id: "software:DP-3", class: "software" },
            { id: "software:HDMI-A-1", class: "software" },
            { id: "leds:kbd_backlight", class: "leds" }
        ],
        CacheData: { brightnessDevicePins: {} },
        currentDevice: "software:HDMI-A-1"
    });

    // Screen / Pinned (empty widgetDeviceName) and legacy unmarked widgetDeviceName match each monitor when unpinned
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["software:DP-3"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("HDMI-A-1", "")), ["software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "software:HDMI-A-1")), ["software:DP-3"]);

    // Legacy unmarked widgetDeviceName yields to screen pins; explicit Edit-mode device wins over pins and auto-match
    context.CacheData.brightnessDevicePins = { "DP-3": ["software:DP-3", "software:HDMI-A-1"] };
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight")), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight", false)), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight", true)), ["leds:kbd_backlight"]);

    // Unplugged explicit widgetDeviceName falls back cleanly to pins -> matched -> currentDevice -> default
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "ddc:unplugged", true)), ["software:DP-3", "software:HDMI-A-1"]);

    // Ambiguous 2x external DDC falls back to widgetDeviceName -> currentDevice -> getDefaultDevice()
    context.CacheData.brightnessDevicePins = {};
    context.devices = [
        { id: "ddc:i2c-1", class: "ddc" },
        { id: "ddc:i2c-2", class: "ddc" }
    ];
    context.currentDevice = "ddc:i2c-2";
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "ddc:i2c-1")), ["ddc:i2c-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["ddc:i2c-2"]);
    context.currentDevice = "";
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["ddc:i2c-1"]);

    // Unavailable service/empty devices return empty targets
    context.brightnessAvailable = false;
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "ddc:i2c-1", true)), []);
});

test("state updates refresh devices current and percentage while preserving displayMax cache", () => {
    const context = service();

    context.updateFromBrightnessState({
        devices: [
            { id: "leds:ASUS::KBD_BACKLIGHT", class: "leds", current: 1, currentPercent: 33, max: 3, backend: "sysfs" },
            { id: "ddc:i2c-4", class: "ddc", current: 40, currentPercent: 80, max: 50, backend: "ddc" }
        ]
    });
    assert.equal(context.currentDevice, "ddc:i2c-4");
    assert.equal(context.devices[1].current, 40);
    assert.equal(context.devices[1].percentage, 80);
    assert.equal(context.devices[1].displayMax, 50);

    context.updateFromBrightnessState({
        devices: [
            { id: "leds:ASUS::KBD_BACKLIGHT", class: "leds", current: 2, currentPercent: 67, max: 3, backend: "sysfs" },
            { id: "ddc:i2c-4", class: "ddc", current: 25, currentPercent: 50, max: 100, backend: "ddc" }
        ]
    });
    assert.equal(context.devices[1].current, 25);
    assert.equal(context.devices[1].percentage, 50);
    assert.equal(context.devices[1].displayMax, 50);

    context.updateSingleDevice({ id: "ddc:i2c-4", class: "ddc", current: 45, currentPercent: 90, max: 100, backend: "ddc" });
    assert.equal(context.devices[1].current, 45);
    assert.equal(context.devices[1].percentage, 90);
    assert.equal(context.devices[1].displayMax, 50);
});

test("osdBrightnessExternalEnabled=false suppresses OSD for external backlight updates while preserving DMS-initiated OSD", () => {
    const events = [];
    const context = service({
        devices: [
            { id: "backlight:intel_backlight", class: "backlight", current: 300, percentage: 50, max: 600, backend: "sysfs", displayMax: 100 }
        ],
        deviceBrightness: { "backlight:intel_backlight": 50 },
        brightnessChanged(showOsd, deviceIds) {
            events.push({ showOsd, deviceIds: plain(deviceIds) });
        }
    });
    context.SettingsData.osdBrightnessExternalEnabled = false;

    context.updateSingleDevice({ id: "backlight:intel_backlight", class: "backlight", current: 330, currentPercent: 55, max: 600, backend: "sysfs" });
    assert.equal(context.deviceBrightness["backlight:intel_backlight"], 55);
    assert.deepEqual(events, [{ showOsd: false, deviceIds: ["backlight:intel_backlight"] }]);

    context.updateFromBrightnessState({
        devices: [
            { id: "backlight:intel_backlight", class: "backlight", current: 360, currentPercent: 60, max: 600, backend: "sysfs" }
        ]
    });
    assert.equal(context.deviceBrightness["backlight:intel_backlight"], 60);
    assert.deepEqual(events.at(-1), { showOsd: false, deviceIds: ["backlight:intel_backlight"] });

    context.markDevicePendingOsd("backlight:intel_backlight");
    context.updateSingleDevice({ id: "backlight:intel_backlight", class: "backlight", current: 390, currentPercent: 65, max: 600, backend: "sysfs" });
    assert.deepEqual(events.at(-1), { showOsd: true, deviceIds: ["backlight:intel_backlight"] });
    assert.equal(context.pendingOsdDevices["backlight:intel_backlight"], undefined);

    context.updateSingleDevice({ id: "backlight:intel_backlight", class: "backlight", current: 402, currentPercent: 67, max: 600, backend: "sysfs" });
    assert.deepEqual(events.at(-1), { showOsd: false, deviceIds: ["backlight:intel_backlight"] });

    context.pendingOsdDevices = { "backlight:intel_backlight": Date.now() - 5000 };
    context.updateSingleDevice({ id: "backlight:intel_backlight", class: "backlight", current: 420, currentPercent: 70, max: 600, backend: "sysfs" });
    assert.deepEqual(events.at(-1), { showOsd: false, deviceIds: ["backlight:intel_backlight"] });
    assert.equal(context.pendingOsdDevices["backlight:intel_backlight"], undefined);

    context.markDevicePendingOsd("backlight:intel_backlight");
    context.updateFromBrightnessState({
        devices: [
            { id: "backlight:intel_backlight", class: "backlight", current: 438, currentPercent: 73, max: 600, backend: "sysfs" }
        ]
    });
    assert.deepEqual(events.at(-1), { showOsd: true, deviceIds: ["backlight:intel_backlight"] });
    assert.equal(context.pendingOsdDevices["backlight:intel_backlight"], undefined);
});

test("resolveIpcTargets maps kbd to matching LED backlights only", () => {
    const context = service({
        devices: [
            { id: "backlight:intel_backlight", class: "backlight" },
            { id: "leds:input21::misc", class: "leds" }
        ]
    });

    assert.deepEqual(plain(context.resolveIpcTargets("kbd")), []);
    assert.deepEqual(plain(context.resolveIpcTargets("backlight:intel_backlight")), ["backlight:intel_backlight"]);

    context.devices = [
        { id: "backlight:intel_backlight", class: "backlight" },
        { id: "leds:input21::misc", class: "leds" },
        { id: "leds:ASUS::KBD_BACKLIGHT", class: "leds" },
        { id: "leds:smc::kbd_backlight", class: "leds" }
    ];
    assert.deepEqual(plain(context.resolveIpcTargets("kbd")), ["leds:ASUS::KBD_BACKLIGHT", "leds:smc::kbd_backlight"]);
});

test("stepDeviceBrightness steps discrete LEDs one level per press in both directions", () => {
    const context = service({
        SessionData: { getBrightnessExponential: () => false }
    });

    const cases = [
        { info: { id: "leds:kbd", class: "leds", max: 1 }, step: 5, up: [0, 100], down: [100, 0] },
        { info: { id: "leds:kbd", class: "leds", max: 2 }, step: 5, up: [0, 50, 100], down: [100, 50, 0] },
        { info: { id: "leds:kbd", class: "leds", max: 3 }, step: 10, up: [0, 33, 67, 100], down: [100, 67, 33, 0] }
    ];

    for (const c of cases) {
        let cur = c.up[0];
        for (const want of c.up.slice(1)) {
            cur = context.stepDeviceBrightness(cur, c.step, 1, c.info);
            assert.equal(cur, want, `max=${c.info.max} up`);
        }
        cur = c.down[0];
        for (const want of c.down.slice(1)) {
            cur = context.stepDeviceBrightness(cur, c.step, -1, c.info);
            assert.equal(cur, want, `max=${c.info.max} down`);
        }
    }
    assert.equal(context.stepDeviceBrightness(50, NaN, 1, { id: "leds:kbd", class: "leds", max: 2 }), 50);
    assert.equal(context.stepDeviceBrightness(50, 0, 1, { id: "leds:kbd", class: "leds", max: 2 }), 50);
    assert.equal(context.stepDeviceBrightness(50, 10, 0, { id: "leds:kbd", class: "leds", max: 2 }), 50);
});

test("sliderDefaultTargets ignores keyboard backlight as last currentDevice", () => {
    const context = service({
        Quickshell: { screens: [{ name: "DP-3" }] },
        devices: [
            { id: "ddc:i2c-1", class: "ddc" },
            { id: "ddc:i2c-2", class: "ddc" },
            { id: "leds:tpacpi::kbd_backlight", class: "leds" }
        ],
        CacheData: { brightnessDevicePins: {} },
        currentDevice: "leds:tpacpi::kbd_backlight"
    });

    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["ddc:i2c-1"]);
});

test("discrete LED slider and quantization helpers map exact hardware stops", () => {
    let exp = false;
    const context = service({
        SessionData: { getBrightnessExponential: () => exp }
    });

    const led2 = { id: "leds:dell::kbd_backlight", class: "leds", max: 2 };
    assert.equal(context.sliderStep(led2), 100);
    assert.equal(context.sliderMaximum(led2), 200);
    assert.equal(context.sliderShowStops(led2), true);
    assert.equal(context.quantizeDeviceBrightness(0, led2), 0);
    assert.equal(context.quantizeDeviceBrightness(24, led2), 0);
    assert.equal(context.quantizeDeviceBrightness(25, led2), 50);
    assert.equal(context.quantizeDeviceBrightness(74, led2), 50);
    assert.equal(context.quantizeDeviceBrightness(75, led2), 100);
    assert.equal(context.quantizeDeviceBrightness(100, led2), 100);
    assert.deepEqual([0, 50, 100].map(p => context.toSliderValue(p, led2)), [0, 100, 200]);
    assert.deepEqual([0, 100, 200].map(v => context.fromSliderValue(v, led2)), [0, 50, 100]);

    const led1 = { id: "leds:kbd", class: "leds", max: 1 };
    assert.equal(context.sliderStep(led1), 100);
    assert.equal(context.sliderMaximum(led1), 100);
    assert.equal(context.sliderShowStops(led1), true);
    assert.deepEqual([0, 100].map(p => context.toSliderValue(p, led1)), [0, 100]);
    assert.deepEqual([0, 100].map(v => context.fromSliderValue(v, led1)), [0, 100]);

    const led3 = { id: "leds:asus::kbd_backlight", class: "leds", max: 3 };
    assert.equal(context.sliderStep(led3), 100);
    assert.equal(context.sliderMaximum(led3), 300);
    assert.equal(context.sliderShowStops(led3), true);
    assert.deepEqual([0, 33, 67, 100].map(p => context.toSliderValue(p, led3)), [0, 100, 200, 300]);
    assert.deepEqual([0, 100, 200, 300].map(v => context.fromSliderValue(v, led3)), [0, 33, 67, 100]);

    const led15 = { id: "leds:kbd15", class: "leds", max: 15 };
    assert.equal(context.sliderStep(led15), 10);
    assert.equal(context.sliderMaximum(led15), 150);
    assert.equal(context.sliderShowStops(led15), false);
    assert.equal(context.toSliderValue(20, led15), 30);
    assert.equal(context.fromSliderValue(30, led15), 20);

    const led255 = { id: "leds:kbd255", class: "leds", max: 255 };
    const backlight = { id: "backlight:intel_backlight", class: "backlight", max: 120000 };
    assert.equal(context.quantizeDeviceBrightness(0, backlight), 1);

    exp = true;
    assert.equal(context.supportsExponential(led2), false);
    assert.equal(context.supportsExponential(led255), true);
    assert.equal(context.supportsExponential({ id: "software:eDP-1", class: "software" }), false);
    assert.equal(context.sliderStep(led2), 100);
    assert.equal(context.sliderMaximum(led2), 200);
    assert.equal(context.sliderShowStops(led2), true);
    assert.equal(context.brightnessMinimum(led2), 0);
    assert.equal(context.quantizeDeviceBrightness(25, led2), 50);
    assert.equal(context.brightnessMinimum(led255), 0);
});

test("unpinned screenTargets and screenLeadDevice ignore keyboard backlight lastIpcDevice", () => {
    const context = service({
        Quickshell: { screens: [{ name: "eDP-1" }] },
        devices: [
            { id: "backlight:intel_backlight", class: "backlight" },
            { id: "ddc:i2c-1", class: "ddc" },
            { id: "leds:dell::kbd_backlight", class: "leds", max: 2 }
        ],
        CacheData: { brightnessDevicePins: {} },
        lastIpcDevice: "leds:dell::kbd_backlight"
    });

    assert.deepEqual(plain(context.screenTargets({ name: "eDP-1" })), ["backlight:intel_backlight"]);
    assert.equal(context.screenLeadDevice({ name: "eDP-1" }), "backlight:intel_backlight");

    context.lastIpcDevice = "ddc:i2c-1";
    assert.deepEqual(plain(context.screenTargets({ name: "eDP-1" })), ["ddc:i2c-1"]);
    assert.equal(context.screenLeadDevice({ name: "eDP-1" }), "ddc:i2c-1");
});

test("adjustScreenBrightness steps pinned discrete LEDs by hardware level instead of raw percent", () => {
    const calls = [];
    const context = service({
        Quickshell: { screens: [{ name: "eDP-1" }] },
        SessionData: {
            getBrightnessExponential: () => false,
            setLastBrightnessDevice() {}
        },
        devices: [
            { id: "leds:dell::kbd_backlight", class: "leds", max: 2 },
            { id: "leds:asus::kbd_backlight", class: "leds", max: 3 }
        ],
        deviceBrightness: { "leds:dell::kbd_backlight": 0, "leds:asus::kbd_backlight": 0 },
        CacheData: { brightnessDevicePins: { "eDP-1": ["leds:dell::kbd_backlight"] } },
        setBrightness(value, id, suppressOsd) {
            calls.push([value, id, suppressOsd]);
            context.deviceBrightness[id] = value;
        }
    });

    assert.equal(context.adjustScreenBrightness({ name: "eDP-1" }, 5, 1), true);
    assert.equal(context.adjustScreenBrightness({ name: "eDP-1" }, 5, 1), true);
    assert.equal(context.adjustScreenBrightness({ name: "eDP-1" }, 5, -1), true);
    assert.deepEqual(calls.map(c => c[0]), [50, 100, 50]);

    calls.length = 0;
    context.CacheData.brightnessDevicePins = { "eDP-1": ["leds:asus::kbd_backlight"] };
    assert.equal(context.adjustScreenBrightness({ name: "eDP-1" }, 5, 1), true);
    assert.equal(context.adjustScreenBrightness({ name: "eDP-1" }, 5, 1), true);
    assert.equal(context.adjustScreenBrightness({ name: "eDP-1" }, 5, 1), true);
    assert.deepEqual(calls.map(c => c[0]), [33, 67, 100]);
});

test("setGroupBrightness emits full group atomically, updateSingleDevice preserves pending groups and clears external ones, and screenShowsOsd respects mixed groups", () => {
    const kbdA = { id: "leds:tpacpi::kbd_backlight", class: "leds", max: 2, currentPercent: 0 };
    const kbdB = { id: "leds:asus::kbd_backlight", class: "leds", max: 3, currentPercent: 0 };
    const bl = { id: "backlight:intel_backlight", class: "backlight", max: 100, currentPercent: 50 };
    const ddc = { id: "ddc:i2c-1", class: "ddc", max: 100, currentPercent: 50 };
    const events = [];
    const context = service({
        devices: [kbdA, kbdB, bl, ddc],
        deviceBrightness: { [kbdA.id]: 0, [kbdB.id]: 0, [bl.id]: 50, [ddc.id]: 50 },
        CacheData: { brightnessDevicePins: { "DP-1": [ddc.id] } },
        brightnessChanged(showOsd, ids) {
            events.push({ showOsd, ids: plain(ids), targetsDuringEmit: plain(context.lastIpcTargets()) });
        }
    });

    context.setGroupBrightness(50, [kbdA.id, kbdB.id], false);
    assert.deepEqual(events[0], {
        showOsd: true,
        ids: [kbdA.id, kbdB.id],
        targetsDuringEmit: [kbdA.id, kbdB.id]
    });

    events.length = 0;
    context.setGroupBrightness(50, [bl.id, ddc.id], false);
    context.updateSingleDevice({ id: bl.id, class: "backlight", max: 100, currentPercent: 50 });
    assert.deepEqual(events[0], {
        showOsd: true,
        ids: [bl.id, ddc.id],
        targetsDuringEmit: [bl.id, ddc.id]
    });

    context.updateSingleDevice({ id: bl.id, class: "backlight", max: 100, currentPercent: 65 });
    assert.deepEqual(plain(context.lastIpcTargets()), [bl.id]);

    context.setGroupBrightness(50, [kbdA.id, kbdB.id], false);
    context.updateSingleDevice({ id: bl.id, class: "backlight", max: 100, currentPercent: 70 });
    assert.deepEqual(plain(context.lastIpcTargets()), [bl.id]);

    events.length = 0;
    context.setGroupBrightness(50, [bl.id, ddc.id], false);
    context.setGroupBrightness(50, [kbdA.id, kbdB.id], false);
    events.length = 0;
    context.updateSingleDevice({ id: bl.id, class: "backlight", max: 100, currentPercent: 55 });
    assert.deepEqual(events[0], { showOsd: true, ids: [bl.id], targetsDuringEmit: [bl.id] });
    assert.deepEqual(plain(context.lastIpcTargets()), [bl.id]);

    assert.equal(context.screenShowsOsd({ name: "DP-1" }, [kbdA.id, bl.id]), false);
    assert.equal(context.screenShowsOsd({ name: "DP-1" }, [kbdA.id, kbdB.id]), true);

    context.SettingsData.osdBrightnessExternalEnabled = false;
    events.length = 0;
    context.setGroupBrightness(50, [bl.id, ddc.id], false);
    context.updateSingleDevice({ id: bl.id, class: "backlight", max: 100, currentPercent: 50 });
    assert.deepEqual(events[0], {
        showOsd: true,
        ids: [bl.id, ddc.id],
        targetsDuringEmit: [bl.id, ddc.id]
    });
    context.updateSingleDevice({ id: bl.id, class: "backlight", max: 100, currentPercent: 60 });
    assert.deepEqual(events[1], {
        showOsd: false,
        ids: [bl.id],
        targetsDuringEmit: [bl.id]
    });
    assert.deepEqual(plain(context.lastIpcTargets()), [bl.id]);
});

test("non-kbd LEDs are excluded from display selection and routing while keeping kbd alias narrow and LED-only fallback intact", () => {
    const thinklight = { id: "leds:tpacpi::thinklight", class: "leds", max: 1, currentPercent: 0 };
    const miscLed = { id: "leds:input21::misc", class: "leds", max: 1, currentPercent: 0 };
    const ddc = { id: "ddc:i2c-1", class: "ddc", max: 100, currentPercent: 50 };
    const bl = { id: "backlight:intel_backlight", class: "backlight", max: 100, currentPercent: 50 };

    const initCtx = service({
        Quickshell: { screens: [{ name: "DP-1" }] },
        devices: [],
        SessionData: { lastBrightnessDevice: "", getBrightnessExponential: () => false, setLastBrightnessDevice() {} },
        CacheData: { brightnessDevicePins: {} }
    });
    initCtx.updateFromBrightnessState({ devices: [thinklight, ddc] });
    assert.equal(initCtx.currentDevice, ddc.id);
    assert.equal(initCtx.getDefaultDevice(), ddc.id);

    const routeCtx = service({
        Quickshell: { screens: [{ name: "eDP-1" }, { name: "DP-3" }, { name: "HDMI-1" }] },
        devices: [bl, ddc, thinklight, miscLed],
        CacheData: { brightnessDevicePins: { "DP-1": [ddc.id] } },
        currentDevice: thinklight.id,
        lastIpcDevice: miscLed.id
    });
    assert.deepEqual(plain(routeCtx.sliderDefaultTargets("DP-3", "")), [bl.id]);
    assert.deepEqual(plain(routeCtx.screenTargets({ name: "eDP-1" })), [bl.id]);
    assert.equal(routeCtx.screenLeadDevice({ name: "eDP-1" }), bl.id);
    assert.equal(routeCtx.screenShowsOsd({ name: "DP-1" }, [thinklight.id]), true);

    const ledOnlyCtx = service({
        devices: [thinklight, miscLed],
        CacheData: { brightnessDevicePins: {} }
    });
    assert.equal(ledOnlyCtx.getDefaultDevice(), thinklight.id);
});

test("brightnessLevelIconName maps keyboard backlights across off/low/high while keeping sun levels for displays and misc LEDs", () => {
    const context = service({
        SessionData: { getBrightnessExponential: () => false }
    });

    const kbd2 = { id: "leds:dell::kbd_backlight", class: "leds", max: 2 };
    assert.equal(context.brightnessLevelIconName(kbd2), "backlight_high");
    assert.equal(context.brightnessLevelIconName(kbd2, 0), "backlight_high_off");
    assert.equal(context.brightnessLevelIconName(kbd2, 50), "backlight_low");
    assert.equal(context.brightnessLevelIconName(kbd2, 100), "backlight_high");

    const kbd3 = { id: "leds:tpacpi::kbd_backlight", class: "leds", max: 3 };
    assert.equal(context.brightnessLevelIconName(kbd3, 0), "backlight_high_off");
    assert.equal(context.brightnessLevelIconName(kbd3, 33), "backlight_low");
    assert.equal(context.brightnessLevelIconName(kbd3, 67), "backlight_high");
    assert.equal(context.brightnessLevelIconName(kbd3, 100), "backlight_high");

    const thinklight = { id: "leds:tpacpi::thinklight", class: "leds", max: 1 };
    assert.equal(context.brightnessLevelIconName(thinklight, 0), "brightness_low");
    assert.equal(context.brightnessLevelIconName(thinklight, 100), "brightness_high");
    assert.equal(context.brightnessIconName(thinklight), "lightbulb");

    const bl = { id: "backlight:intel_backlight", class: "backlight", max: 100 };
    assert.equal(context.brightnessLevelIconName(bl), "brightness_medium");
    assert.equal(context.brightnessLevelIconName(bl, 20), "brightness_low");
    assert.equal(context.brightnessLevelIconName(bl, 50), "brightness_medium");
    assert.equal(context.brightnessLevelIconName(bl, 85), "brightness_high");
});
