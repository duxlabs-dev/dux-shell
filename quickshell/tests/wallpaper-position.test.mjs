import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const wp = loadScript(new URL("../Common/WallpaperPosition.js", import.meta.url));
const layoutResolver = loadScript(new URL("../Common/LayoutResolver.js", import.meta.url));
const sessionSource = readFileSync(new URL("../Common/SessionData.qml", import.meta.url), "utf8");
const uiStateSource = readFileSync(new URL("../Common/SettingsUiState.qml", import.meta.url), "utf8");

function extractFn(source, name) {
    const match = source.match(new RegExp(`^    function ${name}\\([^\\n]*\\)(?:: \\w+)? \\{\\n[\\s\\S]*?^    \\}`, "m"));
    assert.ok(match, `Missing function ${name}`);
    return match[0];
}

function createPositionHarness(opts = {}) {
    const state = {
        screens: opts.screens ?? [{ name: "DP-1", model: "LG 27", x: 0, y: 0 }],
        displayNameMode: opts.displayNameMode ?? "model"
    };
    const SettingsData = {
        getScreenModelIndex: screen => layoutResolver.screenModelIndex(screen, state.screens),
        getScreenDisplayName(screen) {
            if (!screen)
                return "";
            if (state.displayNameMode === "model" && screen.model) {
                const idx = this.getScreenModelIndex(screen);
                return idx >= 0 ? `${screen.model}-${idx}` : screen.model;
            }
            return screen.name;
        }
    };
    const SessionData = vm.createContext({
        wallpaperPath: "/pics/wall.png",
        monitorWallpapers: {},
        perMonitorWallpaper: opts.perMonitorWallpaper ?? true,
        wallpaperPositions: {},
        WallpaperPosition: wp,
        SettingsData,
        Quickshell: { get screens() { return state.screens; } },
        saveSettings() {}
    });
    for (const fn of ["_screenByName", "_findMonitorValue", "screenMonitorKeys", "screenMonitorIdentifier", "targetWallpaperPath", "getMonitorWallpaper", "getWallpaperPosition", "setWallpaperPosition", "resetWallpaperPosition"])
        vm.runInContext(extractFn(sessionSource, fn), SessionData);

    const SettingsUiState = vm.createContext({
        SessionData,
        WallpaperPosition: wp,
        liveWallpaperPosition: null,
        wallpaperPositionUndoStack: {}
    });
    for (const fn of ["_wallpaperHistoryKey", "canUndoWallpaperPosition", "commitWallpaperPosition", "undoWallpaperPosition", "resetWallpaperPosition"])
        vm.runInContext(extractFn(uiStateSource, fn), SettingsUiState);

    return { state, SessionData, SettingsUiState };
}

function plain(value) {
    return JSON.parse(JSON.stringify(value));
}

test("clamp and clampScale enforce bounds, non-finite fallback, guards, precision, and isDefault", () => {
    assert.equal(wp.clamp(-25), 0);
    assert.equal(wp.clamp(140), 100);
    assert.equal(wp.clamp(33.37), 33.4);
    assert.equal(wp.clamp(Number.NaN), 50);
    assert.equal(wp.clamp(null), 50);
    assert.equal(wp.clamp(true), 50);
    assert.equal(wp.clamp("   ", 20), 20);
    assert.equal(wp.clamp([], 30), 30);
    assert.equal(wp.clamp({}, 40), 40);
    assert.equal(wp.clamp("24.64"), 24.6);

    assert.equal(wp.clampScale(0.5), 1);
    assert.equal(wp.clampScale(5), 3);
    assert.equal(wp.clampScale(1.456), 1.46);
    assert.equal(wp.clampScale(Number.NaN), 1);
    assert.equal(wp.clampScale(null), 1);
    assert.equal(wp.clampScale(false), 1);
    assert.equal(wp.clampScale("  ", 1.5), 1.5);
    assert.equal(wp.clampScale("2.254"), 2.25);

    assert.equal(wp.isDefault(50, 50), true);
    assert.equal(wp.isDefault(50, 50, 1.0), true);
    assert.equal(wp.isDefault(50, 50, 1.004), true);
    assert.equal(wp.isDefault(50, 50, 1.5), false);
});

test("normalizePath handles QML url objects, localhost, malformed %, literal %XX, trailing POSIX whitespace, and isVectorPath", () => {
    assert.equal(wp.normalizePath({ toString: () => "file://localhost/pics/a%20b%25c.png" }), "/pics/a b%c.png");
    assert.equal(wp.normalizePath("file:///pics/a%20b%ZZc.png"), "/pics/a b%ZZc.png");
    assert.equal(wp.normalizePath("/pics/100%20test.png"), "/pics/100%20test.png");
    assert.equal(wp.normalizePath("file:///pics/100%2520test.png"), "/pics/100%20test.png");
    assert.equal(wp.normalizePath(wp.normalizePath("file:///pics/100%2520test.png")), "/pics/100%20test.png");
    assert.equal(wp.normalizePath("/pics/wall.png "), "/pics/wall.png ");
    assert.equal(wp.normalizePath("/pics/wall.png "), wp.normalizePath("file:///pics/wall.png%20"));
    assert.equal(wp.normalizePath("   "), "");
    assert.equal(wp.normalizePath("  #112233  "), "");
    assert.equal(wp.isVectorPath("file:///pics/art.SVGZ"), true);
    assert.equal(wp.isVectorPath("  file:///pics/art.svg?v=2#frag"), true);
    assert.equal(wp.isVectorPath("/pics/art #1.svg"), true);
    assert.equal(wp.isVectorPath("file:///pics/art%20%231.svg"), true);
    assert.equal(wp.isVectorPath("/pics/art.svg "), false);
    assert.equal(wp.isVectorPath("file:///pics/photo.png?v=1"), false);
});

test("coerceMap strips invalid entries, rejects unsafe prototype keys, and caps at MAX_ENTRIES", () => {
    const oversized = {};
    for (let i = 0; i < wp.MAX_ENTRIES + 15; i++)
        oversized[`/pics/w${i}.png`] = { x: 10, y: 50 };
    oversized["#112233"] = { x: 0, y: 0, scale: 2 };
    oversized["file:///pics/default.png"] = { x: 50, y: 50, scale: 1, monitors: { "DP-1": { x: 50, y: 50, scale: 1 } } };
    oversized["/pics/bad.png"] = "not-an-object";
    oversized["constructor"] = { x: 10, y: 10 };
    oversized["prototype"] = { x: 10, y: 10 };
    oversized["/pics/zoom-only.png"] = { x: 50, y: 50, scale: 1.75 };
    oversized["file:///pics/my%20art.png"] = {
        x: 120,
        y: 22.24,
        monitors: { "LG 27": { x: 0, y: 50, scale: 2.5 }, "DP-2": { x: 50, y: 50 }, "constructor": { x: 10, y: 10 } }
    };
    const withProto = JSON.parse('{"__proto__":{"x":10,"y":10}}');
    const input = Object.assign({}, withProto, oversized);

    const coerced = plain(wp.coerceMap(input));
    const keys = Object.keys(coerced);
    assert.equal(keys.length, wp.MAX_ENTRIES);
    assert.equal(Object.hasOwn(coerced, "__proto__"), false);
    assert.equal(Object.hasOwn(coerced, "constructor"), false);
    assert.equal(Object.hasOwn(coerced, "prototype"), false);
    assert.equal(coerced["/pics/w0.png"], undefined);
    assert.equal(coerced["/pics/w1.png"], undefined);
    assert.equal(coerced["/pics/default.png"], undefined);
    assert.equal(coerced["#112233"], undefined);
    assert.deepEqual(coerced["/pics/zoom-only.png"], { x: 50, y: 50, scale: 1.75 });
    assert.deepEqual(coerced["/pics/my art.png"], {
        x: 100,
        y: 22.2,
        monitors: { "LG 27": { x: 0, y: 50, scale: 2.5 }, "DP-2": { x: 50, y: 50 } }
    });
});

test("update refreshes LRU order, deletes default entries, and isolates per-monitor overrides", () => {
    let map = {};
    for (let i = 0; i < wp.MAX_ENTRIES; i++)
        map = wp.update(map, `/pics/img${i}.png`, 25, 50, "", [], false);

    map = wp.update(map, "/pics/img0.png", 30, 50, "", [], false);
    map = wp.update(map, "/pics/new.png", 80, 50, "", [], false);
    assert.equal(Object.keys(map).length, wp.MAX_ENTRIES);
    assert.ok(map["/pics/img0.png"]);
    assert.equal(map["/pics/img1.png"], undefined);

    let monMap = { "/pics/span.png": { x: 35, y: 50, monitors: { "DP-1": { x: 10, y: 50 } } } };
    monMap = wp.update(monMap, "/pics/span.png", 0, 50, "LG 27", ["DP-1", "LG 27"], true, 1.5);
    assert.deepEqual(plain(monMap["/pics/span.png"]), { x: 35, y: 50, monitors: { "LG 27": { x: 0, y: 50, scale: 1.5 } } });
    assert.deepEqual(plain(wp.resolve(monMap, "/pics/span.png", ["DP-1", "LG 27"], true)), { x: 0, y: 50, scale: 1.5 });

    monMap = wp.update(monMap, "/pics/span.png", 80, 50, "", [], true, 1.5);
    assert.equal(monMap["/pics/span.png"].x, 35);

    monMap = wp.update(monMap, "/pics/span.png", 50, 50, "LG 27", ["DP-1", "LG 27"], true, 1.0);
    assert.deepEqual(plain(monMap["/pics/span.png"]), { x: 35, y: 50, monitors: { "LG 27": { x: 50, y: 50 } } });
    assert.deepEqual(plain(wp.resolve(monMap, "/pics/span.png", ["DP-1", "LG 27"], true)), { x: 50, y: 50, scale: 1 });
    assert.deepEqual(plain(wp.resolve(monMap, "/pics/span.png", ["HDMI-A-1"], true)), { x: 35, y: 50, scale: 1 });
    assert.deepEqual(plain(wp.resolve(monMap, "/pics/span.png", ["DP-1", "LG 27"], false)), { x: 35, y: 50, scale: 1 });

    monMap = wp.update(monMap, "/pics/span.png", 50, 50, "", [], false, 1.0);
    assert.equal(monMap["/pics/span.png"], undefined);

    let inherited = { "/pics/inh.png": { x: 20, y: 50, scale: 1.5, monitors: { "HDMI-A-1": { x: 10, y: 50 } } } };
    const prevLg = wp.resolve(inherited, "/pics/inh.png", ["DP-1", "LG 27"], true);
    let undoStack = wp.pushUndo({}, wp.historyKey("/pics/inh.png", "LG 27", true), prevLg);
    inherited = wp.reset(inherited, "/pics/inh.png", "LG 27", ["DP-1", "LG 27"], true);
    assert.deepEqual(plain(wp.resolve(inherited, "/pics/inh.png", ["DP-1", "LG 27"], true)), { x: 50, y: 50, scale: 1 });
    assert.deepEqual(plain(wp.resolve(inherited, "/pics/inh.png", ["HDMI-A-1"], true)), { x: 10, y: 50, scale: 1 });
    assert.deepEqual(plain(wp.resolve(inherited, "/pics/inh.png", ["HDMI-A-2"], true)), { x: 20, y: 50, scale: 1.5 });
    assert.deepEqual(plain(wp.resolve(inherited, "/pics/inh.png", ["DP-1", "LG 27"], false)), { x: 20, y: 50, scale: 1.5 });
    const poppedLg = wp.popUndo(undoStack, wp.historyKey("/pics/inh.png", "LG 27", true));
    inherited = wp.update(inherited, "/pics/inh.png", poppedLg.state.x, poppedLg.state.y, "LG 27", ["DP-1", "LG 27"], true, poppedLg.state.scale);
    assert.deepEqual(plain(wp.resolve(inherited, "/pics/inh.png", ["DP-1", "LG 27"], true)), { x: 20, y: 50, scale: 1.5 });

    assert.deepEqual(plain(wp.resolve({}, "toString", ["toString"], true)), { x: 50, y: 50, scale: 1 });
});

test("overflowAxis and stageGeometry handle horizontal, vertical, zoomScale, matched aspect, and non-Fill modes", () => {
    assert.equal(wp.overflowAxis(3440, 1440, 1920, 1080), "x");
    assert.equal(wp.overflowAxis(1080, 1920, 1920, 1080), "y");
    assert.equal(wp.overflowAxis(1920, 1080, 1920, 1080), "none");
    assert.equal(wp.overflowAxis(1920, 1080, 1920, 1080, 1.5), "both");
    assert.equal(wp.overflowAxis(0, 1080, 1920, 1080, 2.0), "none");

    const zoomed = wp.stageGeometry(1920, 1080, 1920, 1080, 25, 75, "Fill", 1, 8192, 2.0);
    assert.equal(zoomed.custom, true);
    assert.equal(zoomed.width, 3840);
    assert.equal(zoomed.height, 2160);
    assert.equal(zoomed.x, (1920 - 3840) * 0.25);
    assert.equal(zoomed.y, (1080 - 2160) * 0.75);
    assert.deepEqual([zoomed.sourceWidth, zoomed.sourceHeight], [3840, 2160]);

    const left = wp.stageGeometry(3440, 1440, 1920, 1080, 0, 50, "Fill", 2, 8192);
    assert.equal(left.custom, true);
    assert.equal(left.x, 0);
    assert.equal(left.y, 0);
    assert.equal(left.width, 2580);
    assert.equal(left.height, 1080);
    assert.deepEqual([left.sourceWidth, left.sourceHeight], [5160, 2160]);

    const right = wp.stageGeometry(3440, 1440, 1920, 1080, 100, 50, "Fill", 1, 8192);
    assert.equal(right.x, 1920 - 2580);

    const capped = wp.stageGeometry(3440, 1440, 1920, 1080, 50, 50, "Fill", 2, 4096);
    assert.equal(capped.sourceWidth, 4096);
    assert.equal(capped.sourceHeight, Math.round(2160 * (4096 / 5160)));

    const fit = wp.stageGeometry(3440, 1440, 1920, 1080, 10, 90, "Fit", 1, 8192);
    assert.equal(fit.custom, false);
    assert.deepEqual([fit.x, fit.y, fit.width, fit.height], [0, 0, 1920, 1080]);

    const unmapped = wp.stageGeometry(0, 0, 0, 0, 50, 50, "Fill", 1, 8192);
    assert.equal(unmapped.custom, false);
    assert.deepEqual([unmapped.sourceWidth, unmapped.sourceHeight], [1920, 1080]);

    const pass2 = wp.stageGeometry(1024, 429, 1920, 1080, 50, 50, "Fill", 1, 8192);
    assert.equal(pass2.custom, true);
    assert.ok(pass2.sourceWidth > 1920);
});

test("dimension cache normalizes paths, rejects same-aspect thumbnails, updates different-aspect overwrites, rejects unsafe keys, and evicts oldest", () => {
    wp.clearDimensionsCache();
    assert.equal(wp.cachedDimensions("toString"), null);
    assert.equal(wp.cacheDimensions("", 100, 100), false);
    assert.equal(wp.cacheDimensions("__proto__", 100, 100), false);
    assert.equal(wp.cacheDimensions("/pics/zero.png", 0, 100), false);

    assert.equal(wp.cacheDimensions("file:///pics/wide%201.png", 1920, 804), true);
    assert.deepEqual(plain(wp.cachedDimensions("/pics/wide 1.png")), { width: 1920, height: 804 });
    assert.equal(wp.cacheDimensions("/pics/wide 1.png", 400, 168), false);
    assert.equal(wp.cacheDimensions("/pics/wide 1.png", 3440, 1440), true);
    assert.deepEqual(plain(wp.cachedDimensions("/pics/wide 1.png")), { width: 3440, height: 1440 });

    assert.equal(wp.cacheDimensions("/pics/overwrite.png", 3840, 2160), true);
    assert.equal(wp.cacheDimensions("/pics/overwrite.png", 1920, 1080), false);
    assert.deepEqual(plain(wp.cachedDimensions("/pics/overwrite.png")), { width: 3840, height: 2160 });
    assert.equal(wp.cacheDimensions("/pics/overwrite.png", 1080, 1920), true);
    assert.deepEqual(plain(wp.cachedDimensions("/pics/overwrite.png")), { width: 1080, height: 1920 });

    wp.clearDimensionsCache();
    for (let i = 0; i < wp.MAX_DIMS_ENTRIES; i++)
        assert.equal(wp.cacheDimensions(`/pics/d${i}.png`, 1000, 500), true);
    assert.equal(wp.cacheDimensions("/pics/d0.png", 2000, 1000), true);
    assert.equal(wp.cacheDimensions("/pics/d_extra.png", 1000, 500), true);
    assert.ok(wp.cachedDimensions("/pics/d0.png"));
    assert.equal(wp.cachedDimensions("/pics/d1.png"), null);
});

test("dragDelta pans naturally, clamps bounds, ignores zero overflow, and snaps near center", () => {
    assert.equal(wp.dragDelta(50, 25, 300, 200, 0), 25);
    assert.equal(wp.dragDelta(50, -50, 300, 200, 0), 100);
    assert.equal(wp.dragDelta(10, 80, 300, 200, 0), 0);
    assert.equal(wp.dragDelta(90, -80, 300, 200, 0), 100);
    assert.equal(wp.dragDelta(35, 50, 200, 200, 1.5), 35);
    assert.equal(wp.dragDelta(49, -2, 300, 200, 1.5), 50);
    assert.equal(wp.dragDelta(45, -2, 300, 200, 1.5), 47);
    assert.equal(wp.dragDelta(50, -4, 270, 200, 1.5, 5), 50);
    assert.equal(wp.dragDelta(50, -6, 270, 200, 1.5, 5), 58.6);
    assert.equal(wp.dragDelta(50, -2, 220, 200, 1.5, 5), 60);
});

test("resolveWithLive and isLiveTarget match path and monitor keys cleanly", () => {
    const map = { "/pics/pan.png": { x: 20, y: 40, scale: 1.2 } };
    const liveGlobal = { path: "/pics/pan.png", monitorKeys: [], x: 12, y: 34, scale: 1.8 };
    assert.equal(wp.isLiveTarget(liveGlobal, "file:///pics/pan.png", ["DP-1"], false), true);
    assert.equal(wp.isLiveTarget(liveGlobal, "/pics/other.png", ["DP-1"], false), false);
    assert.deepEqual(plain(wp.resolveWithLive(map, liveGlobal, "/pics/pan.png", ["DP-1"], false)), { x: 12, y: 34, scale: 1.8 });
    assert.deepEqual(plain(wp.resolveWithLive(map, liveGlobal, "/pics/other.png", ["DP-1"], false)), { x: 50, y: 50, scale: 1 });

    const liveMon = { path: "/pics/pan.png", monitorKeys: ["DP-1", "LG 27"], x: 0, y: 50, scale: 2.2 };
    assert.equal(wp.isLiveTarget(liveMon, "/pics/pan.png", ["LG 27"], true), true);
    assert.equal(wp.isLiveTarget(liveMon, "/pics/pan.png", ["HDMI-A-1"], true), false);
    assert.deepEqual(plain(wp.resolveWithLive(map, liveMon, "/pics/pan.png", ["HDMI-A-1"], true)), { x: 20, y: 40, scale: 1.2 });
});

test("sameState, historyKey, pushUndo, and popUndo enforce step limit, key cap, and safety guards", () => {
    assert.equal(wp.sameState({ x: 50, y: 50, scale: 1 }, { x: 50.02, y: 49.98, scale: 1.002 }), true);
    assert.equal(wp.sameState({ x: 50, y: 50, scale: 1 }, { x: 51, y: 50, scale: 1 }), false);
    assert.equal(wp.historyKey("file:///pics/a%20b.png", "LG 27", true), "LG 27::/pics/a b.png");
    assert.equal(wp.historyKey("file:///pics/a%20b.png", "", true), "");
    assert.equal(wp.historyKey("__proto__", "", false), "");

    let stack = {};
    const k = wp.historyKey("/pics/a.png", "", false);
    assert.equal(wp.hasUndo(stack, k), false);

    stack = wp.pushUndo(stack, "__proto__", { x: 10, y: 10, scale: 1 });
    assert.equal(Object.keys(stack).length, 0);

    stack = wp.pushUndo(stack, k, { x: 50, y: 50, scale: 1 });
    stack = wp.pushUndo(stack, k, { x: 50, y: 50, scale: 1 });
    assert.equal(stack[k].length, 1);

    const beforeCap = stack;
    for (let i = 1; i <= wp.MAX_UNDO_STEPS + 5; i++)
        stack = wp.pushUndo(stack, k, { x: i, y: 50, scale: 1 });
    assert.equal(beforeCap[k].length, 1);
    assert.equal(stack[k].length, wp.MAX_UNDO_STEPS);

    const pop1 = wp.popUndo(stack, k);
    assert.deepEqual(plain(pop1.state), { x: wp.MAX_UNDO_STEPS + 5, y: 50, scale: 1 });
    assert.equal(pop1.stack[k].length, wp.MAX_UNDO_STEPS - 1);

    let multi = {};
    for (let i = 0; i < wp.MAX_UNDO_KEYS; i++)
        multi = wp.pushUndo(multi, `/pics/u${i}.png`, { x: 10, y: 50, scale: 1 });
    multi = wp.pushUndo(multi, "/pics/u0.png", { x: 20, y: 50, scale: 1 });
    multi = wp.pushUndo(multi, "/pics/u_extra.png", { x: 30, y: 50, scale: 1 });
    assert.equal(Object.keys(multi).length, wp.MAX_UNDO_KEYS);
    assert.ok(wp.hasUndo(multi, "/pics/u0.png"));
    assert.equal(wp.hasUndo(multi, "/pics/u1.png"), false);

    const emptyPop = wp.popUndo({}, k);
    assert.equal(emptyPop.state, null);
    assert.equal(wp.hasUndo({}, "toString"), false);
    assert.equal(wp.popUndo({}, "toString").state, null);
});

test("identical-model 1->2->1 hotplug preserves primary position and displayNameMode toggles retain undo history", () => {
    const h = createPositionHarness({
        screens: [{ name: "DP-1", model: "LG 27", x: 0, y: 0 }],
        displayNameMode: "model",
        perMonitorWallpaper: true
    });

    h.SettingsUiState.commitWallpaperPosition("DP-1", "/pics/wall.png", 22, 44, 1.6);
    assert.deepEqual(plain(h.SessionData.getWallpaperPosition("DP-1", "/pics/wall.png")), { x: 22, y: 44, scale: 1.6 });

    h.state.screens = [
        { name: "DP-1", model: "LG 27", x: 0, y: 0 },
        { name: "DP-2", model: "LG 27", x: 1920, y: 0 }
    ];
    assert.deepEqual(plain(h.SessionData.getWallpaperPosition("DP-1", "/pics/wall.png")), { x: 22, y: 44, scale: 1.6 });
    assert.deepEqual(plain(h.SessionData.getWallpaperPosition("DP-2", "/pics/wall.png")), { x: 50, y: 50, scale: 1 });

    h.SettingsUiState.commitWallpaperPosition("DP-2", "/pics/wall.png", 80, 20, 1.8);
    h.SettingsUiState.commitWallpaperPosition("DP-1", "/pics/wall.png", 77, 88, 2.4);
    assert.deepEqual(plain(h.SessionData.getWallpaperPosition("DP-1", "/pics/wall.png")), { x: 77, y: 88, scale: 2.4 });
    assert.deepEqual(plain(h.SessionData.getWallpaperPosition("DP-2", "/pics/wall.png")), { x: 80, y: 20, scale: 1.8 });

    h.state.screens = [{ name: "DP-1", model: "LG 27", x: 0, y: 0 }];
    assert.deepEqual(plain(h.SessionData.getWallpaperPosition("DP-1", "/pics/wall.png")), { x: 77, y: 88, scale: 2.4 });

    assert.equal(h.SettingsUiState.canUndoWallpaperPosition("DP-1", "/pics/wall.png"), true);
    h.state.displayNameMode = "system";
    assert.equal(h.SettingsUiState.canUndoWallpaperPosition("DP-1", "/pics/wall.png"), true);
    h.SettingsUiState.undoWallpaperPosition("DP-1", "/pics/wall.png");
    assert.deepEqual(plain(h.SessionData.getWallpaperPosition("DP-1", "/pics/wall.png")), { x: 22, y: 44, scale: 1.6 });
});
