.pragma library

// The color pickers emit a QML color value, while settings store hex strings. Earlier builds
// wrote the value object itself, so accept that shape too and recover the color from it.
function stringify(value) {
    if (typeof value === "string")
        return value;
    if (!value || typeof value !== "object")
        return "";
    if (!["r", "g", "b"].every(name => Number.isFinite(Number(value[name]))))
        return "";
    const hex = name => {
        const number = Number(value[name]);
        const channel = Number.isFinite(number) ? Math.max(0, Math.min(1, number)) : 0;
        return Math.round(channel * 255).toString(16).padStart(2, "0");
    };
    const alpha = Number.isFinite(Number(value.a)) ? Math.max(0, Math.min(1, Number(value.a))) : 1;
    const alphaChannel = Math.round(alpha * 255);
    return "#" + (alphaChannel < 255 ? alphaChannel.toString(16).padStart(2, "0") : "") + hex("r") + hex("g") + hex("b");
}
