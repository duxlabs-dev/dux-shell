import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const SPEC = loadScript(new URL("../Common/settings/SettingsSpec.js", import.meta.url)).SPEC;
const source = readFileSync(new URL("../Services/NiriService.qml", import.meta.url), "utf8");
const found = source.match(/^    function generateNiriInputConfig\(\) \{\n[\s\S]*?^    \}/m);
assert.ok(found, "generateNiriInputConfig not found in NiriService.qml");
const kdlString = source.match(/^    function kdlString\(value\) \{\n[\s\S]*?^    \}/m);
assert.ok(kdlString, "kdlString not found in NiriService.qml");

const defaults = Object.fromEntries(Object.keys(SPEC).map(key => [key, SPEC[key].def]));

function inputConfig(overrides) {
    const scope = vm.createContext({
        CompositorService: { isNiri: true },
        SettingsData: Object.assign({}, defaults, overrides),
        StandardPaths: { ConfigLocation: 0, writableLocation: () => "/config" },
        Paths: { strip: path => path },
        supports: () => true,
        replaceFileCommand: (path, content) => [path, content],
        writeInputProcess: {}
    });
    vm.runInContext(kdlString[0] + "\n" + found[0] + "\ngenerateNiriInputConfig();", scope);
    const [path, content] = scope.writeInputProcess.command;
    assert.equal(path, "/config/niri/dms/input.kdl");
    return content;
}

const sections = content => Array.from(content.matchAll(/^    ([\w-]+) \{$/gm), match => match[1]);

test("a touchscreen output adds only its own touch section, and unset leaves the user's section alone", () => {
    assert.deepEqual(sections(inputConfig({})), ["mouse", "touchpad"]);

    const mapped = inputConfig({ touchscreenMapToOutput: "eDP-1" });
    assert.deepEqual(sections(mapped), ["mouse", "touchpad", "touch"]);
    assert.ok(mapped.includes('    touch {\n        map-to-output "eDP-1"\n    }\n'), mapped);

    const both = inputConfig({ touchscreenMapToOutput: "eDP-1", niriTabletMapToOutput: "DP-1" });
    assert.ok(both.includes('    tablet {\n        map-to-output "DP-1"\n    }\n    touch {\n        map-to-output "eDP-1"\n    }\n'), both);
});
