import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const plain = value => JSON.parse(JSON.stringify(value));
const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

test("v51 to v52 moves showWeekNumber into the calendar card options", () => {
    const settings = { configVersion: 51, showWeekNumber: true, dashOptions: { calendar: { weekends: true }, clock: { seconds: true } } };
    const migrated = store.migrateToVersion(settings, 52);

    assert.equal(migrated.configVersion, 52);
    assert.equal("showWeekNumber" in migrated, false);
    assert.deepEqual(plain(migrated.dashOptions), { calendar: { weekends: true, weekNumbers: true }, clock: { seconds: true } });
});

test("v51 to v52 creates dashOptions when the file has none", () => {
    const migrated = store.migrateToVersion({ configVersion: 51, showWeekNumber: true }, 52);

    assert.deepEqual(plain(migrated.dashOptions), { calendar: { weekNumbers: true } });
});

test("v54 to v55 with showWeekNumber off adds no calendar options", () => {
    const migrated = store.migrateToVersion({ configVersion: 54, showWeekNumber: false, dashOptions: {} }, 55);

    assert.equal("showWeekNumber" in migrated, false);
    assert.deepEqual(plain(migrated.dashOptions), {});
});
