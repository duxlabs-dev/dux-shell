import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const sessionStore = loadScript(new URL("../Common/settings/SessionStore.js", import.meta.url));

const AMSTERDAM = { weatherLocation: "Amsterdam", weatherCoordinates: "52.37,4.90" };

const cases = [
    ["auto weather", { ...AMSTERDAM }, true, { regionLocationAuto: true, regionLocationName: "Amsterdam", regionLatitude: 52.37, regionLongitude: 4.9, nightModeLocationOverride: false }],
    ["custom weather", { ...AMSTERDAM }, false, { regionLocationAuto: false, regionLocationName: "Amsterdam", regionLatitude: 52.37, regionLongitude: 4.9, nightModeLocationOverride: false }],
    ["untouched New York default", {}, false, { regionLocationAuto: false, regionLocationName: "New York, NY", regionLatitude: 40.7128, regionLongitude: -74.006, nightModeLocationOverride: false }],
    ["night IP with auto Region", { ...AMSTERDAM, nightModeUseIPLocation: true }, true, { nightModeLocationOverride: false }],
    ["night IP with manual Region", { ...AMSTERDAM, nightModeUseIPLocation: true }, false, { nightModeLocationOverride: true }],
    ["night coordinates equal to Region", { ...AMSTERDAM, latitude: 52.365, longitude: 4.895 }, false, { nightModeLocationOverride: false }],
    ["night coordinates different from Region", { ...AMSTERDAM, latitude: 48.85, longitude: 2.35 }, false, { nightModeLocationOverride: true }],
    ["night coordinates with auto Region", { ...AMSTERDAM, latitude: 52.37, longitude: 4.9 }, true, { nightModeLocationOverride: true }],
    ["night unset", { ...AMSTERDAM, latitude: 0, longitude: 0 }, false, { nightModeLocationOverride: false }],
    ["night on the equator", { ...AMSTERDAM, latitude: 0, longitude: 32.58 }, false, { nightModeLocationOverride: true }],
    ["night unset in location mode", { ...AMSTERDAM, nightModeAutoMode: "location" }, false, { nightModeLocationOverride: true, themeModeLocationOverride: false }],
    ["theme unset in location mode", { ...AMSTERDAM, themeModeAutoMode: "location" }, false, { nightModeLocationOverride: false, themeModeLocationOverride: true }],
    ["weather unset, Region from night", { latitude: 48.85, longitude: 2.35, nightModeLocationName: "Paris", nightModeAutoMode: "location" }, false, { regionLocationName: "Paris", regionLatitude: 48.85, regionLongitude: 2.35, weatherLocationOverride: true, nightModeLocationOverride: false, themeModeLocationOverride: false }],
    ["weather unset, Region from night IP", { nightModeUseIPLocation: true, nightModeAutoMode: "location" }, false, { regionLocationAuto: true, weatherLocationOverride: true, nightModeLocationOverride: false }],
    ["weather left at the New York default", { weatherLocation: "New York, NY", weatherCoordinates: "40.7128,-74.0060", latitude: 48.85, longitude: 2.35, themeModeAutoMode: "location" }, false, { regionLatitude: 48.85, weatherLocationOverride: true }],
    ["weather unset, stale night coordinates on a schedule", { latitude: 48.85, longitude: 2.35, nightModeAutoMode: "time" }, false, { regionLocationName: "New York, NY", regionLatitude: 40.7128 }]
];

for (const [name, session, useAutoLocation, expected] of cases) {
    expected.weatherLocationOverride ??= false;
    test(`seedLocation: ${name}`, () => {
        const seeded = { ...session };
        sessionStore.seedLocation(seeded, useAutoLocation);

        for (const [key, value] of Object.entries(expected))
            assert.equal(seeded[key], value, key);
        for (const key of Object.keys(session))
            assert.equal(seeded[key], session[key], `${key} is left alone`);
    });
}

test("seedLocation gives the automatic theme a copy of the shared night mode location", () => {
    const seeded = { ...AMSTERDAM, latitude: 48.85, longitude: 2.35, nightModeLocationName: "Paris" };
    sessionStore.seedLocation(seeded, false);

    assert.equal(seeded.themeModeLocationOverride, true);
    assert.equal(seeded.themeModeUseIPLocation, false);
    assert.equal(seeded.themeModeLocationName, "Paris");
    assert.equal(seeded.themeModeLatitude, 48.85);
    assert.equal(seeded.themeModeLongitude, 2.35);
});

test("session v8 to v9 seeds the Region from weather without settings", () => {
    const migrated = sessionStore.migrateToVersion({ configVersion: 8, ...AMSTERDAM, nightModeUseIPLocation: true }, 9, null);

    assert.equal(migrated.configVersion, 9);
    assert.equal(migrated.regionLocationAuto, false);
    assert.equal(migrated.regionLatitude, 52.37);
    assert.equal(migrated.nightModeLocationOverride, true);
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
