import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const rules = loadScript(new URL("../Common/UmbrielLayerRules.js", import.meta.url));
const namespace = "dms:umbriel-overview-spotlight";

function enabled(config, options = {}) {
    return rules.effectiveFocusOnTypeInOverview(rules.parseLayerRules(config, options.exitCode), options.namespace ?? namespace, options.layer);
}

function rule(match, value) {
    const out = { match };
    if (value !== undefined)
        out.focus_on_type_in_overview = value;
    return out;
}

test("a matching layer rule enables type-to-search for the overview namespace", () => {
    const config = JSON.stringify({
        override: false,
        value: [rule({ namespace: "^dms:umbriel-overview-spotlight$" }, true)]
    });
    assert.equal(enabled(config), true);
    assert.equal(enabled(JSON.stringify([rule({ namespace: "umbriel-overview" }, true)])), true, "bare arrays and partial matches work");
    assert.equal(enabled(JSON.stringify({ value: [rule({}, true)] })), true, "a rule without selectors matches everything");
    assert.equal(enabled(JSON.stringify({ value: [rule({ namespace: ["^dsh$", "spotlight$"] }, true)] })), true, "any array pattern may match");
    assert.equal(enabled(JSON.stringify({ value: [rule({ layer: "overlay" }, true)] })), true);
    assert.equal(enabled(JSON.stringify({ value: [rule({ namespace: "" }, true)] })), true, "an empty pattern places no constraint");
    assert.equal(enabled(JSON.stringify({ value: [rule({ namespace: [] }, true)] })), true, "an empty pattern list places no constraint");
});

test("non-matching rules, layers and startup constraints stay disabled", () => {
    const cases = [
        rule({ namespace: "^dms:other$" }, true),
        rule({ namespace: ["^dms:other$", "^niri$"] }, true),
        rule({ namespace: "[invalid" }, true),
        rule({ namespace: ["^dms:umbriel-overview-spotlight$", "[invalid"] }, true),
        rule({ namespace: 42 }, true),
        rule({ namespace: ["^dms:umbriel-overview-spotlight$", 42] }, true),
        rule({ layer: "top" }, true),
        rule({ layer: "overlay", at_startup: true }, true),
        rule({ layer: "overlay", at_startup: false }, true),
        rule({ namespace: "^dms:umbriel-overview-spotlight$", layer: "overlay", at_startup: true }, true)
    ];
    for (const item of cases)
        assert.equal(enabled(JSON.stringify({ value: [item] })), false, JSON.stringify(item));
    assert.equal(enabled(JSON.stringify({ value: [rule({ layer: "top" }, true)] }), { layer: "overlay" }), false);
    assert.equal(rules.effectiveFocusOnTypeInOverview([rule({ namespace: "^dms:other$" }, true)], namespace, "overlay"), false);
});

test("later explicit values win, including false disabling an earlier true", () => {
    const trueRule = rule({ namespace: "^dms:umbriel-overview-spotlight$" }, true);
    const falseRule = rule({ namespace: "overview" }, false);
    assert.equal(enabled(JSON.stringify({ value: [trueRule, falseRule] })), false);
    assert.equal(enabled(JSON.stringify({ value: [falseRule, trueRule] })), true);
    assert.equal(enabled(JSON.stringify({
        value: [trueRule, rule({ namespace: "^dms:umbriel-overview-spotlight$" }), rule({ namespace: "^dms:other$" }, false)]
    })), true, "a matching rule without the option and a non-matching false leave the value alone");
    assert.equal(enabled(JSON.stringify({ value: [trueRule, rule({ namespace: "overview" }, "no")] })), true);
    assert.equal(enabled(JSON.stringify({
        value: [trueRule, rule({ namespace: "overview", at_startup: false }, false)]
    })), true, "a startup-constrained false rule leaves the effective value alone");
    assert.equal(enabled(JSON.stringify({
        value: [rule({ namespace: "overview", at_startup: true }, true), rule({ namespace: "overview" }, false)]
    })), false, "a startup-constrained true rule does not enable the feature");
});

test("missing values, malformed documents and failed commands disable the feature", () => {
    const trueRule = rule({ namespace: "^dms:umbriel-overview-spotlight$" }, true);
    assert.equal(enabled(""), false);
    assert.equal(enabled("not json"), false);
    assert.equal(enabled("null"), false);
    assert.equal(enabled(JSON.stringify({ value: null })), false);
    assert.equal(enabled(JSON.stringify({ override: false })), false);
    assert.equal(enabled(JSON.stringify({ value: [trueRule] }), { exitCode: 1 }), false);
    assert.equal(enabled(JSON.stringify({ value: [null, 3, "rule", [], rule({ namespace: "[" }, true)] })), false);
    assert.equal(enabled(JSON.stringify({ value: [rule({ namespace: "overview", unknown: true }, true)] })), false);
    assert.equal(rules.effectiveFocusOnTypeInOverview(null, namespace, "overlay"), false);
});

test("capability gating requires the umbriel type-in-overview capability", () => {
    assert.equal(rules.supportsTypeInOverview(["umbriel.type-in-overview"]), true);
    assert.equal(rules.supportsTypeInOverview(["network", "umbriel.type-in-overview"]), true);
    assert.equal(rules.supportsTypeInOverview(["niri.type-in-overview"]), false);
    assert.equal(rules.supportsTypeInOverview([]), false);
    assert.equal(rules.supportsTypeInOverview(null), false);

    const config = JSON.stringify({ value: [rule({ namespace: "^dms:umbriel-overview-spotlight$" }, true)] });
    assert.equal(rules.configEnablesFocusOnTypeInOverview(config, 0, ["umbriel.type-in-overview"], namespace, "overlay"), true);
    assert.equal(rules.configEnablesFocusOnTypeInOverview(config, 0, ["niri.type-in-overview"], namespace, "overlay"), false);
    assert.equal(rules.configEnablesFocusOnTypeInOverview(config, 1, ["umbriel.type-in-overview"], namespace, "overlay"), false);
});
