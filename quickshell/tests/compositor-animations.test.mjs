import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const Anim = loadScript(new URL("../Common/CompositorAnimations.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));
const embedded = name => readFileSync(new URL(`../../core/internal/config/embedded/${name}`, import.meta.url), "utf8");

test("the shell's default animations match the files core deploys", () => {
    const Spec = loadScript(new URL("../Common/settings/SettingsSpec.js", import.meta.url));
    const defaults = {};
    for (const key of ["compositorAnimationPreset", "compositorAnimationSlowdown", "compositorAnimationOverrides"])
        defaults[key] = Spec.SPEC[key].def;
    const files = { niri: "niri-animations.kdl", hyprland: "hypr-animations.lua", mango: "mango-animations.conf" };
    for (const [compositor, name] of Object.entries(files)) {
        const core = embedded(name);
        assert.equal(Anim.generate(compositor, defaults), core, compositor);
        assert.equal(Anim.generate(compositor, {}), core, compositor);
        assert.equal(Anim.generate(compositor, { compositorAnimationPreset: "bogus" }), core, compositor);
    }
});

test("the fragment overrides an earlier global switch and the gradient loops", () => {
    for (const preset of Anim.PRESETS) {
        assert.ok(Anim.generate("niri", { compositorAnimationPreset: preset }).includes("animations {\n    on\n    slowdown 1.0\n"), preset);

        const hypr = Anim.generate("hyprland", { compositorAnimationPreset: preset, compositorAnimationSlowdown: 3.0 });
        assert.ok(hypr.includes("\nhl.config({ animations = { enabled = true } })\n"), preset);
        assert.ok(hypr.endsWith(`hl.animation({ leaf = "borderangle", enabled = false })
local minor = tonumber(hl.version():match("^0%.(%d+)"))
if not minor or minor >= 56 then
    hl.animation({ leaf = "shadowangle", enabled = false })
    hl.animation({ leaf = "glowangle", enabled = false })
end
`), preset);
    }
});

test("overrides are per group on top of the preset's representative values", () => {
    const base = plain(Anim.effective("hyprland", "stock", {}));
    assert.deepEqual(base.workspace, { duration: 190, bounce: 0, overridden: false });

    const before = {};
    const after = Anim.setOverride("niri", "material", before, "movement", "bounce", 35);
    assert.notEqual(after, before);
    assert.deepEqual(before, {});
    assert.deepEqual(plain(after), { movement: { duration: 500, bounce: 35 } });
    assert.deepEqual(plain(Anim.effective("niri", "material", after).movement), { duration: 500, bounce: 35, overridden: true });
    assert.deepEqual(plain(Anim.effective("niri", "dms", { open: { duration: 5000 } }).open), { duration: 1000, bounce: 0, overridden: true });

    assert.equal(Anim.isCustom("niri", after), true);
    assert.equal(Anim.isCustom("niri", Anim.clearOverride(after, "movement")), false);
    assert.equal(Anim.isCustom("mango", { popups: { duration: 300, bounce: 10 } }), false);
    assert.equal(Anim.isCustom("niri", { popups: { duration: 300, bounce: 10 } }), true);
});

test("group durations never leave the slider range", () => {
    const durations = (compositor, settings) => Anim.generate(compositor, settings).split("\n")
        .map(line => compositor === "mango" ? line.match(/^animation_duration_(?!focus)\w+=(\d+)$/)?.[1] : line.match(/speed = ([\d.]+)/)?.[1] * 100)
        .filter(v => v !== undefined && !Number.isNaN(Number(v))).map(Number);
    for (const compositor of ["hyprland", "mango"]) {
        for (const preset of Anim.PRESETS) {
            for (const duration of [Anim.DURATION_MIN, Anim.DURATION_MAX]) {
                const overrides = {};
                for (const group of Anim.groups(compositor))
                    overrides[group] = { duration: duration, bounce: 0 };
                for (const ms of durations(compositor, { compositorAnimationPreset: preset, compositorAnimationOverrides: overrides }))
                    assert.ok(ms >= Anim.DURATION_MIN && ms <= Anim.DURATION_MAX, `${compositor} ${preset} ${duration}: ${ms}`);
            }
        }
    }
});

test("umbriel never gets a duration next to a spring, which it rejects, and stock stays out of its way", () => {
    assert.equal(Anim.generate("umbriel", { compositorAnimationPreset: "stock" }).trim().split("\n").length, 1);
    for (const preset of Anim.PRESETS) {
        for (const slowdown of [Anim.SLOWDOWN_MIN, 1, Anim.SLOWDOWN_MAX]) {
            for (const duration of [null, Anim.DURATION_MIN, Anim.DURATION_MAX]) {
                const overrides = {};
                for (const group of duration ? Anim.groups("umbriel") : [])
                    overrides[group] = { duration, bounce: Anim.BOUNCE_MAX };
                const tables = Anim.umbrielTables({ compositorAnimationPreset: preset, compositorAnimationSlowdown: slowdown, compositorAnimationOverrides: overrides });
                for (const [name, table] of Object.entries(tables)) {
                    const spring = table.curve.match(/^spring:([\d.]+),(\d+)$/);
                    assert.equal("duration_ms" in table, !spring, `${preset} ${name}`);
                    if (spring)
                        assert.ok(spring[1] >= 0.01 && spring[2] >= 1 && spring[2] <= 10000, `${preset} ${name}: ${table.curve}`);
                }
            }
        }
    }
});

test("umbriel reports the animation tables config.toml overrides", () => {
    const active = settings => {
        const out = { enabled: true, curve: null, duration_ms: 250 };
        for (const event of ["windows_in", "windows_out", "windows_move", "windows_resize", "workspaces", "overview", "scratchpad"])
            out[event] = { enabled: true, curve: null, duration_ms: 250 };
        for (const [name, table] of Object.entries(plain(Anim.umbrielTables(settings))))
            Object.assign(name === "animation" ? out : out[name.slice(10)] ??= {}, table);
        return out;
    };
    for (const preset of Anim.PRESETS) {
        const settings = { compositorAnimationPreset: preset };
        assert.deepEqual(plain(Anim.umbrielShadowed(active(settings), settings)), [], preset);
        const overridden = active(settings);
        overridden.windows_move.curve = "mine";
        overridden.workspaces.enabled = false;
        assert.deepEqual(plain(Anim.umbrielShadowed(overridden, settings)), ["animation.windows_move", "animation.workspaces"], preset);
    }
});
