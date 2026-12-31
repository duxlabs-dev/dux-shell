.pragma library

const MIN_EXTRA = -6;
const MAX_EXTRA = 24;
const MIN_CORNER_RADIUS = 4;
const MAX_CORNER_RADIUS = 32;
const DEFAULT_CORNER_RADIUS = 14;
const CORNER_BLEED = 1;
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

function cornersActive(config, cutout) {
    if (!isActive(config, cutout))
        return false;
    if (config.enabled === false || config.visible === false)
        return false;
    return config.notchScreenCorners !== false;
}

function clampExtra(value) {
    const num = Number(value);
    if (!Number.isFinite(num))
        return 0;
    return Math.max(MIN_EXTRA, Math.min(MAX_EXTRA, num));
}

function clampCornerRadius(value) {
    const num = Number(value);
    if (!Number.isFinite(num))
        return DEFAULT_CORNER_RADIUS;
    return Math.max(MIN_CORNER_RADIUS, Math.min(MAX_CORNER_RADIUS, num));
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

function cornerRadius(config, dpr) {
    return snapPx(clampCornerRadius(config?.notchCornerRadius ?? DEFAULT_CORNER_RADIUS), dpr);
}

function topCornerRadius(config, cutout, dpr) {
    if (!cornersActive(config, cutout))
        return 0;
    return cornerRadius(config, dpr);
}

// Concave quarter-circle SVG path with outer bleed (default 1 logical px) so outer edges
// and the top-bar join stay strictly solid without subpixel antialiasing seams.
function cornerSvgPath(corner, radius, bleed) {
    const r = Math.max(0, Number(radius) || 0);
    if (r <= 0)
        return "";
    const b = Math.max(0, bleed === undefined ? CORNER_BLEED : (Number(bleed) || 0));
    const s = r + b;
    switch (corner) {
    case "topLeft":
        return `M 0 ${s} L 0 0 L ${s} 0 L ${s} ${b} A ${r} ${r} 0 0 0 ${b} ${s} Z`;
    case "topRight":
        return `M ${s} ${s} L ${s} 0 L 0 0 L 0 ${b} A ${r} ${r} 0 0 1 ${r} ${s} Z`;
    case "bottomLeft":
        return `M 0 0 L 0 ${s} L ${s} ${s} L ${s} ${r} A ${r} ${r} 0 0 1 ${b} 0 Z`;
    case "bottomRight":
        return `M 0 ${s} L ${s} ${s} L ${s} 0 L ${r} 0 A ${r} ${r} 0 0 1 0 ${r} Z`;
    default:
        return "";
    }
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
