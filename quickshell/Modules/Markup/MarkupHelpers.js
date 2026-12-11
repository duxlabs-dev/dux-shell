.pragma library

function distanceToSegment(p, a, b) {
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const len2 = dx * dx + dy * dy;
    const t = len2 === 0 ? 0 : Math.max(0, Math.min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2));
    return Math.hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy));
}

function rectOutline(a, b) {
    return [a, { x: b.x, y: a.y }, b, { x: a.x, y: b.y }, a];
}

function inBox(p, a, b, tolerance) {
    return p.x >= Math.min(a.x, b.x) - tolerance && p.x <= Math.max(a.x, b.x) + tolerance && p.y >= Math.min(a.y, b.y) - tolerance && p.y <= Math.max(a.y, b.y) + tolerance;
}

function isBox(type) {
    return type === "rect" || type === "redact" || type === "pixelate" || type === "zoom";
}

function stampRadius(shape, viewScale) {
    return Math.max(10 / (viewScale || 1), (shape.width || 1) * 3.5);
}

function nextStampNumber(shapes) {
    return shapes.reduce((n, s) => s.type === "stamp" ? Math.max(n, s.number || 0) : n, 0) + 1;
}

function outline(shape, viewScale) {
    const pts = shape.points;
    if (!pts)
        return [];
    if (shape.type === "zoom" && pts.length === 4)
        return rectOutline(pts[0], pts[1]).concat(rectOutline(pts[2], pts[3]));
    if (isBox(shape.type))
        return rectOutline(pts[0], pts[pts.length - 1]);
    if (shape.type === "arrow") {
        const a = pts[0];
        const b = pts[pts.length - 1];
        const dx = b.x - a.x;
        const dy = b.y - a.y;
        const len = Math.hypot(dx, dy);
        if (len <= 0)
            return [a, b];
        const spread = Math.PI / 7;
        const headLen = Math.max(15 / (viewScale || 1), (shape.width || 1) * 4);
        const offset = headLen * Math.cos(spread);
        const shaftLen = Math.max(0, len - offset);
        const angle = Math.atan2(dy, dx);
        const endX = a.x + shaftLen * Math.cos(angle);
        const endY = a.y + shaftLen * Math.sin(angle);
        return [a, { x: endX, y: endY }];
    }
    return pts;
}

function smoothSvgPath(pts) {
    if (!pts || pts.length === 0)
        return "";
    if (pts.length === 1)
        return `M ${pts[0].x} ${pts[0].y} L ${pts[0].x + 0.001} ${pts[0].y}`;
    if (pts.length === 2)
        return `M ${pts[0].x} ${pts[0].y} L ${pts[1].x} ${pts[1].y}`;
    let d = `M ${pts[0].x} ${pts[0].y}`;
    for (let i = 1; i < pts.length - 1; i++) {
        const mx = (pts[i].x + pts[i + 1].x) / 2;
        const my = (pts[i].y + pts[i + 1].y) / 2;
        d += ` Q ${pts[i].x} ${pts[i].y} ${mx} ${my}`;
    }
    const last = pts[pts.length - 1];
    d += ` L ${last.x} ${last.y}`;
    return d;
}

function svgPath(shape, viewScale) {
    if (!shape || !shape.points || shape.points.length === 0)
        return "";
    if (shape.type === "pen")
        return smoothSvgPath(shape.points);
    if (shape.type === "zoom") {
        const seg = zoomConnector(shape);
        return seg.length ? `M ${seg[0].x} ${seg[0].y} L ${seg[1].x} ${seg[1].y}` : "";
    }
    const pts = outline(shape, viewScale);
    if (!pts || pts.length === 0)
        return "";
    if (pts.length === 1)
        return `M ${pts[0].x} ${pts[0].y} L ${pts[0].x + 0.001} ${pts[0].y}`;
    return `M ${pts[0].x} ${pts[0].y}` + pts.slice(1).map(p => ` L ${p.x} ${p.y}`).join("");
}

function hits(shape, p, tolerance, viewScale) {
    if (shape.type === "text")
        return p.x >= shape.x - tolerance && p.x <= shape.x + shape.w + tolerance && p.y >= shape.y - tolerance && p.y <= shape.y + shape.h + tolerance;
    if (shape.type === "stamp") {
        const c = shape.points?.[0];
        return !!c && Math.hypot(p.x - c.x, p.y - c.y) <= stampRadius(shape, viewScale) + tolerance;
    }
    if (shape.type === "redact" || shape.type === "pixelate") {
        const pts = shape.points;
        return !!pts && pts.length >= 2 && inBox(p, pts[0], pts[pts.length - 1], tolerance);
    }
    const isZoomed = shape.type === "zoom" && shape.points?.length === 4;
    if (isZoomed && inBox(p, shape.points[2], shape.points[3], tolerance))
        return true;
    const pts = isZoomed ? rectOutline(shape.points[0], shape.points[1]) : outline(shape, viewScale);
    const reach = (shape.width || 1) / 2 + tolerance;
    for (let i = 1; i < pts.length; i++) {
        if (distanceToSegment(p, pts[i - 1], pts[i]) <= reach)
            return true;
    }
    return pts.length === 1 && Math.hypot(p.x - pts[0].x, p.y - pts[0].y) <= reach;
}

function shapeBounds(shape, viewScale, defaultFontSize) {
    if (!shape)
        return null;
    const scale = viewScale || 1;
    if (shape.type === "text") {
        const pad = 4 / scale;
        return {
            x: shape.x - pad,
            y: shape.y - pad,
            width: (shape.w || 0) + pad * 2,
            height: (shape.h || (shape.size || defaultFontSize || 16)) + pad * 2
        };
    }
    if (shape.type === "stamp") {
        const c = shape.points?.[0];
        if (!c)
            return null;
        const r = stampRadius(shape, scale) + 4 / scale;
        return { x: c.x - r, y: c.y - r, width: r * 2, height: r * 2 };
    }
    const pts = outline(shape, scale);
    if (!pts || pts.length === 0)
        return null;
    let minX = pts[0].x;
    let maxX = pts[0].x;
    let minY = pts[0].y;
    let maxY = pts[0].y;
    for (let i = 1; i < pts.length; i++) {
        minX = Math.min(minX, pts[i].x);
        maxX = Math.max(maxX, pts[i].x);
        minY = Math.min(minY, pts[i].y);
        maxY = Math.max(maxY, pts[i].y);
    }
    const pad = (((shape.width || 1) / 2) + 4) / scale;
    return {
        x: minX - pad,
        y: minY - pad,
        width: Math.max(1, maxX - minX + pad * 2),
        height: Math.max(1, maxY - minY + pad * 2)
    };
}

function translateShape(shape, dx, dy) {
    if (!shape)
        return shape;
    if (shape.type === "text") {
        return Object.assign({}, shape, {
            x: shape.x + dx,
            y: shape.y + dy
        });
    }
    if (!shape.points)
        return shape;
    const newPts = shape.points.map(pt => ({ x: pt.x + dx, y: pt.y + dy }));
    return Object.assign({}, shape, {
        points: newPts
    });
}

function resizeShape(shape, origBox, newBox, defaultFontSize) {
    if (!shape || !origBox || !newBox || origBox.width <= 0 || origBox.height <= 0 || newBox.width <= 0 || newBox.height <= 0)
        return shape;
    const scaleX = newBox.width / origBox.width;
    const scaleY = newBox.height / origBox.height;

    if (shape.type === "text") {
        const relX = (shape.x - origBox.x) * scaleX;
        const relY = (shape.y - origBox.y) * scaleY;
        const newSize = Math.max(8, (shape.size || defaultFontSize || 16) * Math.min(scaleX, scaleY));
        return Object.assign({}, shape, {
            x: newBox.x + relX,
            y: newBox.y + relY,
            size: newSize,
            w: (shape.w || 0) * scaleX,
            h: (shape.h || 0) * scaleY
        });
    }

    if (!shape.points)
        return shape;

    const newPts = shape.points.map(pt => {
        const relX = (pt.x - origBox.x) * scaleX;
        const relY = (pt.y - origBox.y) * scaleY;
        return { x: newBox.x + relX, y: newBox.y + relY };
    });

    return Object.assign({}, shape, {
        points: newPts,
        width: shape.type === "stamp" ? (shape.width || 1) * Math.min(scaleX, scaleY) : shape.width
    });
}

function arrowHead(shape, viewScale) {
    const a = shape.points[0];
    const b = shape.points[shape.points.length - 1];
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    if (Math.hypot(dx, dy) <= 0)
        return [];
    const angle = Math.atan2(dy, dx);
    const headLength = Math.max(15 / (viewScale || 1), (shape.width || 1) * 4);
    const spreadAngle = Math.PI / 7;
    const strokeWidth = shape.width || 1;

    const tipRadius = Math.max(1.5, Math.min(strokeWidth * 0.5, headLength * 0.15));
    const sinHalf = Math.sin(spreadAngle);
    const tipApexInset = tipRadius * (1 / sinHalf - 1);
    const effectiveTipX = b.x + tipApexInset * Math.cos(angle);
    const effectiveTipY = b.y + tipApexInset * Math.sin(angle);

    const v1 = { x: effectiveTipX, y: effectiveTipY };
    const v2 = { x: b.x - headLength * Math.cos(angle - spreadAngle), y: b.y - headLength * Math.sin(angle - spreadAngle) };
    const v3 = { x: b.x - headLength * Math.cos(angle + spreadAngle), y: b.y - headLength * Math.sin(angle + spreadAngle) };

    return [v1, v2, v3, v1];
}

function snapPointToAngle(point, fixed) {
    const dx = point.x - fixed.x;
    const dy = point.y - fixed.y;
    const length = Math.hypot(dx, dy);
    if (length === 0)
        return point;
    const snapStep = Math.PI / 12;
    const angle = Math.atan2(dy, dx);
    const snapped = Math.round(angle / snapStep) * snapStep;
    return { x: fixed.x + length * Math.cos(snapped), y: fixed.y + length * Math.sin(snapped) };
}

function constrainSquarePoint(start, point) {
    if (!start || !point)
        return point || { x: 0, y: 0 };
    const dx = point.x - start.x;
    const dy = point.y - start.y;
    const size = Math.max(Math.abs(dx), Math.abs(dy));
    const sx = dx < 0 ? -1 : 1;
    const sy = dy < 0 ? -1 : 1;
    return { x: start.x + sx * size, y: start.y + sy * size };
}

function normalizedRect(a, b, boundaryWidth, boundaryHeight) {
    const x1 = Math.max(0, Math.min(a.x, b.x));
    const y1 = Math.max(0, Math.min(a.y, b.y));
    const x2 = boundaryWidth ? Math.min(boundaryWidth, Math.max(a.x, b.x)) : Math.max(a.x, b.x);
    const y2 = boundaryHeight ? Math.min(boundaryHeight, Math.max(a.y, b.y)) : Math.max(a.y, b.y);
    return { x: x1, y: y1, width: Math.max(0, x2 - x1), height: Math.max(0, y2 - y1) };
}

// Places the magnified copy of the a-b region diagonally beside it, toward the middle of area.
function zoomPoints(a, b, maxFactor, area, margin) {
    const x1 = Math.min(a.x, b.x);
    const y1 = Math.min(a.y, b.y);
    const x2 = Math.max(a.x, b.x);
    const y2 = Math.max(a.y, b.y);
    const factor = Math.max(1, Math.min(maxFactor, (area.width - margin * 2) / (x2 - x1), (area.height - margin * 2) / (y2 - y1)));
    const w = (x2 - x1) * factor;
    const h = (y2 - y1) * factor;
    let x = area.x + area.width / 2 >= (x1 + x2) / 2 ? x2 + margin : x1 - w - margin;
    let y = area.y + area.height / 2 >= (y1 + y2) / 2 ? y2 + margin : y1 - h - margin;
    x = Math.max(area.x + margin, Math.min(x, area.x + area.width - w - margin));
    y = Math.max(area.y + margin, Math.min(y, area.y + area.height - h - margin));
    return [{ x: x1, y: y1 }, { x: x2, y: y2 }, { x: x, y: y }, { x: x + w, y: y + h }];
}

function translateZoomView(shape, dx, dy) {
    if (shape?.type !== "zoom" || shape.points?.length !== 4)
        return shape;
    const pts = shape.points;
    return Object.assign({}, shape, {
        points: [pts[0], pts[1], { x: pts[2].x + dx, y: pts[2].y + dy }, { x: pts[3].x + dx, y: pts[3].y + dy }]
    });
}

function zoomFactor(shape) {
    const pts = shape.points;
    const sourceWidth = Math.abs(pts[1].x - pts[0].x);
    return sourceWidth > 0 ? Math.abs(pts[3].x - pts[2].x) / sourceWidth : 1;
}

// Rescales the magnified copy about its center.
function withZoomFactor(shape, factor) {
    const pts = shape.points;
    const cx = (pts[2].x + pts[3].x) / 2;
    const cy = (pts[2].y + pts[3].y) / 2;
    const halfW = Math.abs(pts[1].x - pts[0].x) * factor / 2;
    const halfH = Math.abs(pts[1].y - pts[0].y) * factor / 2;
    return Object.assign({}, shape, {
        points: [pts[0], pts[1], { x: cx - halfW, y: cy - halfH }, { x: cx + halfW, y: cy + halfH }]
    });
}

function boxEdgeToward(c, halfW, halfH, dx, dy) {
    const t = Math.min(dx ? halfW / Math.abs(dx) : Infinity, dy ? halfH / Math.abs(dy) : Infinity);
    return { x: c.x + dx * t, y: c.y + dy * t };
}

// Joins the facing edges of the source and the magnified copy; empty while they overlap.
function zoomConnector(shape) {
    const pts = shape.points;
    if (!pts || pts.length !== 4)
        return [];
    const s = { x: (pts[0].x + pts[1].x) / 2, y: (pts[0].y + pts[1].y) / 2 };
    const v = { x: (pts[2].x + pts[3].x) / 2, y: (pts[2].y + pts[3].y) / 2 };
    const dx = v.x - s.x;
    const dy = v.y - s.y;
    if (!dx && !dy)
        return [];
    const from = boxEdgeToward(s, Math.abs(pts[1].x - pts[0].x) / 2, Math.abs(pts[1].y - pts[0].y) / 2, dx, dy);
    const to = boxEdgeToward(v, Math.abs(pts[3].x - pts[2].x) / 2, Math.abs(pts[3].y - pts[2].y) / 2, -dx, -dy);
    if ((to.x - from.x) * dx + (to.y - from.y) * dy <= 0)
        return [];
    return [from, to];
}
