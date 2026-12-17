.pragma library
.import "./Format.js" as Format
.import "../DCommon/Common/settings/SharedSettingsSpec.js" as Shared

var DEFAULT_DATE = Shared.DEFAULT_DATE_FORMAT;

var PRESETS = ["ddd d", "ddd MMM d", "MMM d", "M/d", "d/M", "ddd d MMM yyyy", "yyyy-MM-dd", "dddd, MMMM d"];

function isCustom(format) {
    return !!format && PRESETS.indexOf(format) < 0;
}

// labels holds one translated label per PRESETS entry; translations stay in QML so the extractor sees them.
function labelFor(format, labels, defaultLabel, customLabel) {
    if (!format)
        return defaultLabel;
    const index = PRESETS.indexOf(format);
    return index >= 0 ? labels[index] : customLabel + ": " + format;
}

// undefined means the label names no preset, i.e. the custom entry.
function formatFor(label, labels, defaultLabel) {
    if (label === defaultLabel)
        return "";
    const index = labels.indexOf(label);
    return index >= 0 ? PRESETS[index] : undefined;
}

// Day names from Sunday, capitalized for menus. Local noon, since a UTC midnight is the day before west of UTC.
function dayNames(locale) {
    const names = [];
    for (let i = 0; i < 7; i++) {
        names.push(Format.capitalize(new Date(2026, 2, 1 + i, 12, 0, 0).toLocaleDateString(locale, "dddd")));
    }
    return names;
}

// Qt's h runs 0-23 unless the format has AP, so a 12-hour time without AM/PM takes its hour as a literal.
function timeFormat(date, use24Hour, padHours, showSeconds, showAmPm) {
    const seconds = showSeconds ? ":ss" : "";
    if (use24Hour)
        return "hh:mm" + seconds;
    if (showAmPm)
        return (padHours ? "hh" : "h") + ":mm" + seconds + " AP";
    const hour = String(date.getHours() % 12 || 12);
    return "'" + (padHours ? hour.padStart(2, "0") : hour) + "':mm" + seconds;
}
