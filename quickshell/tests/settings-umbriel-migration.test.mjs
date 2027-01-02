import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

test("opting out of floating DMS windows marks umbriel as seeded on upgrade", () => {
    const migrated = store.migrateToVersion({ configVersion: 29, dmsWindowsFloating: false }, 30);
    assert.equal(migrated.configVersion, 30);
    assert.deepEqual(JSON.parse(JSON.stringify(migrated.dmsWindowsFloatingSeeded)), ["niri", "hyprland", "mango", "umbriel"]);
    assert.equal(migrated.dmsWindowsFloating, undefined);
});

test("existing seeded compositor lists mark umbriel as seeded on upgrade to 54", () => {
    const migrated = store.migrateToVersion({
        configVersion: 53,
        dmsWindowsFloatingSeeded: ["niri", "hyprland", "mango"]
    }, 54);
    assert.equal(migrated.configVersion, 54);
    assert.deepEqual(JSON.parse(JSON.stringify(migrated.dmsWindowsFloatingSeeded)), ["niri", "hyprland", "mango", "umbriel"]);
});

test("partial seeded compositor lists are left unseeded for umbriel on upgrade to 54", () => {
    const migrated = store.migrateToVersion({
        configVersion: 53,
        dmsWindowsFloatingSeeded: ["niri"]
    }, 54);
    assert.equal(migrated.configVersion, 54);
    assert.deepEqual(JSON.parse(JSON.stringify(migrated.dmsWindowsFloatingSeeded)), ["niri"]);
});

test("empty seeded list is left for first-run seeding on upgrade to 54", () => {
    const migrated = store.migrateToVersion({ configVersion: 53, dmsWindowsFloatingSeeded: [] }, 54);
    assert.equal(migrated.configVersion, 54);
    assert.deepEqual(JSON.parse(JSON.stringify(migrated.dmsWindowsFloatingSeeded)), []);
});
