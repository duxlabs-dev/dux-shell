import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Common/SessionData.qml", import.meta.url), "utf8");

function extractFunction(name) {
    const match = source.match(new RegExp(`^    function ${name}\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!match)
        throw new Error(`${name} not found`);
    return match[0];
}

function session(overrides = {}) {
    let saves = 0;
    const screen = { name: "DP-1", model: "Unknown", resolvedModel: "Panel", x: 0, y: 0 };
    const keys = ["Panel", "DP-1", "Unknown"];
    const context = vm.createContext({
        Quickshell: { screens: [screen] },
        SettingsData: {
            getScreenDisplayName: () => "Panel",
            getScreenKeys: () => keys
        },
        desktopWidgetGridSettings: {},
        lockScreenWidgetGridSettings: {},
        desktopWidgetInstancePositions: {},
        monitorWallpaperFillModes: {},
        lockScreenAutoPositions: {},
        greeterAutoPositions: {},
        saveSettings: () => saves++,
        ...overrides
    });
    for (const name of ["_screenByKey", "_screenByName", "_screenKeys", "_screenMigrationKeys", "screenMonitorKeys", "_mergeScreenEntry", "_replaceScreenEntry", "mergedWidgetPosition", "updateDesktopWidgetInstancePosition", "getWidgetGridSetting", "setWidgetGridSetting", "writeMonitorWallpaper", "setMonitorWallpaperFillMode", "setLockScreenAutoPositions", "setGreeterAutoPositions"])
        vm.runInContext(extractFunction(name), context);
    return { context, screen, saved: () => saves };
}

const plain = value => JSON.parse(JSON.stringify(value));

test("widget position updates migrate legacy keys as a whole before merging", () => {
    const { context, screen, saved } = session({
        desktopWidgetInstancePositions: { widget: { "Unknown": { x: 1, y: 2, width: 300, height: 200 } } }
    });
    context.updateDesktopWidgetInstancePosition("widget", screen, { x: 10 });
    assert.deepEqual(plain(context.desktopWidgetInstancePositions.widget), { Panel: { x: 10, y: 2, width: 300, height: 200 } });
    assert.equal(saved(), 1);
});

test("widget resize keeps the canonical entry instead of adopting the legacy anchor", () => {
    const { context, screen } = session({
        desktopWidgetInstancePositions: { widget: {
            "Panel": { x: 10, y: 20, width: 300, height: 200 },
            "Unknown": { x: 1, y: 2, width: 400, height: 300, anchorX: "end", anchorY: "center" }
        } }
    });
    context.updateDesktopWidgetInstancePosition("widget", screen, { width: 350, height: 250 });
    assert.deepEqual(plain(context.desktopWidgetInstancePositions.widget), { Panel: { x: 10, y: 20, width: 350, height: 250 } });
});

test("widget position migration keeps keys shared with another screen", () => {
    const { context, screen } = session({
        desktopWidgetInstancePositions: { widget: {
            "Panel": { x: 5, y: 6 },
            "Unknown": { x: 1, y: 2 }
        } },
        SettingsData: {
            getScreenDisplayName: () => "Panel",
            getScreenKeys: () => ["Panel", "DP-1", "Unknown"],
            getScreenMigrationKeys: () => []
        }
    });
    context.updateDesktopWidgetInstancePosition("widget", screen, { x: 10 });
    assert.deepEqual(plain(context.desktopWidgetInstancePositions.widget), {
        "Panel": { x: 10, y: 6 },
        "Unknown": { x: 1, y: 2 }
    });
});

test("widget grid settings migrate legacy entries and merge reads and writes on the canonical key", () => {
    const { context, screen, saved } = session({ desktopWidgetGridSettings: { "DP-1": { size: 60 } } });
    assert.equal(context.getWidgetGridSetting(false, screen, "size", 40), 60);
    context.setWidgetGridSetting(false, screen, "enabled", true);
    assert.deepEqual(plain(context.desktopWidgetGridSettings), { Panel: { size: 60, enabled: true } });
    assert.equal(context.getWidgetGridSetting(false, screen, "enabled", false), true);
    assert.equal(saved(), 1);
});

test("wallpaper, fill mode, and auto-position maps migrate legacy keys", () => {
    const { context, screen, saved } = session({
        monitorWallpaperFillModes: { "Unknown": "Fill", other: "Fill" },
        lockScreenAutoPositions: { "Unknown": { old: true }, other: { keep: true } },
        greeterAutoPositions: { "DP-1": { old: true } }
    });
    assert.deepEqual(plain(context.writeMonitorWallpaper({ "Unknown": "old", "DP-1": "old2", other: "keep" }, "DP-1", "/wall")), { Panel: "/wall", other: "keep" });
    context.setMonitorWallpaperFillMode("DP-1", "Stretch");
    assert.deepEqual(plain(context.monitorWallpaperFillModes), { other: "Fill", Panel: "Stretch" });
    context.setLockScreenAutoPositions("Panel", { width: 10, height: 10, positions: { a: { x: 1 } } });
    assert.deepEqual(plain(context.lockScreenAutoPositions), { Panel: { width: 10, height: 10, positions: { a: { x: 1 } } }, other: { keep: true } });
    context.setGreeterAutoPositions("Panel", { width: 20 });
    assert.deepEqual(plain(context.greeterAutoPositions), { Panel: { width: 20 } });
    assert.equal(saved(), 3);
});
