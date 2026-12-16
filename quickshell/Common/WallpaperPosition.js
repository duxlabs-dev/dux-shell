.pragma library

var DEFAULT_POS = 50;
var DEFAULT_X = DEFAULT_POS;
var DEFAULT_Y = DEFAULT_POS;
var DEFAULT_SCALE = 1.0;
var MIN_SCALE = 1.0;
var MAX_SCALE = 3.0;
var MAX_ENTRIES = 200;
var MAX_DIMS_ENTRIES = 64;
var MAX_UNDO_STEPS = 20;
var MAX_UNDO_KEYS = 32;
var ASPECT_EPSILON = 0.01;
var _dimsCache = {};

function _finiteNumber(value) {
    return typeof value === "number" && isFinite(value);
}

function _isUnsafeKey(key) {
    return !key || key === "__proto__" || key === "constructor" || key === "prototype";
}

function _hasOwn(obj, key) {
    return !!obj && typeof obj === "object" && Object.prototype.hasOwnProperty.call(obj, key);
}

function _clampNumber(value, min, max, decimals, fallback) {
    if (value === null || value === undefined || typeof value === "boolean" || typeof value === "object")
        return fallback;
    let raw = value;
    if (typeof raw === "string") {
        raw = raw.trim();
        if (!raw)
            return fallback;
    }
    const n = typeof raw === "number" ? raw : Number(raw);
    if (!isFinite(n))
        return fallback;
    const clamped = Math.max(min, Math.min(max, n));
    const factor = Math.pow(10, decimals);
    return Math.round(clamped * factor) / factor;
}

function clamp(value, fallback) {
    const def = _finiteNumber(fallback) ? fallback : DEFAULT_POS;
    return _clampNumber(value, 0, 100, 1, def);
}

function clampScale(value, fallback) {
    const def = _finiteNumber(fallback) ? fallback : DEFAULT_SCALE;
    return _clampNumber(value, MIN_SCALE, MAX_SCALE, 2, def);
}

function isDefault(x, y, scale) {
    return Math.abs(clamp(x, DEFAULT_X) - DEFAULT_X) < 0.05
        && Math.abs(clamp(y, DEFAULT_Y) - DEFAULT_Y) < 0.05
        && Math.abs(clampScale(scale, DEFAULT_SCALE) - DEFAULT_SCALE) < 0.005;
}

function normalizePath(path) {
    if (path === null || path === undefined || typeof path === "boolean" || typeof path === "number")
        return "";
    const raw = "" + path;
    if (!raw.trim())
        return "";
    if (raw.startsWith("/"))
        return raw;
    let clean = raw.trim();
    if (clean.startsWith("#"))
        return "";
    let isFileUrl = false;
    if (clean.startsWith("file://localhost/")) {
        isFileUrl = true;
        clean = clean.slice(16);
    } else if (clean.startsWith("file://")) {
        isFileUrl = true;
        clean = clean.slice(7);
    }
    if (isFileUrl && clean.indexOf("%") !== -1) {
        try {
            clean = decodeURIComponent(clean);
        } catch (e) {
            clean = clean.replace(/%20/g, " ");
        }
    }
    return clean;
}

function isVectorPath(path) {
    if (path === null || path === undefined || typeof path === "boolean" || typeof path === "number")
        return false;
    let raw = "" + path;
    if (!raw.trim())
        return false;
    if (raw.replace(/^\s+/, "").startsWith("file://"))
        raw = raw.trim().split(/[?#]/)[0];
    const clean = normalizePath(raw).toLowerCase();
    return clean.endsWith(".svg") || clean.endsWith(".svgz");
}

function supportsPosition(fillMode) {
    return fillMode === "Fill";
}

function _buildPoint(x, y, scale, keepDefault) {
    const cx = clamp(x, DEFAULT_X);
    const cy = clamp(y, DEFAULT_Y);
    const cs = clampScale(scale, DEFAULT_SCALE);
    if (isDefault(cx, cy, cs)) {
        if (!keepDefault)
            return null;
        return {
            x: DEFAULT_X,
            y: DEFAULT_Y
        };
    }
    const entry = {
        x: cx,
        y: cy
    };
    if (cs > DEFAULT_SCALE + 0.005)
        entry.scale = cs;
    return entry;
}

function _copyPoint(raw, keepDefault) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw))
        return null;
    if (!_finiteNumber(raw.x) && !_finiteNumber(raw.y) && !_finiteNumber(raw.scale))
        return null;
    return _buildPoint(raw.x, raw.y, raw.scale, keepDefault);
}

function _copyEntry(raw) {
    if (!raw || typeof raw !== "object" || Array.isArray(raw))
        return null;
    const entry = {};
    const pt = _copyPoint(raw);
    const hasGlobal = pt !== null;
    if (pt) {
        entry.x = pt.x;
        entry.y = pt.y;
        if (pt.scale !== undefined)
            entry.scale = pt.scale;
    }
    if (raw.monitors && typeof raw.monitors === "object" && !Array.isArray(raw.monitors)) {
        const monitors = {};
        for (const mk of Object.keys(raw.monitors)) {
            if (_isUnsafeKey(mk))
                continue;
            const monEntry = _copyPoint(raw.monitors[mk], hasGlobal);
            if (monEntry)
                monitors[mk] = monEntry;
        }
        if (Object.keys(monitors).length > 0)
            entry.monitors = monitors;
    }
    if (entry.x === undefined && !entry.monitors)
        return null;
    return entry;
}

function _trimMap(map, limit) {
    const keys = Object.keys(map);
    if (keys.length <= limit)
        return map;
    for (const key of keys.slice(0, keys.length - limit))
        delete map[key];
    return map;
}

function _defaultState() {
    return {
        x: DEFAULT_X,
        y: DEFAULT_Y,
        scale: DEFAULT_SCALE
    };
}

function coerceMap(value) {
    if (!value || typeof value !== "object" || Array.isArray(value))
        return {};
    const out = {};
    for (const rawKey of Object.keys(value)) {
        const key = normalizePath(rawKey);
        if (_isUnsafeKey(key))
            continue;
        const entry = _copyEntry(value[rawKey]);
        if (!entry)
            continue;
        if (_hasOwn(out, key))
            delete out[key];
        out[key] = entry;
    }
    return _trimMap(out, MAX_ENTRIES);
}

function resolve(map, path, monitorKeys, perMonitor) {
    const key = normalizePath(path);
    if (_isUnsafeKey(key) || !_hasOwn(map, key))
        return _defaultState();
    const entry = map[key];
    if (!entry || typeof entry !== "object")
        return _defaultState();
    if (perMonitor && entry.monitors && typeof entry.monitors === "object" && Array.isArray(monitorKeys)) {
        for (const mk of monitorKeys) {
            if (_isUnsafeKey(mk) || !_hasOwn(entry.monitors, mk))
                continue;
            const m = entry.monitors[mk];
            if (m && typeof m === "object") {
                return {
                    x: clamp(m.x, DEFAULT_X),
                    y: clamp(m.y, DEFAULT_Y),
                    scale: clampScale(m.scale, DEFAULT_SCALE)
                };
            }
        }
    }
    if (entry.x !== undefined || entry.y !== undefined || entry.scale !== undefined) {
        return {
            x: clamp(entry.x, DEFAULT_X),
            y: clamp(entry.y, DEFAULT_Y),
            scale: clampScale(entry.scale, DEFAULT_SCALE)
        };
    }
    return _defaultState();
}

function update(map, path, x, y, monitorId, replaceMonitorKeys, perMonitor, scale) {
    const key = normalizePath(path);
    const base = (map && typeof map === "object" && !Array.isArray(map)) ? map : {};
    if (_isUnsafeKey(key))
        return base;

    const next = {};
    for (const k of Object.keys(base)) {
        if (k === key || _isUnsafeKey(k))
            continue;
        next[k] = base[k];
    }

    const entry = _hasOwn(base, key) ? (_copyEntry(base[key]) || {}) : {};

    if (perMonitor) {
        if (_isUnsafeKey(monitorId))
            return base;
        const monPt = _buildPoint(x, y, scale, entry.x !== undefined);
        const skip = {};
        skip[monitorId] = true;
        if (Array.isArray(replaceMonitorKeys)) {
            for (const rk of replaceMonitorKeys) {
                if (!_isUnsafeKey(rk))
                    skip[rk] = true;
            }
        }
        const monitors = {};
        if (entry.monitors) {
            for (const mk of Object.keys(entry.monitors)) {
                if (!_isUnsafeKey(mk) && !_hasOwn(skip, mk))
                    monitors[mk] = entry.monitors[mk];
            }
        }
        if (monPt)
            monitors[monitorId] = monPt;
        if (Object.keys(monitors).length > 0)
            entry.monitors = monitors;
        else
            delete entry.monitors;
    } else {
        const pt = _buildPoint(x, y, scale);
        if (pt) {
            entry.x = pt.x;
            entry.y = pt.y;
            if (pt.scale !== undefined)
                entry.scale = pt.scale;
            else
                delete entry.scale;
        } else {
            delete entry.x;
            delete entry.y;
            delete entry.scale;
            if (entry.monitors) {
                const monitors = {};
                for (const mk of Object.keys(entry.monitors)) {
                    const m = entry.monitors[mk];
                    if (!_isUnsafeKey(mk) && m && !isDefault(m.x, m.y, m.scale))
                        monitors[mk] = m;
                }
                if (Object.keys(monitors).length > 0)
                    entry.monitors = monitors;
                else
                    delete entry.monitors;
            }
        }
    }

    if (entry.x !== undefined || entry.monitors)
        next[key] = entry;

    return _trimMap(next, MAX_ENTRIES);
}

function reset(map, path, monitorId, replaceMonitorKeys, perMonitor) {
    return update(map, path, DEFAULT_X, DEFAULT_Y, monitorId, replaceMonitorKeys, perMonitor, DEFAULT_SCALE);
}

function overflowAxis(imgW, imgH, viewW, viewH, zoomScale) {
    if (!_finiteNumber(imgW) || !_finiteNumber(imgH) || !_finiteNumber(viewW) || !_finiteNumber(viewH))
        return "none";
    if (imgW <= 0 || imgH <= 0 || viewW <= 0 || viewH <= 0)
        return "none";
    if (clampScale(zoomScale, DEFAULT_SCALE) > DEFAULT_SCALE + 0.005)
        return "both";
    const imgAspect = imgW / imgH;
    const viewAspect = viewW / viewH;
    if (imgAspect > viewAspect + ASPECT_EPSILON)
        return "x";
    if (imgAspect < viewAspect - ASPECT_EPSILON)
        return "y";
    return "none";
}

function _cappedSize(w, h, cap) {
    const maxDim = Math.max(w, h);
    if (maxDim > cap) {
        const ratio = cap / maxDim;
        w *= ratio;
        h *= ratio;
    }
    return {
        width: Math.max(1, Math.round(w)),
        height: Math.max(1, Math.round(h))
    };
}

function stageGeometry(imgW, imgH, viewW, viewH, posX, posY, fillMode, dpr, maxTex, zoomScale) {
    const scaleDpr = (_finiteNumber(dpr) && dpr > 0) ? dpr : 1;
    const cap = (_finiteNumber(maxTex) && maxTex > 0) ? maxTex : 8192;
    const safeW = (_finiteNumber(viewW) && viewW > 0) ? viewW : 0;
    const safeH = (_finiteNumber(viewH) && viewH > 0) ? viewH : 0;
    const fallbackW = safeW > 0 ? safeW : 1920;
    const fallbackH = safeH > 0 ? safeH : 1080;
    const z = clampScale(zoomScale, DEFAULT_SCALE);

    if (safeW <= 0 || safeH <= 0 || !supportsPosition(fillMode) || overflowAxis(imgW, imgH, safeW, safeH, z) === "none") {
        const base = _cappedSize(fallbackW * scaleDpr, fallbackH * scaleDpr, cap);
        return {
            custom: false,
            x: 0,
            y: 0,
            width: safeW,
            height: safeH,
            sourceWidth: base.width,
            sourceHeight: base.height
        };
    }

    const scale = Math.max(safeW / imgW, safeH / imgH) * z;
    const paintedW = imgW * scale;
    const paintedH = imgH * scale;
    const x = (safeW - paintedW) * (clamp(posX, DEFAULT_X) / 100.0) || 0;
    const y = (safeH - paintedH) * (clamp(posY, DEFAULT_Y) / 100.0) || 0;
    const dec = _cappedSize(paintedW * scaleDpr, paintedH * scaleDpr, cap);

    return {
        custom: true,
        x: x,
        y: y,
        width: paintedW,
        height: paintedH,
        sourceWidth: dec.width,
        sourceHeight: dec.height
    };
}

function cacheDimensions(path, width, height) {
    const key = normalizePath(path);
    if (_isUnsafeKey(key) || !_finiteNumber(width) || !_finiteNumber(height) || width <= 0 || height <= 0)
        return false;
    const existing = _hasOwn(_dimsCache, key) ? _dimsCache[key] : null;
    if (existing) {
        const sameAspect = Math.abs((width / height) - (existing.width / existing.height)) <= ASPECT_EPSILON;
        if (sameAspect && Math.max(width, height) < Math.max(existing.width, existing.height))
            return false;
        if (existing.width === width && existing.height === height)
            return false;
        delete _dimsCache[key];
    }
    _dimsCache[key] = {
        width: width,
        height: height
    };
    _trimMap(_dimsCache, MAX_DIMS_ENTRIES);
    return true;
}

function cachedDimensions(path) {
    const key = normalizePath(path);
    if (_isUnsafeKey(key) || !_hasOwn(_dimsCache, key))
        return null;
    return {
        width: _dimsCache[key].width,
        height: _dimsCache[key].height
    };
}

function clearDimensionsCache() {
    _dimsCache = {};
}

function isLiveTarget(live, path, monitorKeys, perMonitor) {
    const key = normalizePath(path);
    if (_isUnsafeKey(key) || !live || typeof live !== "object" || normalizePath(live.path) !== key)
        return false;
    if (!perMonitor)
        return true;
    if (!Array.isArray(live.monitorKeys) || !Array.isArray(monitorKeys))
        return false;
    for (const mk of monitorKeys) {
        if (!_isUnsafeKey(mk) && live.monitorKeys.indexOf(mk) !== -1)
            return true;
    }
    return false;
}

function resolveWithLive(map, live, path, monitorKeys, perMonitor) {
    if (isLiveTarget(live, path, monitorKeys, perMonitor)) {
        return {
            x: clamp(live.x, DEFAULT_X),
            y: clamp(live.y, DEFAULT_Y),
            scale: clampScale(live.scale, DEFAULT_SCALE)
        };
    }
    return resolve(map, path, monitorKeys, perMonitor);
}

function dragDelta(startPos, deltaPx, paintedSize, viewSize, snapCenterThreshold, snapCenterPx) {
    const base = clamp(startPos, DEFAULT_POS);
    if (!_finiteNumber(deltaPx) || !_finiteNumber(paintedSize) || !_finiteNumber(viewSize) || paintedSize <= viewSize + 0.5)
        return base;
    const overflow = paintedSize - viewSize;
    const next = clamp(base - (deltaPx / overflow) * 100.0, base);
    const minPct = (_finiteNumber(snapCenterThreshold) && snapCenterThreshold > 0) ? snapCenterThreshold : 0;
    const pxPct = (_finiteNumber(snapCenterPx) && snapCenterPx > 0) ? Math.min(8, (snapCenterPx / overflow) * 100.0) : 0;
    const snapThreshold = Math.max(minPct, pxPct);
    if (snapThreshold > 0 && Math.abs(next - DEFAULT_POS) <= snapThreshold)
        return DEFAULT_POS;
    return next;
}

function sameState(a, b) {
    if (!a || !b)
        return false;
    return Math.abs(clamp(a.x, DEFAULT_X) - clamp(b.x, DEFAULT_X)) < 0.05
        && Math.abs(clamp(a.y, DEFAULT_Y) - clamp(b.y, DEFAULT_Y)) < 0.05
        && Math.abs(clampScale(a.scale, DEFAULT_SCALE) - clampScale(b.scale, DEFAULT_SCALE)) < 0.005;
}

function historyKey(path, monitorId, perMonitor) {
    const key = normalizePath(path);
    if (_isUnsafeKey(key))
        return "";
    if (perMonitor)
        return !_isUnsafeKey(monitorId) ? (monitorId + "::" + key) : "";
    return key;
}

function pushUndo(stack, key, state) {
    const base = (stack && typeof stack === "object" && !Array.isArray(stack)) ? stack : {};
    if (_isUnsafeKey(key) || !state || typeof state !== "object" || Array.isArray(state))
        return base;
    const snap = {
        x: clamp(state.x, DEFAULT_X),
        y: clamp(state.y, DEFAULT_Y),
        scale: clampScale(state.scale, DEFAULT_SCALE)
    };
    const existing = (_hasOwn(base, key) && Array.isArray(base[key])) ? base[key] : [];
    if (existing.length > 0 && sameState(existing[existing.length - 1], snap))
        return base;
    const list = existing.concat([snap]).slice(-MAX_UNDO_STEPS);
    const next = Object.assign({}, base);
    if (_hasOwn(next, key))
        delete next[key];
    next[key] = list;
    return _trimMap(next, MAX_UNDO_KEYS);
}

function popUndo(stack, key) {
    const base = (stack && typeof stack === "object" && !Array.isArray(stack)) ? stack : {};
    if (_isUnsafeKey(key) || !_hasOwn(base, key) || !Array.isArray(base[key]) || base[key].length === 0) {
        return {
            state: null,
            stack: base
        };
    }
    const list = base[key].slice();
    const state = list.pop();
    const next = Object.assign({}, base);
    if (list.length > 0)
        next[key] = list;
    else
        delete next[key];
    return {
        state: state,
        stack: next
    };
}

function hasUndo(stack, key) {
    return !!(!_isUnsafeKey(key) && _hasOwn(stack, key) && Array.isArray(stack[key]) && stack[key].length > 0);
}
