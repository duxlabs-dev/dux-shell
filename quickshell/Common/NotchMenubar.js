.pragma library

const MIN_EXTRA = -6;
const MAX_EXTRA = 24;
// Notched MacBook panels have ~19.5 logical px rounded top corners; keep auto edge inset comfortably clear.
const AUTO_HORIZONTAL_INSET = 12;

function isActive(config, cutout) {
    if (!config || !cutout)
        return false;
    if (config.island === true || config.dot === true)
        return false;
    if ((config.position ?? 0) !== 0)
        return false;
    return config.notchBlackout === true;
}

function clampExtra(value) {
    const num = Number(value);
    if (!Number.isFinite(num))
        return 0;
    return Math.max(MIN_EXTRA, Math.min(MAX_EXTRA, num));
}

function snapPx(value, dpr) {
    const s = dpr > 0 ? dpr : 1;
    return Math.round(value * s) / s;
}

function snapEven(value, dpr) {
    const s = dpr > 0 ? dpr : 1;
    return 2 * Math.round(value * s / 2) / s;
}

// Logical bar height aligned to Apple's notch_rows band (bandHeight) plus optional redundancy,
// never shorter than the camera housing glass height (ceil(cutout.height)).
function thickness(config, cutout, dpr) {
    if (!cutout)
        return 0;
    const glassFloor = Math.ceil(cutout.height || 0);
    const bandBase = Math.ceil(cutout.bandHeight > 0 ? cutout.bandHeight : (cutout.height || 0));
    const extra = clampExtra(config?.notchHeightExtra ?? 0);
    return snapPx(Math.max(glassFloor, bandBase + extra), dpr);
}

// Keep widget pills cleanly centered inside the blackout menubar with breathing room.
function widgetThickness(barThickness, defaultWidgetThickness, dpr) {
    const cap = Math.max(20, barThickness - 6);
    const target = Math.min(defaultWidgetThickness > 0 ? defaultWidgetThickness : cap, cap);
    return snapEven(Math.max(20, target), dpr);
}

function horizontalInset(rawInset, autoInset, active) {
    if (rawInset >= 0)
        return Math.max(0, rawInset);
    if (!active)
        return Math.max(0, autoInset);
    return Math.max(autoInset, AUTO_HORIZONTAL_INSET);
}
