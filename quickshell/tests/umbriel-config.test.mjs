import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const Umbriel = loadScript(new URL("../Common/UmbrielConfig.js", import.meta.url));
const Blur = loadScript(new URL("../Common/BlurStrength.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));

test("layout fragment writes gaps auto/custom/off, borders, radius and blur", () => {
    const auto = Umbriel.layoutConfig({}, 12, 6);
    assert.match(auto.content, /\[layout\]\ngap = 6/);
    assert.match(auto.content, /\[appearance\]\nborder_width = 2\ncorner_radius = 12/);
    assert.deepEqual(plain(auto.expected), {
        "layout.gap": 6,
        "appearance.border_width": 2,
        "appearance.corner_radius": 12,
        "appearance.blur.radius": 5
    });

    const custom = Umbriel.layoutConfig({ umbrielLayoutGapsOverride: 20, umbrielLayoutBorderSize: 4, umbrielLayoutRadiusOverride: 18, blurStrength: 80 }, 18, 6);
    assert.match(custom.content, /gap = 20/);
    assert.match(custom.content, /border_width = 4/);
    assert.match(custom.content, /corner_radius = 18/);
    assert.match(custom.content, /\[appearance\.blur\]\nradius = 10/);
    assert.equal(custom.expected["appearance.blur.radius"], 10);
    assert.equal(Blur.defaultReach("umbriel"), 40);
    assert.equal(Blur.umbrielBlur(40).radius, 5);

    const off = Umbriel.layoutConfig({ umbrielLayoutGapsOverride: -2 }, 10, 6);
    assert.doesNotMatch(off.content, /\[layout\]/);
    assert.equal(off.expected["layout.gap"], undefined);
    assert.equal(off.expected["appearance.blur.radius"], 5);
    assert.match(off.content, /corner_radius = 10/);
    assert.doesNotMatch(off.content, /layer_rule|focus_on_type_in_overview/);
    assert.doesNotMatch(off.content, /blur = true/);
    assert.doesNotMatch(off.content, /block_capture/);
});

const schema = Umbriel.parseOptionSchema(JSON.stringify({
    options: [
        { path: "layout.mode", values: ["scrolling", "dwindle", "master"], default: "scrolling" },
        { path: "layout.dwindle.preserve_split", default: false },
        { path: "layout.dwindle.new_toward_cursor", default: false },
        { path: "layout.master.default_width_fraction", default: 0.55 },
        { path: "layout.scrolling.default_extent_fraction" },
        { path: "appearance.tab_bar.style", values: ["titles", "indicator"], default: "titles" },
        { path: "input.tiled_edge_resize", default: true },
        { path: "layout.gap", default: 8 }
    ]
}));

test("layout fragment writes only the options the user touched", () => {
    const { content, expected } = Umbriel.layoutConfig({
        umbrielLayoutGapsOverride: 8,
        umbrielOptions: { "layout.mode": "master", "layout.master.default_width_fraction": 0.6, "input.tiled_edge_resize": false, "workspaces.back_and_forth": true, "appearance.tab_bar.style": "removed" }
    }, 10, 6, schema);
    assert.ok(content.includes('[layout]\ngap = 8\nmode = "master"\n\n[layout.master]\ndefault_width_fraction = 0.6\n\n[input]\ntiled_edge_resize = false\n\n[appearance]'), content);
    assert.deepEqual(Object.keys(expected), ["layout.gap", "appearance.border_width", "appearance.corner_radius", "appearance.blur.radius"], "every expected key starts a process on each check");
    assert.doesNotMatch(content, /back_and_forth|removed/, "an option or value this Umbriel lacks would get the file rejected");
});

test("an appearance option shares the table with the border settings, since TOML rejects a repeated table", () => {
    const shadowSchema = Umbriel.parseOptionSchema(JSON.stringify({ options: [{ path: "appearance.drag_opacity", default: 0.75 }] }));
    const { content } = Umbriel.layoutConfig({ umbrielOptions: { "appearance.drag_opacity": 0.5 } }, 10, 6, shadowSchema);
    assert.equal(content.match(/^\[appearance\]$/gm).length, 1, content);
    assert.match(content, /drag_opacity = 0\.5\nborder_width = 2\ncorner_radius = 10/);
});

test("options set by config.toml are locked, ones DMS wrote or left alone are not", () => {
    const active = Umbriel.parseActiveOptions([
        '{"mode":"dwindle","scrolling":{"center_focused":"never","default_extent_fraction":null},"dwindle":{"preserve_split":true,"new_toward_cursor":true},"master":{"position":"left","default_width_fraction":0.55,"new_becomes_master":false},"stacking":{"drop_zones":true},"tabs":{"middle_click_closes":false}}',
        '{"tab_bar":{"position":"top","style":"titles","hide_when_single":false}}',
        '{"back_and_forth":false}',
        '{"tiled_edge_resize":true}',
        '{"focus_on_activate":false}',
        "null",
        "null",
        "null"
    ].join("\n"), schema);
    assert.equal(active["layout.dwindle.new_toward_cursor"], true);
    const stored = { "layout.dwindle.new_toward_cursor": true, "appearance.tab_bar.style": "indicator" };
    assert.deepEqual(plain(Umbriel.lockedOptions(active, stored, true, schema)), ["layout.mode", "layout.dwindle.preserve_split", "appearance.tab_bar.style"]);
    assert.ok(!Umbriel.lockedOptions(active, stored, false, schema).includes("appearance.tab_bar.style"), "without the include nothing DMS wrote is active yet");
});

test("shadow comparison ignores how Umbriel formats numbers", () => {
    assert.ok(Umbriel.matchesExpected("1.0", 1));
    assert.ok(Umbriel.matchesExpected("0.5699999928474426", 0.57));
    assert.ok(!Umbriel.matchesExpected("0.55", 0.57));
    assert.ok(!Umbriel.matchesExpected("true", false));
});

test("layout fragment adds DMS layer rules for live blur and notification capture protection", () => {
    const config = Umbriel.layoutConfig({ blurEnabled: true, notificationHideFromScreenShare: true }, 10, 6);
    assert.match(config.content, /\[\[layer_rule\]\]\nmatch\.namespace = "\^dms:\.\*"\nblur_optimized = false/);
    assert.doesNotMatch(config.content, /blur = true|blur_popups = true/);
    assert.match(config.content, /match\.namespace = "\^dms:\(bar\|dankisland\|desktop-widget:\.\*\)\$"\nblur_optimized = true/);
    assert.match(config.content, /match\.namespace = "\^dms:\(blurwallpaper\|bar-exclusion\|dock-exclusion\|frame-exclusion\|desktop-input\|lock-placement\|profile-capture\)\$"\nblur = false/);
    assert.match(config.content, /match\.namespace = "\^dms:\(lock-curtain\|lock-capture\|fade-to-lock\|fade-to-dpms\)\$"\nblur_optimized = true/);
    assert.ok(config.content.indexOf("blur_optimized = false") < config.content.indexOf("blur = false"), "broad live blur must come before exclusions");
    assert.match(config.content, /match\.namespace = "\^dms:\(notification-popup\|notification-center-modal\|clipboard\|popout-private\)\$"\nblock_capture = true/);

    const noBlur = Umbriel.layoutConfig({ blurEnabled: false, notificationHideFromScreenShare: false }, 10, 6);
    assert.doesNotMatch(noBlur.content, /\[\[layer_rule\]\]\nmatch\.namespace = "\^dms:\.\*"/);
    assert.doesNotMatch(noBlur.content, /block_capture/);
});

test("cursor fragment writes theme, size and non-default behavior keys", () => {
    const defaults = Umbriel.cursorConfig({ cursorSettings: { theme: "System Default", size: 24 }, systemDefaultCursorTheme: "Bibata" });
    assert.equal(defaults.content, "# Auto-generated by DMS - do not edit manually\n\n[input.cursor]\ntheme = \"Bibata\"\nsize = 24\n");
    assert.deepEqual(plain(defaults.expected), {
        "input.cursor.theme": "Bibata",
        "input.cursor.size": 24,
        "input.cursor.hide_timeout_ms": 0,
        "input.cursor.hide_when_typing": false,
        "input.cursor.hide_on_touch": true
    });

    const custom = Umbriel.cursorConfig({ cursorSettings: { theme: "Adwaita \"dark\"", size: 32, umbriel: { hideTimeoutMs: 1000, hideWhenTyping: true, hideOnTouch: false } } });
    assert.match(custom.content, /theme = "Adwaita \\"dark\\""/);
    assert.match(custom.content, /size = 32/);
    assert.match(custom.content, /hide_timeout_ms = 1000/);
    assert.match(custom.content, /hide_when_typing = true/);
    assert.match(custom.content, /hide_on_touch = false/);
    assert.deepEqual(plain(custom.expected), {
        "input.cursor.theme": "Adwaita \"dark\"",
        "input.cursor.size": 32,
        "input.cursor.hide_timeout_ms": 1000,
        "input.cursor.hide_when_typing": true,
        "input.cursor.hide_on_touch": false
    });

    const minimum = Umbriel.cursorConfig({ cursorSettings: { theme: "", size: 24, umbriel: { hideOnTouch: true } } });
    assert.doesNotMatch(minimum.content, /theme =|hide_/);
    assert.equal(Umbriel.expectedText(true), "true");
    assert.equal(Umbriel.expectedText("Bibata"), "Bibata");

    const control = Umbriel.cursorConfig({ cursorSettings: { theme: "a\tb\nc\x01\"d\\e", size: 24 } });
    assert.match(control.content, /theme = "a\\tb\\nc\\u0001\\"d\\\\e"/);
});
