.pragma library

// QLocale::MeasurementSystem values; Locale is not reachable from a library script.
var IMPERIAL_US = 1;
var IMPERIAL_UK = 2;

function fahrenheit(unit, measurementSystem) {
    if (unit === "f" || unit === "c")
        return unit === "f";
    return measurementSystem === IMPERIAL_US;
}

function windSpeedUnit(unit, measurementSystem) {
    if (unit === "kmh" || unit === "ms" || unit === "mph")
        return unit;
    return measurementSystem === IMPERIAL_US || measurementSystem === IMPERIAL_UK ? "mph" : "kmh";
}
