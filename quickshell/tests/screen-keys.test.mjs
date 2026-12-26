import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const resolver = vm.createContext({});
vm.runInContext(readFileSync(new URL("../Common/LayoutResolver.js", import.meta.url), "utf8").replace(/^\.pragma.*$/m, ""), resolver);

const settingsSource = readFileSync(new URL("../Common/SettingsData.qml", import.meta.url), "utf8");
const match = settingsSource.match(/^    function getStoredScreenKey\([^\n]*\) \{\n[\s\S]*?^    \}/m);
const stored = vm.createContext({
    getScreenKeys: screen => resolver.screenKeys(screen, screens, "model")
});
vm.runInContext(match[0], stored);

const screens = [
    { name: "DP-1", model: "Panel", legacyModel: "Unknown", x: 0, y: 0 },
    { name: "DP-2", model: "Panel", legacyModel: "Unknown", x: 1920, y: 0 }
];

const migrationMatch = settingsSource.match(/^    function getScreenMigrationKeys\([^\n]*\) \{\n[\s\S]*?^    \}/m);
const migration = vm.createContext({
    LayoutResolver: resolver,
    getScreenKeys: screen => resolver.screenKeys(screen, screens, "model"),
    ShellLayout: { screenIdentity: screen => screen, screens, realScreens: screens }
});
vm.runInContext(migrationMatch[0], migration);

test("screen keys prefer the indexed legacy name over a bare model key", () => {
    assert.deepEqual(Array.from(resolver.screenKeys(screens[1], screens, "model")), ["Panel-1", "DP-2", "Unknown-1", "Panel", "Unknown"]);
    assert.equal(stored.getStoredScreenKey({ "Unknown": "old-single", "Unknown-1": "right" }, screens[1]), "Unknown-1");
    assert.equal(stored.getStoredScreenKey({ "Panel-1": "canonical", "Unknown-1": "legacy" }, screens[1]), "Panel-1");
    assert.equal(stored.getStoredScreenKey({ "Unknown": "shared" }, screens[0]), "Unknown");
});

test("migration keys skip bare model keys that other screens still resolve", () => {
    assert.deepEqual(Array.from(migration.getScreenMigrationKeys(screens[0])), ["Panel-0", "DP-1", "Unknown-0"]);
    const mixed = [
        { name: "DP-1", model: "Panel", legacyModel: "Unknown", x: 0, y: 0 },
        { name: "DP-2", model: "Other", legacyModel: "Panel", x: 1920, y: 0 }
    ];
    const mixedContext = vm.createContext({
        LayoutResolver: resolver,
        getScreenKeys: screen => resolver.screenKeys(screen, mixed, "model"),
        ShellLayout: { screenIdentity: screen => screen, screens: mixed, realScreens: mixed }
    });
    vm.runInContext(migrationMatch[0], mixedContext);
    assert.deepEqual(Array.from(mixedContext.getScreenMigrationKeys(mixed[0])), ["DP-1", "Unknown"]);
});

test("system display naming still resolves persisted resolved-model keys", () => {
    assert.deepEqual(Array.from(resolver.screenKeys(screens[1], screens, "system")), ["DP-2", "Panel-1", "Unknown-1", "Panel", "Unknown"]);
    assert.equal(resolver.screenKeys(screens[1], screens, "system").includes("Panel-1"), true);
});
