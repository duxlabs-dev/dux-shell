import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

const migrate = (settings) => JSON.parse(JSON.stringify(store.migrateToVersion(Object.assign({ configVersion: 50 }, settings), 51)));

test("the battery refresh rate toggle becomes a 60 Hz on-battery cap on every display and changes no power profile", () => {
    for (const batteryProfileName of [undefined, "", "1"]) {
        const result = migrate({ lowerDisplayRefreshRateOnBattery: true, batteryProfileName });
        assert.equal(result.batteryProfileName, batteryProfileName);
        assert.equal(result.batteryMaxRefreshRate, 60);
        assert.equal(result.powerProfileDisplayBuiltinOnly, false);
        assert.equal(["powerSaver", "balanced", "performance"].some(key => key + "MaxRefreshRate" in result), false);
        assert.equal("acProfileName" in result, false);
        assert.equal("lowerDisplayRefreshRateOnBattery" in result, false);
        assert.equal(result.configVersion, 51);
    }
});

test("an unset or disabled toggle changes no profile", () => {
    for (const settings of [{ lowerDisplayRefreshRateOnBattery: false }, {}]) {
        const result = migrate(settings);
        assert.equal("batteryProfileName" in result, false);
        assert.equal(Object.keys(result).some(key => key.endsWith("MaxRefreshRate") || key === "powerProfileDisplayBuiltinOnly" || key === "lowerDisplayRefreshRateOnBattery"), false);
    }
});
