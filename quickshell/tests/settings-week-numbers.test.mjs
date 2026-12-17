import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const plain = value => JSON.parse(JSON.stringify(value));
const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

test("v52 to v53 moves showWeekNumber into the calendar card options", () => {
    const settings = { configVersion: 52, showWeekNumber: true, dashOptions: { calendar: { weekends: true }, clock: { seconds: true } } };
    const migrated = store.migrateToVersion(settings, 53);

    assert.equal(migrated.configVersion, 53);
    assert.equal("showWeekNumber" in migrated, false);
    assert.deepEqual(plain(migrated.dashOptions), { calendar: { weekends: true, weekNumbers: true }, clock: { seconds: true } });
});

test("v52 to v53 creates dashOptions when the file has none", () => {
    const migrated = store.migrateToVersion({ configVersion: 52, showWeekNumber: true }, 53);

    assert.deepEqual(plain(migrated.dashOptions), { calendar: { weekNumbers: true } });
});

for (const value of [false, undefined]) {
    test(`v52 to v53 with showWeekNumber ${value} adds no calendar options`, () => {
        const settings = { configVersion: 52, dashOptions: {} };
        if (value !== undefined)
            settings.showWeekNumber = value;
        const migrated = store.migrateToVersion(settings, 53);

        assert.equal("showWeekNumber" in migrated, false);
        assert.deepEqual(plain(migrated.dashOptions), {});
    });
}
