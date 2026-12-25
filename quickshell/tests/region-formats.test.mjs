import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";

const settingsStore = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));
const sessionStore = loadScript(new URL("../Common/settings/SessionStore.js", import.meta.url));
const units = loadScript(new URL("../Common/Units.js", import.meta.url));
const dateFormats = loadScript(new URL("../Common/DateFormats.js", import.meta.url));

const spec = loadScript(new URL("../Common/settings/SettingsSpec.js", import.meta.url));
const settingsDataSource = readFileSync(new URL("../Common/SettingsData.qml", import.meta.url), "utf8");

const METRIC = 0;
const IMPERIAL_US = 1;
const IMPERIAL_UK = 2;

const unitCases = [
    [true, "kmh", "f", "mph"],
    [true, "ms", "f", "mph"],
    [true, undefined, "f", "mph"],
    [false, "kmh", "c", "kmh"],
    [false, "ms", "c", "ms"],
    [false, undefined, "c", "kmh"],
    [undefined, "kmh", "c", "kmh"],
    [undefined, "ms", "c", "ms"],
    [undefined, undefined, "c", "kmh"]
];

for (const [fahrenheit, wind, temperatureUnit, windSpeedUnit] of unitCases) {
    test(`v54 to v55 with useFahrenheit ${fahrenheit} and wind ${wind}`, () => {
        const settings = { configVersion: 54 };
        if (fahrenheit !== undefined)
            settings.useFahrenheit = fahrenheit;
        if (wind !== undefined)
            settings.windSpeedUnit = wind;
        const migrated = settingsStore.migrateToVersion(settings, 55);

        assert.equal(migrated.configVersion, 55);
        assert.equal(migrated.temperatureUnit, temperatureUnit);
        assert.equal(migrated.windSpeedUnit, windSpeedUnit);
    });
}

test("v54 to v55 keeps a temperatureUnit already present", () => {
    const migrated = settingsStore.migrateToVersion({ configVersion: 54, useFahrenheit: true, temperatureUnit: "auto" }, 55);

    assert.equal(migrated.temperatureUnit, "auto");
});

function settingsData(names, globals) {
    const context = vm.createContext({ Store: settingsStore, Spec: spec, AdminPolicy: { lockSettings: {} }, Qt: { callLater() {} }, log: { warn() {} }, ...globals });
    context.root = context;
    for (const name of names)
        vm.runInContext(settingsDataSource.match(new RegExp(`^    function ${name}\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}`, "m"))[0], context);
    return context;
}

test("a file without a version keeps its legacy settings across a load", () => {
    const cases = [
        [{ useFahrenheit: true, windSpeedUnit: "kmh" }, "f", "mph"],
        [{ useFahrenheit: false }, "c"],
        [{ useFahrenheit: true, temperatureUnit: "auto" }, "auto"],
        [{ useFahrenheit: true, configVersion: 55 }, "auto"],
        [{}, "auto"]
    ];
    for (const [file, unit, wind = "auto"] of cases) {
        const context = settingsData(["_loadSettings"], {
            SettingsData: { Stage: { Partial: 2, Ready: 3 } },
            settingsConfigVersion: 55,
            _hasLoaded: true,
            _settingsStage: 3,
            _parseError: false,
            frameEnabled: false,
            frameMode: "",
            _getSettingsObjectFromFiles: () => ({ showWeekNumber: true, lockDateFormat: "yyyy-MM-dd", ...file })
        });

        assert.equal(context._loadSettings(true), false, "a read-only file must not become an unsaved change");
        assert.equal(context.temperatureUnit, unit);
        assert.equal(context.windSpeedUnit, wind);
        const legacy = file.configVersion === undefined;
        assert.equal(context.dashOptions.calendar?.weekNumbers, legacy ? true : undefined);
        assert.equal(context.lockScreenWidgetInstances.find(inst => inst.widgetType === "lockDate").config.customFormat, legacy ? "yyyy-MM-dd" : undefined);
    }
});

test("v54 to v55 gives each date widget and clock the format it showed", () => {
    const widget = (id, widgetType, config) => ({ id, widgetType, config });
    const migrate = settings => settingsStore.migrateToVersion({ configVersion: 54, ...settings }, 55);
    const config = (list, id) => list.find(inst => inst.id === id).config;

    const lock = [widget("date", "lockDate", { format: "short" }), widget("clock", "desktopClock", { showDate: true }), widget("plain", "desktopClock", {})];
    const desktop = [widget("clock", "desktopClock", {}), widget("hidden", "desktopClock", { showDate: false })];
    const migrated = migrate({ lockDateFormat: "yyyy.MM.dd", clockDateFormat: "dd/MM", lockScreenWidgetInstances: lock, greeterWidgetInstances: lock, desktopWidgetInstances: desktop });

    for (const key of ["lockScreenWidgetInstances", "greeterWidgetInstances"]) {
        assert.deepEqual([config(migrated[key], "date").format, config(migrated[key], "date").customFormat], ["custom", "yyyy.MM.dd"]);
        assert.equal(config(migrated[key], "clock").dateFormat, "yyyy.MM.dd");
        assert.equal(config(migrated[key], "plain").dateFormat, undefined);
    }
    assert.equal(config(migrated.desktopWidgetInstances, "clock").dateFormat, "dd/MM");
    assert.equal(config(migrated.desktopWidgetInstances, "hidden").dateFormat, undefined);
    assert.equal("lockDateFormat" in migrated, false);

    const unset = migrate({ lockScreenWidgetInstances: [widget("date", "lockDate", {}), widget("clock", "desktopClock", { showDate: true })], desktopWidgetInstances: [widget("clock", "desktopClock", {})] });
    assert.equal(config(unset.lockScreenWidgetInstances, "date").format, "long");
    assert.equal(config(unset.lockScreenWidgetInstances, "clock").dateFormat, "ddd, MMM d");
    assert.equal(config(unset.desktopWidgetInstances, "clock").dateFormat, "ddd, MMM d");
});

test("v54 to v55 keeps lockDateFormat when the lock widgets are the unsaved defaults", () => {
    const migrated = settingsStore.migrateToVersion({ configVersion: 54, lockDateFormat: "yyyy.MM.dd" }, 55);

    assert.equal(migrated.lockScreenWidgetInstances.find(inst => inst.widgetType === "lockDate").config.customFormat, "yyyy.MM.dd");
});

test("session v8 to v9 keeps timeLocale", () => {
    const migrated = sessionStore.migrateToVersion({ configVersion: 8, timeLocale: "nl_NL", locale: "de" }, 9, null);

    assert.equal(migrated.timeLocale, "nl_NL");
    assert.equal(migrated.locale, "de");
});

test("temperature unit resolves auto through the measurement system", () => {
    const cases = [["c", IMPERIAL_US, false], ["f", METRIC, true], ["auto", METRIC, false], ["auto", IMPERIAL_US, true], ["auto", IMPERIAL_UK, false]];
    for (const [unit, system, expected] of cases)
        assert.equal(units.fahrenheit(unit, system), expected, `${unit} / ${system}`);
});

test("wind speed unit resolves auto through the measurement system", () => {
    const cases = [["ms", IMPERIAL_US, "ms"], ["kmh", IMPERIAL_UK, "kmh"], ["mph", METRIC, "mph"], ["auto", METRIC, "kmh"], ["auto", IMPERIAL_US, "mph"], ["auto", IMPERIAL_UK, "mph"]];
    for (const [unit, system, expected] of cases)
        assert.equal(units.windSpeedUnit(unit, system), expected, `${unit} / ${system}`);
});

test("date format labels round trip, with default and custom at the edges", () => {
    const labels = dateFormats.PRESETS.map((_, i) => `label ${i}`);
    for (const format of dateFormats.PRESETS)
        assert.equal(dateFormats.formatFor(dateFormats.labelFor(format, labels, "Default", "Custom"), labels, "Default"), format);

    assert.equal(dateFormats.labelFor("", labels, "Default", "Custom"), "Default");
    assert.equal(dateFormats.formatFor("Default", labels, "Default"), "");
    assert.equal(dateFormats.labelFor("dd.MM.", labels, "Default", "Custom"), "Custom: dd.MM.");
    assert.equal(dateFormats.formatFor("Custom: dd.MM.", labels, "Default"), undefined);
});

test("isCustom is false for empty and presets, true for anything else", () => {
    assert.equal(dateFormats.isCustom(""), false);
    assert.equal(dateFormats.isCustom("yyyy-MM-dd"), false);
    assert.equal(dateFormats.isCustom("dd.MM."), true);
});

const timeFormatCases = [
    [13, true, false, false, false, "hh:mm"],
    [13, false, false, false, true, "h:mm AP"],
    [13, false, true, true, true, "hh:mm:ss AP"],
    [13, false, false, false, false, "'1':mm"],
    [13, false, true, true, false, "'01':mm:ss"],
    [0, false, false, false, false, "'12':mm"],
    [12, false, false, false, false, "'12':mm"]
];

for (const [hour, use24Hour, padHours, showSeconds, showAmPm, expected] of timeFormatCases) {
    test(`timeFormat at ${hour}h, 24h ${use24Hour}, pad ${padHours}, seconds ${showSeconds}, AM/PM ${showAmPm}`, () => {
        const date = new Date(2026, 0, 1, hour, 5, 0);
        assert.equal(dateFormats.timeFormat(date, use24Hour, padHours, showSeconds, showAmPm), expected);
    });
}
