.pragma library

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
