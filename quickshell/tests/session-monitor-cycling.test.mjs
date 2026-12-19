import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Common/SessionData.qml", import.meta.url), "utf8");
const setters = ["setMonitorCyclingEnabled", "setMonitorCyclingRandom", "setMonitorCyclingRecursive", "setMonitorCyclingMode", "setMonitorCyclingInterval", "setMonitorCyclingTime", "setMonitorCyclingFolderPath"];
const helpers = ["getMonitorCyclingSettings", "_findMonitorValue", "_screenByName", "_screenKeys", "updateMonitorCyclingSetting"];

function session(initial, options = {}) {
    const warnings = [];
    let saves = 0;
    const screens = options.screens ?? [{ name: "DP-1", model: "LG 27" }, { name: "HDMI-A-1", model: "" }];
    const resolvedModels = options.resolvedModels ?? {};
    const getScreenModel = screen => resolvedModels[screen?.name] ?? screen?.model ?? "";
    const getScreenDisplayName = options.getScreenDisplayName ?? (screen => getScreenModel(screen) ? getScreenModel(screen) : screen.name);
    const getScreenKeys = screen => {
        const keys = options.keysByScreen?.[screen.name];
        if (keys)
            return keys;
        const fallback = [];
        for (const key of [getScreenDisplayName(screen), getScreenModel(screen), screen?.name, screen?.model]) {
            if (key && !fallback.includes(key))
                fallback.push(key);
        }
        return fallback;
    };
    const context = vm.createContext({
        monitorCyclingSettings: initial,
        Quickshell: { screens },
        SettingsData: { getScreenDisplayName, getScreenModel, getScreenKeys },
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
    return { context, warnings, saved: () => saves };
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
