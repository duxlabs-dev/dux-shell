import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const plain = value => JSON.parse(JSON.stringify(value));
const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

test("v54 to v55 moves showWeekNumber into the calendar card options", () => {
    const settings = { configVersion: 54, showWeekNumber: true, dashOptions: { calendar: { weekends: true }, clock: { seconds: true } } };
    const migrated = store.migrateToVersion(settings, 55);

    assert.equal(migrated.configVersion, 55);
    assert.equal("showWeekNumber" in migrated, false);
    assert.deepEqual(plain(migrated.dashOptions), { calendar: { weekends: true, weekNumbers: true }, clock: { seconds: true } });
});

test("v54 to v55 creates dashOptions when the file has none", () => {
    const migrated = store.migrateToVersion({ configVersion: 54, showWeekNumber: true }, 55);

    assert.deepEqual(plain(migrated.dashOptions), { calendar: { weekNumbers: true } });
});

for (const value of [false, undefined]) {
    test(`v54 to v55 with showWeekNumber ${value} adds no calendar options`, () => {
        const settings = { configVersion: 54, dashOptions: {} };
        if (value !== undefined)
            settings.showWeekNumber = value;
        const migrated = store.migrateToVersion(settings, 55);

        assert.equal("showWeekNumber" in migrated, false);
        assert.deepEqual(plain(migrated.dashOptions), {});
    });
}
