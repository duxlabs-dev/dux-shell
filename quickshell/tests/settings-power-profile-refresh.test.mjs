import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

const migrate = (settings) => JSON.parse(JSON.stringify(store.migrateToVersion(Object.assign({ configVersion: 50 }, settings), 51)));

test("the battery refresh rate toggle becomes a 60 Hz cap on every display for the battery profile, power saver when none was chosen", () => {
    const none = migrate({ lowerDisplayRefreshRateOnBattery: true, batteryProfileName: "" });
    assert.equal(none.batteryProfileName, "0");
    assert.equal(none.powerSaverMaxRefreshRate, 60);
    assert.equal(none.powerProfileDisplayBuiltinOnly, false);
    assert.equal("lowerDisplayRefreshRateOnBattery" in none, false);
    assert.equal(none.configVersion, 51);
    const balanced = migrate({ lowerDisplayRefreshRateOnBattery: true, batteryProfileName: "1" });
    assert.equal(balanced.batteryProfileName, "1");
    assert.equal(balanced.balancedMaxRefreshRate, 60);
    assert.equal("powerSaverMaxRefreshRate" in balanced, false);
});

test("an unset or disabled toggle changes no profile", () => {
    for (const settings of [{ lowerDisplayRefreshRateOnBattery: false }, {}]) {
        const result = migrate(settings);
        assert.equal("batteryProfileName" in result, false);
        assert.equal(Object.keys(result).some(key => key.endsWith("MaxRefreshRate") || key === "powerProfileDisplayBuiltinOnly" || key === "lowerDisplayRefreshRateOnBattery"), false);
    }
});
