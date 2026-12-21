import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const sessionStore = loadScript(new URL("../Common/settings/SessionStore.js", import.meta.url));

const AMSTERDAM = { weatherLocation: { name: "Amsterdam", latitude: 52.37, longitude: 4.9 } };
const PARIS = { name: "Paris", latitude: 48.85, longitude: 2.35 };

const cases = [
    ["auto weather", { ...AMSTERDAM }, true, { regionLocationAuto: true, regionLocation: { name: "Amsterdam", latitude: 52.37, longitude: 4.9 }, nightModeLocationOverride: false }],
    ["custom weather", { ...AMSTERDAM }, false, { regionLocationAuto: false, regionLocation: { name: "Amsterdam", latitude: 52.37, longitude: 4.9 }, nightModeLocationOverride: false }],
    ["fresh install", {}, false, { regionLocationAuto: false, regionLocation: null, nightModeLocationOverride: false, themeModeLocationOverride: false }],
    ["fresh session with auto weather", {}, true, { regionLocationAuto: true, regionLocation: null }],
    ["night IP with auto Region", { ...AMSTERDAM, nightModeUseIPLocation: true }, true, { nightModeLocationOverride: false }],
    ["night IP with manual Region", { ...AMSTERDAM, nightModeUseIPLocation: true }, false, { nightModeLocationOverride: true }],
    ["night coordinates equal to Region", { ...AMSTERDAM, nightModeLocation: { name: "", latitude: 52.365, longitude: 4.895 } }, false, { nightModeLocationOverride: false }],
    ["night coordinates different from Region", { ...AMSTERDAM, nightModeLocation: { name: "", latitude: 48.85, longitude: 2.35 } }, false, { nightModeLocationOverride: true }],
    ["night coordinates with auto Region", { ...AMSTERDAM, nightModeLocation: { name: "", latitude: 52.37, longitude: 4.9 } }, true, { nightModeLocationOverride: true }],
    ["night on the equator", { ...AMSTERDAM, nightModeLocation: { name: "", latitude: 0, longitude: 32.58 } }, false, { nightModeLocationOverride: true }],
    ["night unset in location mode", { ...AMSTERDAM, nightModeAutoMode: "location" }, false, { nightModeLocationOverride: true, themeModeLocationOverride: false }],
    ["theme unset in location mode", { ...AMSTERDAM, themeModeAutoMode: "location" }, false, { nightModeLocationOverride: false, themeModeLocationOverride: true }],
    ["New York is a chosen location", { weatherLocation: { name: "New York, NY", latitude: 40.7128, longitude: -74.006 }, nightModeLocation: PARIS, themeModeAutoMode: "location" }, false, { regionLocation: { name: "New York, NY", latitude: 40.7128, longitude: -74.006 }, nightModeLocationOverride: true, themeModeLocationOverride: true }]
];

for (const [name, session, useAutoLocation, expected] of cases) {
    expected.weatherLocationOverride ??= false;
    test(`seedLocation: ${name}`, () => {
        const seeded = { ...session };
        sessionStore.seedLocation(seeded, useAutoLocation);

        for (const [key, value] of Object.entries(expected))
            assert.equal(JSON.stringify(seeded[key]), JSON.stringify(value), key);
        for (const key of Object.keys(session))
            assert.equal(seeded[key], session[key], `${key} is left alone`);
    });
}

test("seedLocation gives the automatic theme a copy of the shared night mode location", () => {
    const seeded = { ...AMSTERDAM, nightModeLocation: PARIS };
    sessionStore.seedLocation(seeded, false);

    assert.equal(seeded.themeModeLocationOverride, true);
    assert.equal(seeded.themeModeUseIPLocation, false);
    assert.deepEqual({ ...seeded.themeModeLocation }, PARIS);
});

test("session v8 to v9 seeds the Region from weather without settings", () => {
    const migrated = sessionStore.migrateToVersion({ configVersion: 8, weatherLocation: "Amsterdam", weatherCoordinates: "52.37,4.90", nightModeUseIPLocation: true }, 9, null);

    assert.equal(migrated.configVersion, 9);
    assert.equal(migrated.regionLocationAuto, false);
    assert.equal(migrated.regionLocation.latitude, 52.37);
    assert.equal(migrated.nightModeLocationOverride, true);
});

const NEW_YORK = { weatherLocation: "New York, NY", weatherCoordinates: "40.7128,-74.0060" };

test("New York written out by older versions survives the migration", () => {
    const legacy = { _legacyWeatherLocation: NEW_YORK.weatherLocation, _legacyWeatherCoordinates: NEW_YORK.weatherCoordinates };
    for (const [session, settings] of [[{ configVersion: 3, ...NEW_YORK }, null], [{ configVersion: 1 }, legacy]]) {
        const migrated = sessionStore.migrateToVersion(session, 9, settings);

        assert.equal(migrated.weatherLocation.name, "New York, NY");
        assert.equal(migrated.regionLocation.latitude, 40.7128);
    }
});

test("custom coordinates without a name do not turn into New York", () => {
    const migrated = sessionStore.migrateToVersion({ configVersion: 3, weatherLocation: "", weatherCoordinates: "48.85,2.35" }, 9, null);

    assert.equal(migrated.regionLocation.name, "");
    assert.equal(migrated.regionLocation.latitude, 48.85);
});

test("a session that never picked a location migrates as unset, not New York", () => {
    const migrated = sessionStore.migrateToVersion({ configVersion: 8 }, 9, null);

    assert.equal(migrated.weatherLocation, null);
    assert.equal(migrated.regionLocation, null);
});

test("session v8 to v9 turns the old night mode keys into one location", () => {
    const migrate = session => sessionStore.migrateToVersion({ configVersion: 8, ...session }, 9, null);
    const migrated = migrate({ nightModeLocationName: "Paris", latitude: 48.85, longitude: 2.35 });

    assert.deepEqual({ ...migrated.nightModeLocation }, PARIS);
    for (const key of ["nightModeLocationName", "latitude", "longitude", "weatherCoordinates"])
        assert.equal(key in migrated, false, key);
    assert.equal(migrate({ latitude: 0, longitude: 0 }).nightModeLocation, null);
    assert.equal(migrate({ latitude: 0, longitude: 32.58 }).nightModeLocation.longitude, 32.58);
});

test("a versionless session keeps locations already in the new form", () => {
    const migrated = sessionStore.migrateToVersion({ ...AMSTERDAM, nightModeLocation: PARIS }, 9, null);

    assert.equal(migrated.weatherLocation.name, "Amsterdam");
    assert.equal(migrated.nightModeLocation.name, "Paris");
});

test("a versionless session that holds the new keys keeps them on every load", () => {
    const BERLIN = { name: "Berlin", latitude: 52.52, longitude: 13.4 };
    const session = { regionLocation: BERLIN, nightModeLocationOverride: true, nightModeLocation: PARIS, nightModeStartHour: 20, themeModeStartHour: 7 };
    const migrated = sessionStore.migrateToVersion(session, 9, null);

    assert.deepEqual({ ...migrated.regionLocation }, BERLIN);
    assert.equal(migrated.nightModeLocationOverride, true);
    assert.equal(migrated.themeModeStartHour, 7);
    assert.equal(sessionStore.keepsSeededLocation(session), true);
});

test("a saved location that is 0,0 or incomplete loads as unset", () => {
    for (const regionLocation of [null, {}, { latitude: 0, longitude: 0 }, { latitude: 52.37 }, { latitude: null, longitude: null }, { latitude: 95, longitude: 4.9 }]) {
        const root = {};
        sessionStore.parse(root, { configVersion: 9, regionLocation });

        assert.equal(root.regionLocation, null, JSON.stringify(regionLocation));
    }
});

test("a location on the equator or the prime meridian is set", () => {
    const root = {};
    sessionStore.parse(root, { configVersion: 9, regionLocation: { name: "Accra", latitude: 5.6, longitude: 0 }, timezoneLocation: { name: "Nanyuki", latitude: 0, longitude: 37.07 } });

    assert.equal(root.regionLocation.name, "Accra");
    assert.equal(root.timezoneLocation.name, "Nanyuki");
});

test("session v8 to v9 gives a theme that shared the night mode schedule a copy of it", () => {
    const cases = [
        [{ nightModeStartHour: 20, nightModeEndHour: 7 }, [20, 0, 7, 0]],
        [{ themeModeShareGammaSettings: true, themeModeStartHour: 21 }, [18, 0, 6, 0]],
        [{ themeModeShareGammaSettings: false, themeModeStartHour: 21, nightModeStartHour: 20 }, [21, undefined, undefined, undefined]]
    ];
    for (const [session, [startHour, startMinute, endHour, endMinute]] of cases) {
        const migrated = sessionStore.migrateToVersion({ configVersion: 8, ...session }, 9, null);

        assert.equal("themeModeShareGammaSettings" in migrated, false);
        assert.deepEqual([migrated.themeModeStartHour, migrated.themeModeStartMinute, migrated.themeModeEndHour, migrated.themeModeEndMinute], [startHour, startMinute, endHour, endMinute], JSON.stringify(session));
    }
});
