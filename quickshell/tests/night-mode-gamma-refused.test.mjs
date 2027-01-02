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

function refusedCheckContext() {
    const context = vm.createContext({});
    context.I18n = { tr: s => s };
    context.warnings = 0;
    context.ToastService = { showWarning: () => context.warnings++ };
    vm.runInContext(functionSource("../Services/NightModeService.qml", "_allOutputsGammaRefused"), context);
    vm.runInContext(functionSource("../Services/NightModeService.qml", "_checkPendingGammaRefusedWarning"), context);
    return context;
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

test("the pending refused warning fires once the pushed state shows enabled and every output refused", () => {
    const context = refusedCheckContext();
    context.pendingGammaRefusedWarning = true;
    context._checkPendingGammaRefusedWarning({ config: { Enabled: true }, outputs: ["eDP-1"], gammaRefused: ["eDP-1"] });
    assert.equal(context.warnings, 1);
    assert.equal(context.pendingGammaRefusedWarning, false);
});

test("the pending refused warning waits while not every output refused or night mode is off", () => {
    const context = refusedCheckContext();
    context.pendingGammaRefusedWarning = true;

    context._checkPendingGammaRefusedWarning({ config: { Enabled: true }, outputs: ["eDP-1", "DP-1"], gammaRefused: ["eDP-1"] });
    assert.equal(context.warnings, 0);
    assert.equal(context.pendingGammaRefusedWarning, true);

    context._checkPendingGammaRefusedWarning({ config: { Enabled: false }, outputs: ["eDP-1"], gammaRefused: ["eDP-1"] });
    assert.equal(context.warnings, 0);
    assert.equal(context.pendingGammaRefusedWarning, true);

    context.pendingGammaRefusedWarning = false;
    context._checkPendingGammaRefusedWarning({ config: { Enabled: true }, outputs: ["eDP-1"], gammaRefused: ["eDP-1"] });
    assert.equal(context.warnings, 0);
});
