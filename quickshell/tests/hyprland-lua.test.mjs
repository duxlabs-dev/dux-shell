import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const OutputModel = loadScript(new URL("../Common/OutputModel.js", import.meta.url));
const BlurStrength = loadScript(new URL("../Common/BlurStrength.js", import.meta.url));
const SPEC = loadScript(new URL("../Common/settings/SettingsSpec.js", import.meta.url)).SPEC;
const source = readFileSync(new URL("../Services/HyprlandService.qml", import.meta.url), "utf8");
const extract = name => {
    const found = source.match(new RegExp(`^    function ${name}\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in HyprlandService.qml`);
    return found[0];
};

const live = {};
const customTilingLayouts = JSON.parse(`[${source.match(/^    readonly property var customTilingLayouts: \[(.*)\]/m)?.[1] ?? ""}]`);
// Every option is reported as supported unless a test shrinks the set
const scope = vm.createContext({
    OutputModel,
    BlurStrength,
    customTilingLayouts,
    SettingsData: { displayNameMode: "system", hyprlandMasterSize: 55 },
    liveMonitor: name => live[name] ?? null,
    hyprOptionNames: new Proxy({}, { get: (names, key) => key in names ? names[key] : true })
});
for (const fn of ["getOutputIdentifier", "luaQuoted", "forceFlagValue", "buildOutputsLua", "luaString", "luaTable", "hyprSupports", "hyprIntModes", "hyprMode", "blurLines", "decorationLines", "groupbarLines", "bindsLines", "miscLines", "tilingLayoutLines", "customLayoutLua", "hyprTilingLayoutTarget", "hyprScrollMethod", "touchpadNames", "inputLines", "touchpadDeviceLines", "refreshFollowMouse"])
    vm.runInContext(extract(fn), scope);
const withOptions = (names, run) => {
    const previous = scope.hyprOptionNames;
    scope.hyprOptionNames = names;
    try {
        return run();
    } finally {
        scope.hyprOptionNames = previous;
    }
};
// Arrays from the vm realm fail deepStrictEqual against local ones
const decorationLines = (s, rounding) => [...scope.decorationLines(s, rounding)];
const groupbarLines = s => [...scope.groupbarLines(s)];
const inputLines = s => [...scope.inputLines(s)].map(line => line.trim());
const deviceLines = (s, names) => [...scope.touchpadDeviceLines(s, names)];

const settingsFor = prefix => {
    const defaults = Object.fromEntries(Object.keys(SPEC).filter(key => prefix.test(key)).map(key => [key, SPEC[key].def]));
    return overrides => Object.assign({}, defaults, overrides);
};
const layout = settingsFor(/^(hyprland|blurStrength)/);
const input = settingsFor(/^(mouse|touch|keyboard|hyprlandSwallowFocusClick|hyprlandTabletEnabled)/);
const table = (lines, name) => {
    const start = lines.indexOf(`${name} = {`);
    return start < 0 ? null : lines.slice(start + 1, lines.indexOf("},", start)).map(line => line.trim());
};

const fallback = 'hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })';
const saved = OutputModel.parseHyprlandOutputs([
    fallback,
    'hl.monitor({ output = "eDP-1", mode = "2400x1600@120.000", position = "0x0", scale = 1.25, vrr = 0 })',
    'hl.monitor({ output = "DP-1", mode = "preferred", position = "auto", scale = "auto" })',
    'hl.monitor({ output = "DP-2", mode = "preferred", position = "auto-right", scale = "auto" })'
].join("\n"));
const connected = (name, x, y, scale) => ({ name, logical: { x, y, scale, transform: "Normal" }, modes: [], current_mode: -1 });
const monitorLine = (content, name) => content.split("\n").find(line => line.includes(`output = "${name}"`));

test("outputs: the catch-all line is not a monitor and is rewritten verbatim, once, last", () => {
    assert.deepEqual(Object.keys(saved), ["eDP-1", "DP-1", "DP-2"]);
    const content = scope.buildOutputsLua({ "": { name: "", logical: { x: 0, y: 0, scale: 1 } }, "eDP-1": connected("eDP-1", 0, 0, 1.25) }, {}, saved);
    assert.deepEqual(content.split("\n").filter(line => line.includes('output = ""')), [fallback]);
    assert.equal(content.trimEnd().split("\n").at(-1), fallback);
});

test("outputs: auto position and scale survive a rewrite until the written value differs from what Hyprland resolved", () => {
    live["eDP-1"] = { x: 0, y: 0, scale: 1.25 };
    live["DP-1"] = { x: 1920, y: 0, scale: 1.5 };
    const cases = [
        [connected("DP-1", 1920, 0, 1.5 + 1 / 512), 'position = "auto", scale = "auto"'],
        [connected("DP-1", 2000, 0, 1.5), 'position = "2000x0", scale = "auto"'],
        [connected("DP-1", 1920, 0, 2), 'position = "auto", scale = 2']
    ];
    for (const [output, want] of cases) {
        const line = monitorLine(scope.buildOutputsLua({ "eDP-1": connected("eDP-1", 0, 0, 1.25), "DP-1": output }, {}, saved), "DP-1");
        assert.ok(line.includes(want), line);
    }
    const disconnected = monitorLine(scope.buildOutputsLua({ "eDP-1": connected("eDP-1", 0, 0, 1.25), "DP-2": saved["DP-2"] }, {}, saved), "DP-2");
    assert.ok(disconnected.includes('position = "auto-right", scale = "auto"'), disconnected);
});

test("outputs: a monitors.json profile key is written as desc: so Hyprland matches it, settings still resolve by the key, connector and desc: keys pass through", () => {
    live["eDP-1"] = { x: 0, y: 0, scale: 1.25 };
    const profile = (key, make, model, serial) => ({ ...connected(key, 1920, 0, 1.5), make, model, serial, explicitIdentifier: true, configured_mode: "3840x2160@60.000" });
    const outputsData = {
        "Dell Inc. DELL U2720Q": profile("Dell Inc. DELL U2720Q", "Dell Inc.", "DELL U2720Q", "ABC123"),
        "desc:LG Electronics LG ULTRAGEAR": profile("desc:LG Electronics LG ULTRAGEAR", "LG Electronics", "LG ULTRAGEAR", "0x0001"),
        "eDP-1": { ...connected("eDP-1", 0, 0, 1.25), make: "BOE", model: "0x0A1B", explicitIdentifier: true }
    };
    const content = scope.buildOutputsLua(outputsData, { "Dell Inc. DELL U2720Q": { bitdepth: 10 } }, saved);
    const names = content.split("\n").map(line => line.match(/output = "([^"]*)"/)?.[1]).filter(name => name);
    assert.deepEqual(names, ["desc:Dell Inc. DELL U2720Q ABC123", "desc:LG Electronics LG ULTRAGEAR", "eDP-1"]);
    assert.ok(monitorLine(content, "desc:Dell Inc. DELL U2720Q ABC123").includes("bitdepth = 10"), content);

    const twin = name => profile(name, "LG Electronics", "LG TV SSCR2", "0x01010101");
    const twins = scope.buildOutputsLua({ "HDMI-A-1": twin("HDMI-A-1"), "HDMI-A-2": twin("HDMI-A-2") }, { "HDMI-A-2": { disabled: true } }, saved);
    assert.ok(twins.includes('hl.monitor({ output = "HDMI-A-2", disabled = true })'), twins);
    assert.ok(!twins.includes("desc:"), twins);
});

test("outputs: vrr is written only for a chosen mode, so untouched monitors inherit misc:vrr", () => {
    const vrrFile = OutputModel.parseHyprlandOutputs([
        'hl.monitor({ output = "eDP-1", mode = "2400x1600@120.000", position = "0x0", scale = 1.25, vrr = 0 })',
        'hl.monitor({ output = "DP-1", mode = "preferred", position = "2400x0", scale = 1, vrr = 2 })'
    ].join("\n"));
    const supported = name => Object.assign(connected(name, 0, 0, 1), { vrr_supported: true, vrr_enabled: false });
    const vrrOf = (name, settings) => monitorLine(scope.buildOutputsLua({ [name]: supported(name) }, settings, vrrFile), name).match(/vrr = (-?\d+)/)?.[1];
    const cases = [
        ["eDP-1", {}, undefined],
        ["DP-1", {}, "2"],
        ["DP-1", { "DP-1": { vrr: -1 } }, undefined],
        ["eDP-1", { "eDP-1": { vrr: 0 } }, "0"],
        ["eDP-1", { "eDP-1": { vrrFullscreenOnly: true } }, "2"]
    ];
    assert.deepEqual(cases.map(([name, settings]) => vrrOf(name, settings)), cases.map(c => c[2]));
});

test("outputs: written scale snaps to Hyprland's n/120 grid so live float32 scales round-trip unchanged", () => {
    live["eDP-1"] = { x: 0, y: 0, scale: 1.25 };
    live["DP-1"] = { x: 1920, y: 0, scale: 1.3333333730697632 };
    const scaleOf = (name, scale) => monitorLine(scope.buildOutputsLua({ [name]: connected(name, name === "DP-1" ? 1920 : 0, 0, scale) }, {}, saved), name).match(/scale = ([^,}\s]+)/)[1];
    assert.deepEqual([scaleOf("eDP-1", 1.3333333730697632), scaleOf("eDP-1", 1.33), scaleOf("DP-1", 1.3333333730697632)], ["1.333333", "1.333333", '"auto"']);
});

test("layout: a blur variant forces blur on and writes only its own tuning table", () => {
    assert.equal(table(decorationLines(layout({ hyprlandBlurVariant: "kawase", blurStrength: 16 }), 0), "blur"), null);
    const frost = table(decorationLines(layout({ hyprlandBlurVariant: "frost", blurStrength: 16 }), 0), "blur");
    assert.deepEqual(frost, ["enabled = true,", 'variant = "frost",']);
    const aurora = table(decorationLines(layout({ hyprlandBlurVariant: "aurora", blurStrength: 16 }), 0), "blur");
    assert.deepEqual(aurora.slice(0, 2), ["enabled = true,", 'variant = "aurora",']);
    assert.deepEqual(table(aurora, "aurora"), ["intensity = 0.35,", "speed = 1,"]);
    assert.equal(table(aurora, "haze"), null);
});

test("layout: blur strength writes Hyprland's size and passes, default reach gives two passes and skips the stock size", () => {
    assert.deepEqual(table(decorationLines(layout(), 0), "blur"), ["passes = 2,"]);
    assert.equal(table(decorationLines(layout({ blurStrength: 16 }), 0), "blur"), null);
    assert.deepEqual(table(decorationLines(layout({ blurStrength: 112, hyprlandBlurVariant: "frost" }), 0), "blur"), ["passes = 3,", "enabled = true,", 'variant = "frost",']);
});

test("layout: effects the running Hyprland does not know are not written even when enabled", () => {
    const enabled = layout({
        blurStrength: 16,
        hyprlandBlurVariant: "aurora",
        hyprlandGlowEnabled: true,
        hyprlandWobbleEnabled: true,
        hyprlandMotionBlurEnabled: true,
        hyprlandGroupbarBlur: true
    });
    withOptions({ "decoration:glow:enabled": true }, () => {
        assert.deepEqual(decorationLines(enabled, 12).filter(line => line.endsWith("= {")), ["glow = {"]);
        assert.deepEqual(groupbarLines(enabled), []);
    });
});

test("layout: wobble writes spring tuning only off Hyprland's defaults", () => {
    const def = table(decorationLines(layout({ hyprlandWobbleEnabled: true }), 0), "wobble");
    assert.deepEqual(def, ["enabled = true,", "intensity = 0.2,", "stiffness = 200,"]);
    const tuned = layout({ hyprlandWobbleEnabled: true, hyprlandWobbleDamping: 8, hyprlandWobbleMass: 150, hyprlandWobbleMesh: 24 });
    assert.deepEqual(table(decorationLines(tuned, 0), "wobble"), ["enabled = true,", "intensity = 0.2,", "stiffness = 200,", "damping = 8,", "mass = 1.5,", "mesh = 24,"]);
    withOptions({ "decoration:wobble:enabled": true, "decoration:wobble:mass": true }, () => {
        assert.deepEqual(table(decorationLines(tuned, 0), "wobble").filter(line => /damping|mesh/.test(line)), []);
    });
});

const hypr056 = { "scrolling:follow_focus": true, "binds:workspace_back_and_forth": true, "misc:exit_window_retains_fullscreen": true };
const lines057 = s => [...scope.bindsLines(s), ...scope.miscLines(s), ...scope.blurLines(s), ...inputLines(s)].map(line => line.trim());

test("layout: 0.57 options write nothing at Hyprland's defaults and only their own line once changed", () => {
    const defaults = layout(input());
    assert.deepEqual([...scope.bindsLines(defaults), ...scope.miscLines(defaults)], []);
    const cases = [
        [{ hyprlandDragCenterWindow: false }, "drag_center_window = false,"],
        [{ hyprlandWorkspaceBackAndForth: 2 }, "workspace_back_and_forth = 2,"],
        [{ hyprlandExitWindowRetainsFullscreen: 3 }, "exit_window_retains_fullscreen = 3,"],
        [{ hyprlandBellSound: "" }, 'bell_sound = "",'],
        [{ hyprlandBlurProportional: true }, "proportional = true,"],
        [{ hyprlandSwallowFocusClick: true }, "swallow_focus_click = true,"],
        [{ hyprlandTabletEnabled: false }, "enabled = false,"],
        [{ touchscreenMapToOutput: "eDP-1" }, 'output = "eDP-1",'],
        [{ hyprlandBlurVariant: "drops", hyprlandBlurDropsSpeed: 0 }, "speed = 0,"],
        [{ hyprlandBlurVariant: "heat_shimmer", hyprlandBlurHeatShimmerSpeed: 0 }, "speed = 0,"]
    ];
    const base = lines057(defaults);
    for (const [overrides, want] of cases) {
        const s = layout(input(overrides));
        const added = lines057(s).filter(line => !base.includes(line));
        assert.deepEqual(added.filter(line => !/^(variant = |enabled = true,|\w+ = \{$)/.test(line)), [want], want);
        assert.equal(withOptions({}, () => lines057(s)).includes(want), false, want);
    }
    assert.equal(lines057(layout(input({ hyprlandBlurVariant: "drops" }))).some(line => line.startsWith("speed")), false);
});

test("layout: follow focus and the other bools that became modes stay bools before 0.57", () => {
    const previous = scope.SettingsData;
    const s = scope.SettingsData = layout({ hyprlandScrollingFollowFocus: 2, hyprlandWorkspaceBackAndForth: 2, hyprlandExitWindowRetainsFullscreen: 2 });
    const written = () => [scope.tilingLayoutLines("scrolling").at(-1), ...scope.bindsLines(s), ...scope.miscLines(s)];
    try {
        assert.deepEqual(written(), ["follow_focus = 2,", "workspace_back_and_forth = 2,", "exit_window_retains_fullscreen = 2,"]);
        assert.deepEqual(withOptions(hypr056, written), ["follow_focus = true,", "workspace_back_and_forth = true,", "exit_window_retains_fullscreen = true,"]);
        s.hyprlandScrollingFollowFocus = 0;
        assert.equal(withOptions(hypr056, () => scope.tilingLayoutLines("scrolling").at(-1)), "follow_focus = false,");
    } finally {
        scope.SettingsData = previous;
    }
});

test("settings: a stored follow focus bool loads as the matching mode", () => {
    const coerce = SPEC.hyprlandScrollingFollowFocus.coerce;
    assert.deepEqual([true, false, 0, 1, 2, 3, "1"].map(coerce), [1, 0, 0, 1, 2, undefined, undefined]);
});

test("input: turning natural scroll off is written so the template's true cannot shadow it", () => {
    assert.ok(table(inputLines(input({ touchpadNaturalScroll: false })), "touchpad").includes("natural_scroll = false,"));
});

test("input: focus follows mouse writes both on and off, leaves unmanaged modes alone, and skips unsupported options", () => {
    const modeLine = mode => inputLines(input({ focusFollowsMouse: mode })).filter(line => line.startsWith("follow_mouse ="));
    assert.deepEqual(modeLine(1), ["follow_mouse = 1,"]);
    assert.deepEqual(modeLine(0), ["follow_mouse = 0,"]);
    assert.deepEqual(modeLine(-1), []);
    withOptions({}, () => {
        assert.deepEqual(modeLine(1), []);
    });
});

test("input: the live focus mode accepts all Hyprland modes and keeps the last value on failed reads", () => {
    scope.CompositorService = { isHyprland: true };
    scope.log = { warn() {} };
    let callback;
    scope.Proc = { runCommand(id, args, cb) { callback = cb; } };
    for (const mode of [0, 1, 2, 3]) {
        scope.refreshFollowMouse();
        callback(JSON.stringify({ int: mode }), 0);
        assert.equal(scope.followMouseMode, mode);
    }
    for (const [output, status] of [["", 1], ["invalid", 0], ['{"int":4}', 0], ['{"int":"1"}', 0]]) {
        scope.refreshFollowMouse();
        callback(output, status);
        assert.equal(scope.followMouseMode, 3);
    }
    scope.CompositorService.isHyprland = false;
    callback('{"int":1}', 0);
    assert.equal(scope.followMouseMode, 3);
});

test("input: keyboard keys stay out until one is configured, then numlock is explicit and kb_file replaces the xkb names", () => {
    const untouched = inputLines(input({ keyboardTrackLayout: "window" }));
    assert.equal(untouched.some(line => /^(kb_|repeat_|numlock)/.test(line)), false);
    const keyboard = inputLines(input({ keyboardLayouts: "us,de", keyboardOptions: "grp:alt_shift_toggle", keyboardRepeatRate: 40 }));
    assert.deepEqual(keyboard.slice(keyboard.lastIndexOf("},") + 1), [
        'kb_layout = "us,de",',
        'kb_options = "grp:alt_shift_toggle",',
        "repeat_rate = 40,",
        "numlock_by_default = false,"
    ]);
    const file = inputLines(input({ keyboardKeymapFile: "/k.xkb", keyboardLayouts: "us" }));
    assert.ok(file.includes('kb_file = "/k.xkb",'));
    assert.equal(file.some(line => line.startsWith("kb_layout")), false);
});

test("input: click method maps to clickfinger_behavior and default leaves it out", () => {
    const clickfinger = method => table(inputLines(input({ touchpadClickMethod: method })), "touchpad").find(line => line.startsWith("clickfinger_behavior"));
    assert.equal(clickfinger("clickfinger"), "clickfinger_behavior = true,");
    assert.equal(clickfinger("button-areas"), "clickfinger_behavior = false,");
    assert.equal(clickfinger("default"), undefined);
});

test("input: an option the running Hyprland does not know is never written", () => {
    withOptions({ "input:sensitivity": false, "input:touchpad:natural_scroll": true, "input:touchpad:tap-to-click": false }, () => {
        assert.deepEqual(inputLines(input({ mouseAccelSpeed: 0.5, touchpadDragLock: true })), ["touchpad = {", "natural_scroll = true,", "},"]);
        assert.deepEqual(deviceLines(input({ touchpadAccelSpeed: 0.3 }), ["elan-touchpad"]), []);
    });
});

test("input: touchpad speed goes per device and pins its own values against the global mouse ones", () => {
    assert.deepEqual(deviceLines(input({ touchpadAccelSpeed: 0.3 }), ["elan-touchpad"]), ['hl.device({ name = "elan-touchpad", sensitivity = 0.30 })']);
    assert.deepEqual(deviceLines(input({ mouseAccelSpeed: -0.5, mouseAccelProfile: "flat", mouseLeftHanded: true }), ["a-touchpad"]), [
        'hl.device({ name = "a-touchpad", sensitivity = 0.00, accel_profile = "", left_handed = false })'
    ]);
    assert.deepEqual([...scope.touchpadNames({ mice: [{ name: "logitech-mx-master-3" }, { name: "elan0670:00-04f3:3150-touchpad" }, { name: "apple-inc.-magic-trackpad" }] })], ["elan0670:00-04f3:3150-touchpad", "apple-inc.-magic-trackpad"]);
});

const lua = ["lua", "luajit"].find(bin => {
    try {
        execFileSync(bin, ["-v"]);
        return true;
    } catch {
        return false;
    }
}) ?? null;

const luaHarness = `
local registered = {}
local hl = {}
hl.config = function() end
hl.layer_rule = function() end
hl.layout = {
    register = function(name, def) table.insert(registered, { name = name, def = def }) end,
    _G = _G,
}
_G.hl = hl
dofile(arg[1])
local def = registered[1] and registered[1].def or nil
local n = tonumber(arg[2])
if not def or not n then
    print(registered[1] and registered[1].name or "none")
    return
end
local placed = {}
local targets = {}
for i = 1, n do
    targets[i] = { index = i, place = function(self, box) placed[i] = { x = box.x, y = box.y, w = box.w, h = box.h } end }
end
local ctx = { targets = targets, area = { x = 0, y = 0, w = 1000, h = 1000 } }
function ctx:split(area, side, ratio)
    ratio = math.max(0, math.min(1, ratio))
    if side == "left" then
        return { x = area.x, y = area.y, w = area.w * ratio, h = area.h }
    elseif side == "right" then
        return { x = area.x + area.w * (1 - ratio), y = area.y, w = area.w * ratio, h = area.h }
    elseif side == "top" then
        return { x = area.x, y = area.y, w = area.w, h = area.h * ratio }
    end
    return { x = area.x, y = area.y + area.h * (1 - ratio), w = area.w, h = area.h * ratio }
end
def.recalculate(ctx)
for i = 1, n do
    print(string.format("%g %g %g %g", placed[i].x, placed[i].y, placed[i].w, placed[i].h))
end
`;

test("layout: custom tile-family layouts register under lua:dms: names, built-ins never do", function() {
    assert.equal(scope.customLayoutLua("tile").includes('hl.layout.register("dms:tile"'), true);
    assert.equal(scope.customLayoutLua("dwindle"), "");
    assert.equal(scope.customLayoutLua("master"), "");
    assert.deepEqual(["", "dwindle", "master", "scrolling", "monocle"].map(scope.hyprTilingLayoutTarget), ["", "dwindle", "master", "scrolling", "monocle"]);
    assert.deepEqual(["tile", "right_tile", "vertical_tile", "center_tile", "deck"].map(scope.hyprTilingLayoutTarget), [
        "lua:dms:tile",
        "lua:dms:right_tile",
        "lua:dms:vertical_tile",
        "lua:dms:center_tile",
        "lua:dms:deck"
    ]);
});

test("layout: tile-family placements match mango semantics over the master size slider", { skip: !lua }, () => {
    const run = (layoutName, n, masterSize) => {
        const previous = scope.SettingsData.hyprlandMasterSize;
        const dir = mkdtempSync(join(tmpdir(), "dms-lua-layout-"));
        scope.SettingsData.hyprlandMasterSize = masterSize ?? 55;
        try {
            writeFileSync(join(dir, "harness.lua"), luaHarness);
            const file = join(dir, "layout.lua");
            writeFileSync(file, scope.customLayoutLua(layoutName));
            return execFileSync(lua, [join(dir, "harness.lua"), file, String(n)], { encoding: "utf8" }).trim().split("\n").filter(line => line).map(line => {
                const [x, y, w, h] = line.split(" ").map(Number);
                return { x, y, w, h };
            });
        } finally {
            scope.SettingsData.hyprlandMasterSize = previous;
            rmSync(dir, { recursive: true, force: true });
        }
    };
    const assertPlace = (actual, expect) => {
        assert.equal(actual.length, expect.length, JSON.stringify(actual));
        actual.forEach((box, index) => {
            const want = expect[index];
            for (const key of ["x", "y", "w", "h"])
                assert.ok(Math.abs(box[key] - want[key]) < 1e-6, `target ${index + 1} ${key}: got ${box[key]}, want ${want[key]}`);
        });
    };
    const box = (x, y, w, h) => ({ x, y, w, h });
    assertPlace(run("tile", 1), [box(0, 0, 1000, 1000)]);
    assertPlace(run("tile", 3), [box(0, 0, 550, 1000), box(550, 0, 450, 500), box(550, 500, 450, 500)]);
    assertPlace(run("right_tile", 3), [box(450, 0, 550, 1000), box(0, 0, 450, 500), box(0, 500, 450, 500)]);
    assertPlace(run("vertical_tile", 3), [box(0, 0, 1000, 550), box(0, 550, 500, 450), box(500, 550, 500, 450)]);
    assertPlace(run("center_tile", 1), [box(225, 0, 550, 1000)]);
    assertPlace(run("center_tile", 2), [box(225, 0, 550, 1000), box(775, 0, 225, 1000)]);
    assertPlace(run("center_tile", 4), [box(225, 0, 550, 1000), box(775, 0, 225, 500), box(0, 0, 225, 1000), box(775, 500, 225, 500)]);
    assertPlace(run("center_tile", 5), [box(225, 0, 550, 1000), box(0, 0, 225, 500), box(775, 0, 225, 500), box(0, 500, 225, 500), box(775, 500, 225, 500)]);
    assertPlace(run("deck", 3), [box(0, 0, 550, 1000), box(550, 0, 450, 1000), box(550, 0, 450, 1000)]);
    assertPlace(run("deck", 2, 70), [box(0, 0, 700, 1000), box(700, 0, 300, 1000)]);
    assertPlace(run("vertical_tile", 2, 70), [box(0, 0, 1000, 700), box(0, 700, 1000, 300)]);
});
