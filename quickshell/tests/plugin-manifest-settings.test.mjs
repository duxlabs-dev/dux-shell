import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const Settings = loadScript(new URL("../Common/PluginManifestSettings.js", import.meta.url));
const PluginPermissions = loadScript(new URL("../Common/PluginPermissions.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));

const manifest = [
    { key: "always", type: "toggle", text: "Always on", def: true },
    { key: "trigger", type: "string", def: "=", showWhen: { key: "always", equals: false } },
    { key: "unit", type: "choice", def: "km", choices: [{ value: "mi", text: "Miles" }, { value: "km" }, { text: "no value" }] },
    { key: "interval", type: "number", min: 5, max: 60, step: 5, def: 500, unit: "s" },
    { key: "accent", type: "color", def: "#ff8800" },
    { key: "script", type: "file" }
];

test("invalid and duplicate rows are dropped", () => {
    const specs = Settings.parse([...manifest, { key: "enabled", type: "toggle" }, { key: "variants", type: "string" }, { key: "unit", type: "string" }, { key: "x", type: "slider" }, { key: "9lives", type: "toggle" }, { key: "empty", type: "choice", choices: [] }, { type: "toggle" }, null, "toggle"]);
    assert.deepEqual(plain(Settings.keys(specs)), ["always", "trigger", "unit", "interval", "accent", "script"]);
    assert.equal(specs[2].type, "choice");
    assert.deepEqual(plain(specs[2].choices), [{ value: "mi", text: "Miles" }, { value: "km", text: "km" }]);
    assert.equal(specs[1].text, "trigger");
    assert.deepEqual(plain(Settings.parse("./Settings.qml")), []);
});

test("keys of the permission record are reserved", () => {
    const rows = PluginPermissions.RECORD_KEYS.map(key => ({ key, type: "toggle" }));
    assert.deepEqual(plain(Settings.parse(rows)), []);
});

test("stored values are checked against the row's type", () => {
    const specs = Settings.parse(manifest);
    assert.deepEqual(plain(Settings.resolve(specs, undefined)), { always: true, trigger: "=", unit: "km", interval: 60, accent: "#ff8800", script: "" });
    const stored = { always: "yes", trigger: 5, unit: "parsecs", interval: 2, accent: "red; drop", script: null, other: [1] };
    assert.deepEqual(plain(Settings.resolve(specs, stored)), { always: true, trigger: "=", unit: "km", interval: 5, accent: "#ff8800", script: "", other: [1] });
    const kept = { always: false, trigger: "calc", unit: "mi", interval: 30, accent: "#00ff0080", script: "/usr/bin/true" };
    assert.deepEqual(plain(Settings.resolve(specs, kept)), kept);
});

test("showWhen hides a row", () => {
    const specs = Settings.parse(manifest);
    const trigger = specs[1];
    assert.equal(Settings.visible(trigger, Settings.resolve(specs, {})), false);
    assert.equal(Settings.visible(trigger, Settings.resolve(specs, { always: false })), true);
    assert.equal(Settings.visible(specs[0], {}), true);
});
