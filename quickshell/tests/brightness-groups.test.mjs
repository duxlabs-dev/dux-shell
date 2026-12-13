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
        Quickshell: { screens: [] },
        CompositorService: { getFocusedScreen: () => null },
        SettingsData: { getScreenDisplayName: screen => screen?.name ?? "" },
        SessionData: {
            getBrightnessExponential: () => false,
            setLastBrightnessDevice() {}
        },
        CacheData: { brightnessDevicePins: {} },
        devices: [],
        deviceBrightness: {},
        brightnessAvailable: true,
        suppressOsd: false,
        currentDevice: "",
        lastIpcGroup: [],
        lastIpcDevice: "",
        deviceSwitched() {},
        brightnessChanged() {}
    });
    context.root = context;
    for (const name of [
        "getDeviceBrightness",
        "getCurrentDeviceInfoByName",
        "brightnessMinimum",
        "brightnessMaximum",
        "setCurrentDevice",
        "internalPanelActive",
        "isInternalPanelName",
        "internalPanelDevice",
        "getDefaultDevice",
        "setGroupBrightness",
        "lastIpcTargets",
        "resolveScreen",
        "pinnedDevices",
        "screenPinnedDevices",
        "screenMatchedDevice",
        "screenAutoTargets",
        "screenBrightnessTargets",
        "sliderDefaultTargets",
        "sliderBrightnessTargets",
        "getPreferredDevices",
        "adjustScreenBrightness",
        "screenTargets",
        "screenShowsOsd",
        "screenLeadDevice"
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
        SettingsData: { getScreenDisplayName: screen => screen.name },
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
        SettingsData: { getScreenDisplayName: screen => screen.name },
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
        SettingsData: { getScreenDisplayName: screen => screen.name },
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

test("screenMatchedDevice matches unambiguous screens and returns empty when ambiguous", () => {
    const context = service({
        Quickshell: { screens: [{ name: "eDP-1" }, { name: "DP-1" }, { name: "HDMI-A-1" }] },
        devices: [
            { id: "backlight:intel_backlight", class: "backlight" },
            { id: "ddc:i2c-7", class: "ddc" },
            { id: "software:HDMI-A-1", class: "software" }
        ]
    });

    assert.equal(context.screenMatchedDevice({ name: "eDP-1" }), "backlight:intel_backlight");
    assert.equal(context.screenMatchedDevice("HDMI-A-1"), "software:HDMI-A-1");
    assert.equal(context.screenMatchedDevice(""), "");
    assert.equal(context.screenMatchedDevice(null), "");

    // Multiple external screens + one DDC -> ambiguous
    assert.equal(context.screenMatchedDevice("DP-1"), "");

    // Single external screen + single DDC -> unambiguous
    context.Quickshell.screens = [{ name: "eDP-1" }, { name: "DP-1" }];
    assert.equal(context.screenMatchedDevice("DP-1"), "ddc:i2c-7");
});

test("screenPinnedDevices resolves screen names under displayNameMode model and raw string keys", () => {
    const dp3 = { name: "DP-3", model: "G243FW" };
    const hdmi = { name: "HDMI-A-1", model: "Mi Monitor" };
    const context = service({
        Quickshell: { screens: [dp3, hdmi] },
        SettingsData: { getScreenDisplayName: screen => screen?.model || screen?.name || "" },
        devices: [{ id: "software:DP-3", class: "software" }, { id: "software:HDMI-A-1", class: "software" }],
        CacheData: { brightnessDevicePins: { G243FW: ["software:DP-3"], "Mi Monitor": ["software:HDMI-A-1"], "DP-9": ["software:DP-3"] } }
    });

    assert.equal(context.resolveScreen("DP-3"), dp3);
    assert.equal(context.resolveScreen(hdmi), hdmi);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-3")), ["software:DP-3"]);
    assert.deepEqual(plain(context.screenPinnedDevices(hdmi)), ["software:HDMI-A-1"]);
    assert.deepEqual(plain(context.screenPinnedDevices("DP-9")), ["software:DP-3"]);
});

test("sliderBrightnessTargets and sliderDefaultTargets enforce explicit device, legacy fallback, pins, and overrides", () => {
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
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "", "")), ["software:DP-3"]);
    assert.deepEqual(plain(context.sliderBrightnessTargets("HDMI-A-1", "", "")), ["software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "software:HDMI-A-1", "")), ["software:DP-3"]);

    // Legacy unmarked widgetDeviceName yields to screen pins; temporary sessionOverride overrides pins without mutating them
    context.CacheData.brightnessDevicePins = { "DP-3": ["software:DP-3", "software:HDMI-A-1"] };
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "")), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight")), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight", false)), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "", "leds:kbd_backlight")), ["leds:kbd_backlight"]);
    assert.deepEqual(plain(context.CacheData.brightnessDevicePins), { "DP-3": ["software:DP-3", "software:HDMI-A-1"] });
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "", "")), ["software:DP-3", "software:HDMI-A-1"]);

    // Explicit Edit-mode device wins over pins and auto-match; temporary override still beats it and restores on clear
    assert.deepEqual(plain(context.sliderDefaultTargets("DP-3", "leds:kbd_backlight", true)), ["leds:kbd_backlight"]);
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "leds:kbd_backlight", "", true)), ["leds:kbd_backlight"]);
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "leds:kbd_backlight", "software:HDMI-A-1", true)), ["software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "leds:kbd_backlight", "", true)), ["leds:kbd_backlight"]);

    // Unplugged explicit widgetDeviceName or sessionOverride falls back cleanly to pins -> matched -> currentDevice -> default
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "ddc:unplugged", "", true)), ["software:DP-3", "software:HDMI-A-1"]);
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "ddc:unplugged", "ddc:missing", false)), ["software:DP-3", "software:HDMI-A-1"]);

    // Ambiguous 2x external DDC falls back to widgetDeviceName -> currentDevice -> getDefaultDevice()
    context.CacheData.brightnessDevicePins = {};
    context.devices = [
        { id: "ddc:i2c-1", class: "ddc" },
        { id: "ddc:i2c-2", class: "ddc" }
    ];
    context.currentDevice = "ddc:i2c-2";
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "ddc:i2c-1", "")), ["ddc:i2c-1"]);
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "", "")), ["ddc:i2c-2"]);
    context.currentDevice = "";
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "", "")), ["ddc:i2c-1"]);

    // Unavailable service/empty devices return empty targets
    context.brightnessAvailable = false;
    assert.deepEqual(plain(context.sliderBrightnessTargets("DP-3", "ddc:i2c-1", "ddc:i2c-2", true)), []);
});

test("sections.normalizedSection resolves bare IPC section IDs, replaced instances, and fallbacks", () => {
    const sections = loadScript(new URL("../Modules/ControlCenter/utils/sections.js", import.meta.url));
    assert.equal(typeof sections.normalizedSection, "function");

    sections.SettingsData = { controlCenterWidgets: [{ id: "brightnessSlider" }] };
    assert.equal(sections.normalizedSection("brightnessSlider"), "brightnessSlider_default");
    assert.equal(sections.normalizedSection("brightnessSlider_default"), "brightnessSlider_default");

    sections.SettingsData = { controlCenterWidgets: [{ id: "brightnessSlider", instanceId: "abc" }] };
    assert.equal(sections.normalizedSection("brightnessSlider"), "brightnessSlider_abc");
    assert.equal(sections.normalizedSection("brightnessSlider_abc"), "brightnessSlider_abc");

    sections.SettingsData = { controlCenterWidgets: [] };
    assert.equal(sections.normalizedSection("brightnessSlider"), "brightnessSlider_default");
    assert.equal(sections.normalizedSection("diskUsage"), "diskUsage_default");
    assert.equal(sections.normalizedSection("wifi"), "wifi");
    assert.equal(sections.normalizedSection(""), "");
});

test("getPreferredDevices follows CompositorService focused screen and falls back when null", () => {
    let focused = { name: "HDMI-A-1" };
    const context = service({
        Quickshell: { screens: [{ name: "DP-3" }, { name: "HDMI-A-1" }] },
        CompositorService: { getFocusedScreen: () => focused },
        devices: [
            { id: "software:DP-3", class: "software" },
            { id: "software:HDMI-A-1", class: "software" }
        ]
    });

    assert.deepEqual(plain(context.getPreferredDevices()), ["software:HDMI-A-1"]);
    focused = { name: "DP-3" };
    assert.deepEqual(plain(context.getPreferredDevices()), ["software:DP-3"]);
    focused = null;
    assert.deepEqual(plain(context.getPreferredDevices()), ["software:DP-3"]);
});
