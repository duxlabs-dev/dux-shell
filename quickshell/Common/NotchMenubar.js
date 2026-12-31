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

function relativeLuminance(color) {
    if (!color || color.r === undefined)
        return 0;
    const linear = v => v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4);
    return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b);
}

function contrastRatio(a, b) {
    const la = relativeLuminance(a);
    const lb = relativeLuminance(b);
    return (Math.max(la, lb) + 0.05) / (Math.min(la, lb) + 0.05);
}

function colorsClose(a, b, tolerance) {
    if (!a || !b || a.r === undefined || b.r === undefined)
        return false;
    const eps = tolerance !== undefined ? tolerance : 0.04;
    return Math.abs(a.r - b.r) <= eps && Math.abs(a.g - b.g) <= eps && Math.abs(a.b - b.b) <= eps;
}

const PURE_BLACK = { r: 0, g: 0, b: 0, a: 1 };

function liftToBlackFallback(color, minRatio) {
    const target = minRatio !== undefined ? minRatio : 4.5;
    let low = 0;
    let high = 1;
    let best = { r: 1, g: 1, b: 1, a: color.a ?? 1 };
    for (let i = 0; i < 8; i++) {
        const mid = (low + high) / 2;
        const candidate = {
            r: color.r + (1 - color.r) * mid,
            g: color.g + (1 - color.g) * mid,
            b: color.b + (1 - color.b) * mid,
            a: color.a ?? 1
        };
        if (contrastRatio(candidate, PURE_BLACK) >= target) {
            best = candidate;
            high = mid;
        } else {
            low = mid;
        }
    }
    return best;
}

// Remaps low-contrast light-mode foreground colors to readable counterparts on a pure-black notch bar.
// Returns null when the input is transparent or already readable without remapping.
function adaptColorForBlack(color, palette, liftColor, minRatio) {
    if (!color || color.r === undefined)
        return null;
    const alpha = color.a === undefined ? 1 : color.a;
    if (alpha <= 0.001)
        return null;
    const target = minRatio !== undefined ? minRatio : 4.5;
    if (palette) {
        const pairs = [
            [palette.surfaceText, palette.notchSurfaceText],
            [palette.surfaceVariantText, palette.notchSurfaceVariantText],
            [palette.primary, palette.notchPrimary],
            [palette.secondary, palette.notchSecondary],
            [palette.tertiary, palette.notchTertiary],
            [palette.error, palette.notchError],
            [palette.warning, palette.notchWarning],
            [palette.info, palette.notchInfo],
            [palette.outline, palette.notchOutline],
            [palette.outlineVariant, palette.notchOutline]
        ];
        for (let i = 0; i < pairs.length; i++) {
            const source = pairs[i][0];
            const mapped = pairs[i][1];
            if (!source || !mapped || !colorsClose(color, source))
                continue;
            if (colorsClose(color, mapped, 0.01))
                return null;
            return { r: mapped.r, g: mapped.g, b: mapped.b, a: alpha };
        }
    }
    if (contrastRatio(color, PURE_BLACK) >= target)
        return null;
    const lifted = typeof liftColor === "function" ? liftColor(color) : liftToBlackFallback(color, target);
    if (!lifted || colorsClose(color, lifted, 0.01))
        return null;
    return { r: lifted.r, g: lifted.g, b: lifted.b, a: alpha };
}
