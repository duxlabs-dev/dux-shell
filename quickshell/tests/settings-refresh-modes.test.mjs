import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

test("v50 to v51 removes legacy refresh modes without mutating the migration source", () => {
    const modes = {
        hyprland: { "eDP-1": { mode: "2560x1600@165" } },
        mango: { "DP-1": "2560x1440@144" }
    };
    const settings = { configVersion: 50, displayPreviousRefreshModes: modes, lowerDisplayRefreshRateOnBattery: true };
    const migrated = store.migrateToVersion(settings, 51);

    assert.equal(migrated.configVersion, 51);
    assert.equal("displayPreviousRefreshModes" in migrated, false);
    assert.equal(migrated.lowerDisplayRefreshRateOnBattery, true);
    assert.equal(settings.displayPreviousRefreshModes, modes);
    assert.equal(settings.configVersion, 50);
});
