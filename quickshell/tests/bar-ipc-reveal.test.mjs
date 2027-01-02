import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../Common/SettingsData.qml", import.meta.url), "utf8");
const names = ["getBarConfig", "isBarIpcRevealed", "setBarIpcReveal", "toggleBarIpcReveal", "isIslandBarConfig", "isDotBarConfig", "isIslandOverlayBarConfig", "islandFreePlacement"];

function settings(barConfigs) {
    const context = vm.createContext({ barConfigs, barIpcRevealStates: {} });
    for (const name of names) {
        const match = source.match(new RegExp(`^    function ${name}\\(([^)]*)\\) \\{([\\s\\S]*?)^    \\}`, "m"));
        assert.ok(match, name);
        vm.runInContext(`function ${name}(${match[1]}) {${match[2]}}`, context);
    }
    context.islandSetting = (bc, key) => bc[key];
    return context;
}

test("ipc reveal applies to bars and overlay islands only", () => {
    const s = settings([
        { id: "main" },
        { id: "overlay", island: true, islandFloating: true, islandPlacement: "edge" },
        { id: "docked", island: true, islandFloating: false },
        { id: "free", island: true, islandFloating: true, islandPlacement: "free" }
    ]);
    for (const id of ["main", "overlay", "docked", "free"])
        s.setBarIpcReveal(id, true);
    assert.deepEqual(Object.keys(s.barIpcRevealStates).sort(), ["main", "overlay"]);
    s.toggleBarIpcReveal("overlay");
    assert.equal(s.isBarIpcRevealed("overlay"), false);
});
