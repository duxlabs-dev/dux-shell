import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

function functionSource(file, name) {
    const source = readFileSync(new URL(file, import.meta.url), "utf8");
    const found = source.match(new RegExp(`^    function ${name}\\([^)]*\\)(?:: \\w+)? \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in ${file}`);
    return found[0];
}

test("night mode enable warns only when every connected output refuses gamma", () => {
    const source = functionSource("../Services/NightModeService.qml", "_allOutputsGammaRefused");
    const context = vm.createContext({});
    vm.runInContext(source, context);
    const allOutputsGammaRefused = context._allOutputsGammaRefused;
    assert.equal(allOutputsGammaRefused({ outputs: ["eDP-1"], gammaRefused: ["eDP-1"] }), true);
    assert.equal(allOutputsGammaRefused({ outputs: ["eDP-1", "DP-1"], gammaRefused: ["eDP-1"] }), false);
    assert.equal(allOutputsGammaRefused({ outputs: ["eDP-1"], gammaRefused: [] }), false);
    assert.equal(allOutputsGammaRefused({ outputs: [] }), false);
    assert.equal(allOutputsGammaRefused(undefined), false);
});
