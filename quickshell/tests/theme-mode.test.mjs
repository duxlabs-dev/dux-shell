import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const theme = readFileSync(new URL("../Common/Theme.qml", import.meta.url), "utf8");

function functionSource(name, indent) {
    const found = theme.match(new RegExp(`^${indent}function ${name}\\([^)]*\\)(?:: string)? \\{\\n[\\s\\S]*?^${indent}\\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in Theme.qml`);
    return found[0].replace(/\): string \{/, ") {").trimStart();
}

function themeMode(isLightMode) {
    const timer = { running: false, lightMode: false };
    const context = vm.createContext({
        isLightMode,
        lightModeTransitionTimer: timer,
        setLightMode(light, savePrefs, transition) {
            assert.equal(transition, true);
            timer.lightMode = light;
            timer.running = true;
        }
    });
    context.root = context;
    vm.runInContext(functionSource("toggleLightMode", "    "), context);
    vm.runInContext(functionSource("toggle", "        "), context);
    const land = () => {
        timer.running = false;
        context.isLightMode = timer.lightMode;
    };
    return { toggle: () => context.toggle(), land };
}

test("theme toggles during the mode transition flip the pending mode and report it", () => {
    const mode = themeMode(false);
    assert.equal(mode.toggle(), "light");
    assert.equal(mode.toggle(), "dark");
    assert.equal(mode.toggle(), "light");
    mode.land();
    assert.equal(mode.toggle(), "dark");
});
