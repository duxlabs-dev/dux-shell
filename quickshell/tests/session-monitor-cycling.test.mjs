import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const wp = loadScript(new URL("../Common/WallpaperPosition.js", import.meta.url));
const source = readFileSync(new URL("../Common/SessionData.qml", import.meta.url), "utf8");
const setters = ["setMonitorCyclingEnabled", "setMonitorCyclingRandom", "setMonitorCyclingRecursive", "setMonitorCyclingMode", "setMonitorCyclingInterval", "setMonitorCyclingTime", "setMonitorCyclingFolderPath"];
const helpers = [
    "getMonitorCyclingSettings",
    "_findMonitorValue",
    "_screenByName",
    "screenMonitorKeys",
    "screenMonitorIdentifier",
    "targetWallpaperPath",
    "getMonitorWallpaper",
    "writeMonitorWallpaper",
    "getMonitorWallpaperFillMode",
    "setMonitorWallpaperFillMode",
    "getWallpaperPosition",
    "setWallpaperPosition",
    "updateMonitorCyclingSetting"
];

function session(initial, options = {}) {
    const warnings = [];
    let saves = 0;
    const state = {
        screens: options.screens ?? [{ name: "DP-1", model: "LG 27" }, { name: "HDMI-A-1", model: "" }],
        displayNameMode: options.displayNameMode ?? "model"
    };
    const resolvedModels = options.resolvedModels ?? {};
    const getScreenModel = screen => resolvedModels[screen?.name] ?? screen?.model ?? "";
    const getScreenModelIndex = screen => {
        const model = getScreenModel(screen);
        if (!model)
            return -1;
        const matching = state.screens.filter(s => getScreenModel(s) === model);
        return matching.length > 1 ? matching.indexOf(screen) : -1;
    };
    const getScreenDisplayName = options.getScreenDisplayName ?? (screen => {
        const model = getScreenModel(screen);
        if (state.displayNameMode === "model" && model) {
            const idx = getScreenModelIndex(screen);
            return idx >= 0 ? `${model}-${idx}` : model;
        }
        return screen.name;
    });
    const getScreenKeys = options.keysByScreen ? (screen => options.keysByScreen[screen.name] ?? []) : undefined;
    const context = vm.createContext({
        monitorCyclingSettings: initial,
        wallpaperPositions: options.wallpaperPositions ?? {},
        wallpaperPath: options.wallpaperPath ?? "/pics/wall.png",
        monitorWallpapers: options.monitorWallpapers ?? {},
        monitorWallpaperFillModes: options.monitorWallpaperFillModes ?? {},
        perMonitorWallpaper: options.perMonitorWallpaper ?? false,
        WallpaperPosition: wp,
        Quickshell: { get screens() { return state.screens; } },
        SettingsData: {
            wallpaperFillMode: "Fill",
            getScreenModelIndex,
            getScreenModel,
            getScreenDisplayName,
            ...(getScreenKeys ? { getScreenKeys } : {})
        },
        log: { warn: message => warnings.push(message) },
        saveSettings: () => saves++
    });
    const found = [];
    for (const match of source.matchAll(/^    function (\w+)\([^\n]*\)(?:: \w+)? \{\n[\s\S]*?^    \}/gm)) {
        if (!setters.includes(match[1]) && !helpers.includes(match[1]))
            continue;
        found.push(match[1]);
        vm.runInContext(match[0], context);
    }
    assert.deepEqual(found.sort(), [...setters, ...helpers].sort());
    return { state, context, warnings, saved: () => saves };
}

function plain(value) {
    return JSON.parse(JSON.stringify(value));
}

test("a setter writes its field under the display identifier and keeps other screens", () => {
    const { context, saved } = session({ "HDMI-A-1": { enabled: true, interval: 10 } });
    context.setMonitorCyclingInterval("DP-1", 60);
    const result = plain(context.monitorCyclingSettings);
    assert.deepEqual(Object.keys(result).sort(), ["HDMI-A-1", "LG 27"]);
    assert.deepEqual(result["HDMI-A-1"], { enabled: true, interval: 10 });
    assert.deepEqual(result["LG 27"], { enabled: false, random: false, recursive: false, mode: "interval", interval: 60, time: "06:00", folderPath: "" });
    assert.equal(saved(), 1);
});

test("keys stored under the connector name or model are replaced by the identifier", () => {
    const { context } = session({ "DP-1": { enabled: true, mode: "time" }, "LG 27": { interval: 45 }, other: { enabled: true } });
    context.setMonitorCyclingRandom("DP-1", true);
    const result = plain(context.monitorCyclingSettings);
    assert.deepEqual(Object.keys(result).sort(), ["LG 27", "other"]);
    assert.equal(result["LG 27"].random, true);
    assert.deepEqual(result.other, { enabled: true });
});

test("unknown screens warn and change nothing", () => {
    const initial = { "DP-1": { enabled: true } };
    const { context, warnings, saved } = session(initial);
    context.setMonitorCyclingEnabled("DP-9", false);
    assert.equal(context.monitorCyclingSettings, initial);
    assert.equal(warnings.length, 1);
    assert.equal(saved(), 0);
});

test("resolved model keys are found when the display name is the connector", () => {
    const screens = [{ name: "DP-1", model: "Unknown", x: 0, y: 0 }];
    const { context } = session({ "LG 27": { enabled: true, interval: 45 } }, {
        screens,
        resolvedModels: { "DP-1": "LG 27" },
        getScreenDisplayName: screen => screen.name
    });
    assert.deepEqual(plain(context._findMonitorValue(context.monitorCyclingSettings, "DP-1")), { enabled: true, interval: 45 });
});

test("legacy Unknown-N keys are matched and migrated to the current identifier", () => {
    const screens = [{ name: "DP-1", model: "Unknown", x: 0, y: 0 }, { name: "DP-2", model: "Unknown", x: 1920, y: 0 }];
    const options = {
        screens,
        resolvedModels: { "DP-1": "LG 27", "DP-2": "PG32UCDM" },
        getScreenDisplayName: screen => screen.name === "DP-1" ? "LG 27" : "PG32UCDM",
        keysByScreen: {
            "DP-1": ["LG 27", "DP-1", "Unknown-0", "Unknown"],
            "DP-2": ["PG32UCDM", "DP-2", "Unknown-1", "Unknown"]
        }
    };
    const found = session({ "Unknown-1": { enabled: true, interval: 60 } }, options);
    assert.deepEqual(plain(found.context._findMonitorValue(found.context.monitorCyclingSettings, "DP-2")), { enabled: true, interval: 60 });
    const migrated = session({ "Unknown-1": { enabled: true, mode: "time", interval: 45 }, other: { enabled: true } }, options);
    migrated.context.setMonitorCyclingRandom("DP-2", true);
    const result = plain(migrated.context.monitorCyclingSettings);
    assert.deepEqual(Object.keys(result).sort(), ["PG32UCDM", "other"]);
    assert.equal(result.PG32UCDM.random, true);
});

test("duplicate monitor models keep disjoint screenMonitorKeys across DP-1 and DP-2 while preserving primary bare-model fallback", () => {
    const single = session({});
    assert.deepEqual(plain(single.context.screenMonitorKeys("DP-1")), ["LG 27", "DP-1", "LG 27-0"]);

    for (const displayNameMode of ["connector", "model"]) {
        const { context } = session({}, {
            screens: [{ name: "DP-1", model: "LG 27" }, { name: "DP-2", model: "LG 27" }],
            displayNameMode,
            perMonitorWallpaper: true
        });
        const keys1 = plain(context.screenMonitorKeys("DP-1"));
        const keys2 = plain(context.screenMonitorKeys("DP-2"));
        assert.equal(keys2.includes("LG 27"), false);
        assert.equal(keys1.some(k => keys2.includes(k)), false);
        assert.deepEqual(keys1, displayNameMode === "model" ? ["LG 27-0", "DP-1", "LG 27"] : ["DP-1", "LG 27-0", "LG 27"]);
        assert.deepEqual(keys2, displayNameMode === "model" ? ["LG 27-1", "DP-2"] : ["DP-2", "LG 27-1"]);

        const liveOnDp1 = { path: "/pics/wall.png", monitorKeys: keys1, x: 15, y: 35, scale: 1.4 };
        assert.equal(wp.isLiveTarget(liveOnDp1, "/pics/wall.png", keys1, true), true);
        assert.equal(wp.isLiveTarget(liveOnDp1, "/pics/wall.png", keys2, true), false);

        context.setWallpaperPosition("DP-2", "/pics/wall.png", 80, 20, 1.8);
        context.setWallpaperPosition("DP-1", "/pics/wall.png", 10, 40, 1.2);
        assert.deepEqual(plain(context.getWallpaperPosition("DP-1", "/pics/wall.png")), { x: 10, y: 40, scale: 1.2 });
        assert.deepEqual(plain(context.getWallpaperPosition("DP-2", "/pics/wall.png")), { x: 80, y: 20, scale: 1.8 });
    }
});

test("writeMonitorWallpaper, setMonitorWallpaperFillMode, and updateMonitorCyclingSetting purge LG 27-0 across 2->1->2 hotplug without touching LG 27-1", () => {
    const { state, context } = session({}, {
        screens: [{ name: "DP-1", model: "LG 27" }, { name: "DP-2", model: "LG 27" }],
        displayNameMode: "model",
        perMonitorWallpaper: true
    });

    context.monitorWallpapers = context.writeMonitorWallpaper(context.monitorWallpapers, "DP-1", "/pics/dp1_dual.png");
    context.monitorWallpapers = context.writeMonitorWallpaper(context.monitorWallpapers, "DP-2", "/pics/dp2_dual.png");
    context.setMonitorWallpaperFillMode("DP-1", "Fit");
    context.setMonitorWallpaperFillMode("DP-2", "Tile");
    context.setMonitorCyclingInterval("DP-1", 120);
    context.setMonitorCyclingInterval("DP-2", 240);

    state.screens = [{ name: "DP-1", model: "LG 27" }];
    context.monitorWallpapers = context.writeMonitorWallpaper(context.monitorWallpapers, "DP-1", "/pics/dp1_single.png");
    context.setMonitorWallpaperFillMode("DP-1", "Stretch");
    context.setMonitorCyclingInterval("DP-1", 90);

    assert.deepEqual(plain(context.monitorWallpapers), { "LG 27": "/pics/dp1_single.png", "LG 27-1": "/pics/dp2_dual.png" });
    assert.deepEqual(plain(context.monitorWallpaperFillModes), { "LG 27": "Stretch", "LG 27-1": "Tile" });
    assert.deepEqual(Object.keys(plain(context.monitorCyclingSettings)).sort(), ["LG 27", "LG 27-1"]);
    assert.equal(context.monitorCyclingSettings["LG 27"].interval, 90);
    assert.equal(context.monitorCyclingSettings["LG 27-1"].interval, 240);

    state.screens = [{ name: "DP-1", model: "LG 27" }, { name: "DP-2", model: "LG 27" }];
    assert.equal(context.getMonitorWallpaper("DP-1"), "/pics/dp1_single.png");
    assert.equal(context.getMonitorWallpaper("DP-2"), "/pics/dp2_dual.png");
    assert.equal(context.getMonitorWallpaperFillMode("DP-1"), "Stretch");
    assert.equal(context.getMonitorWallpaperFillMode("DP-2"), "Tile");
    assert.equal(context.getMonitorCyclingSettings("DP-1").interval, 90);
    assert.equal(context.getMonitorCyclingSettings("DP-2").interval, 240);

    context.monitorWallpapers = context.writeMonitorWallpaper(context.monitorWallpapers, "DP-2", "/pics/dp2_updated.png");
    context.setMonitorWallpaperFillMode("DP-2", "Pad");
    context.setMonitorCyclingInterval("DP-2", 360);
    assert.equal(context.getMonitorWallpaper("DP-1"), "/pics/dp1_single.png");
    assert.equal(context.getMonitorWallpaperFillMode("DP-1"), "Stretch");
    assert.equal(context.getMonitorCyclingSettings("DP-1").interval, 90);

    context.monitorWallpapers = context.writeMonitorWallpaper(context.monitorWallpapers, "DP-1", "", true);
    assert.deepEqual(plain(context.monitorWallpapers), { "LG 27-1": "/pics/dp2_updated.png" });
    assert.equal(context.getMonitorWallpaper("DP-1"), "/pics/wall.png");
});
