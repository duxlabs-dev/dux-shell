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
