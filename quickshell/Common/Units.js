.pragma library
.import "../DCommon/Common/settings/SharedSettingsSpec.js" as Shared

// QLocale::MeasurementSystem values; Locale is not reachable from a library script.
var IMPERIAL_US = 1;
var IMPERIAL_UK = 2;

function fahrenheit(unit, measurementSystem) {
    return Shared.fahrenheit(unit, measurementSystem);
}

function windSpeedUnit(unit, measurementSystem) {
    if (unit === "kmh" || unit === "ms" || unit === "mph")
        return unit;
    return measurementSystem === IMPERIAL_US || measurementSystem === IMPERIAL_UK ? "mph" : "kmh";
}
