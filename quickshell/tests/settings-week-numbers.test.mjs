import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const plain = value => JSON.parse(JSON.stringify(value));
const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

test("v55 to v56 moves showWeekNumber into the calendar card options", () => {
    const settings = { configVersion: 55, showWeekNumber: true, dashOptions: { calendar: { weekends: true }, clock: { seconds: true } } };
    const migrated = store.migrateToVersion(settings, 56);

    assert.equal(migrated.configVersion, 56);
    assert.equal("showWeekNumber" in migrated, false);
    assert.deepEqual(plain(migrated.dashOptions), { calendar: { weekends: true, weekNumbers: true }, clock: { seconds: true } });
});

test("v55 to v56 creates dashOptions when the file has none", () => {
    const migrated = store.migrateToVersion({ configVersion: 55, showWeekNumber: true }, 56);

    assert.deepEqual(plain(migrated.dashOptions), { calendar: { weekNumbers: true } });
});

test("v55 to v56 with showWeekNumber off adds no calendar options", () => {
    const migrated = store.migrateToVersion({ configVersion: 55, showWeekNumber: false, dashOptions: {} }, 56);

    assert.equal("showWeekNumber" in migrated, false);
    assert.deepEqual(plain(migrated.dashOptions), {});
});
