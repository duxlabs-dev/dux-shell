.pragma library

var _MEDIA_SUFFIX_RE = /\s+(?:[-|—–]\s+(?:youtube\s+music|youtube|mozilla\s+firefox|zen\s+browser)|\|\s+(?:spotify|soundcloud|twitch))\s*$/i;
var _YOUTUBE_ROOT_RE = /^https?:\/\/(www\.)?youtube\.com\/?($|\?|#)/i;
var _GENERIC_ICON_PREFIX_RE = /^(?:audio|applications|multimedia)-/i;

function _hasOwn(map, key) {
    return Object.prototype.hasOwnProperty.call(map, key);
}

var _GENERIC_RDNS_TAILS = {
    "client": true,
    "desktop": true,
    "app": true,
    "player": true,
    "browser": true
};

var _QUALIFIED_RDNS_TAILS = {
    "music": true,
    "web": true,
    "audio": true,
    "video": true,
    "media": true
};

var _RDNS_ROOTS = {
    "com": true,
    "org": true,
    "net": true,
    "io": true,
    "dev": true,
    "app": true,
    "me": true,
    "uk": true,
    "de": true,
    "fr": true,
    "nl": true,
    "freedesktop": true,
    "github": true,
    "gitlab": true,
    "codeberg": true,
    "sourceforge": true
};

var _STRICT_GENERIC_TOKENS = {
    "audio": true,
    "player": true,
    "client": true,
    "browser": true,
    "desktop": true,
    "app": true
};

var _GENERIC_WORD_TOKENS = {
    "music": true,
    "web": true,
    "audio": true,
    "player": true,
    "client": true,
    "browser": true,
    "desktop": true,
    "app": true
};

function mprisKey(playerOrKey) {
    if (playerOrKey === null || playerOrKey === undefined || playerOrKey === "")
        return "";
    const raw = typeof playerOrKey === "object"
        ? String(playerOrKey.dbusName || playerOrKey.key || playerOrKey.identity || "")
        : String(playerOrKey);
    return raw ? "mpris:" + raw : "";
}

function isYoutubeHoverPreview(player) {
    if (!player)
        return false;
    const id = String(player.identity || "").toLowerCase();
    const desktop = ("desktopEntry" in player && player.desktopEntry) ? String(player.desktopEntry).toLowerCase() : "";
    if (!id.includes("firefox") && !id.includes("zen") && !desktop.includes("firefox") && !desktop.includes("zen"))
        return false;
    const url = String(player.url !== undefined ? player.url : (player.metadata?.["xesam:url"] || ""));
    return _YOUTUBE_ROOT_RE.test(url);
}

function stripMediaTitleSuffix(title) {
    let text = String(title || "").trim();
    while (text) {
        const next = text.replace(_MEDIA_SUFFIX_RE, "").trim();
        if (next === text)
            break;
        text = next;
    }
    return text;
}

function _stripDesktopSuffix(value) {
    const text = String(value || "").trim();
    return text.endsWith(".desktop") ? text.slice(0, -8).trim() : text;
}

function sanitizeStreamAppId(appId, iconName) {
    const id = _stripDesktopSuffix(appId);
    if (id && !_GENERIC_ICON_PREFIX_RE.test(id))
        return id;
    const icon = _stripDesktopSuffix(iconName);
    if (icon && !_GENERIC_ICON_PREFIX_RE.test(icon))
        return icon;
    return "";
}

function normalizeAppToken(name) {
    let token = String(name || "").trim().toLowerCase();
    if (!token)
        return "";
    if (token.endsWith(".desktop"))
        token = token.slice(0, -8);
    if (token.includes(".")) {
        const parts = token.split(".").filter(Boolean);
        if (parts.length >= 2) {
            let idx = parts.length - 1;
            while (idx > 0 && _hasOwn(_GENERIC_RDNS_TAILS, parts[idx]) && !_hasOwn(_RDNS_ROOTS, parts[idx - 1]))
                idx--;
            if (idx > 0 && _hasOwn(_QUALIFIED_RDNS_TAILS, parts[idx]) && !_hasOwn(_RDNS_ROOTS, parts[idx - 1]))
                token = parts[idx - 1] + " " + parts[idx];
            else
                token = parts[idx];
        }
    }
    for (;;) {
        const next = token.replace(/^(.+?)[-_]+(?:browser|stable|beta|nightly|dev|bin)$/, "$1");
        if (next === token)
            break;
        token = next;
    }
    token = token.replace(/[^a-z0-9]+/g, " ").trim();
    if (token.startsWith("mozilla ") && token.length > 8)
        token = token.slice(8).trim();
    else if (token.startsWith("google ") && token.length > 7)
        token = token.slice(7).trim();
    return token.replace(/^(.+?)\s+(?:web\s+)?browser$/, "$1");
}

function resolveAppId(primary, secondary, fallbackName) {
    const first = _stripDesktopSuffix(primary);
    if (first && !_GENERIC_ICON_PREFIX_RE.test(first))
        return first;
    const second = _stripDesktopSuffix(secondary);
    if (second && !_GENERIC_ICON_PREFIX_RE.test(second)) {
        if (second.toLowerCase().startsWith("mozilla ")) {
            const stripped = normalizeAppToken(second);
            if (stripped)
                return stripped;
        }
        return second;
    }
    const third = _stripDesktopSuffix(fallbackName);
    return _GENERIC_ICON_PREFIX_RE.test(third) ? "" : third;
}

var _GENERIC_MEDIA_NAMES = {
    "playback": true,
    "playback stream": true,
    "audio playback": true,
    "audio output": true,
    "audiostream": true,
    "audio stream": true,
    "stream": true,
    "audio": true,
    "output": true,
    "system sounds": true,
    "webrtc": true,
    "alsa playback": true,
    "pipewire": true
};

function isGenericMediaName(mediaName, appName, binary, playerIdentity, playerDesktopEntry) {
    const clean = stripMediaTitleSuffix(mediaName).toLowerCase().trim();
    if (!clean || clean.length < 3 || _hasOwn(_GENERIC_MEDIA_NAMES, clean))
        return true;
    const rawInputs = [appName, binary, playerIdentity, playerDesktopEntry];
    for (let i = 0; i < rawInputs.length; i++) {
        const raw = _stripDesktopSuffix(rawInputs[i]).toLowerCase();
        if (raw && raw === clean)
            return true;
    }
    const normMedia = normalizeAppToken(clean);
    // QV4 regex has no \p{} classes, so non-word characters are whitespace and punctuation ranges.
    if (!normMedia)
        return !/[^\s!-\/:-@\[-`{-~\u2000-\u206f\u3000-\u303f]/.test(clean);
    const appTokens = [
        normalizeAppToken(appName),
        normalizeAppToken(binary),
        normalizeAppToken(playerIdentity),
        normalizeAppToken(playerDesktopEntry)
    ];
    for (let i = 0; i < appTokens.length; i++) {
        if (appTokens[i] && appTokens[i] === normMedia)
            return true;
    }
    return false;
}

function _tokenPairMatches(a, b) {
    if (!a || !b)
        return false;
    if (a === b)
        return !_hasOwn(_STRICT_GENERIC_TOKENS, a);
    const aWords = a.split(" ");
    const bWords = b.split(" ");
    const shorter = aWords.length <= bWords.length ? aWords : bWords;
    const longer = aWords.length <= bWords.length ? bWords : aWords;
    if (shorter.length === 1) {
        const word = shorter[0];
        if (word.length < 3 || _hasOwn(_GENERIC_WORD_TOKENS, word))
            return false;
        return longer.indexOf(word) >= 0;
    }
    if (!shorter.some(w => w.length >= 3 && !_hasOwn(_GENERIC_WORD_TOKENS, w)))
        return false;
    return shorter.every(w => longer.indexOf(w) >= 0);
}

function appNamesMatch(playerIdentity, playerDesktopEntry, streamAppName, streamBinary, streamAppId) {
    const pTokens = [normalizeAppToken(playerDesktopEntry), normalizeAppToken(playerIdentity)].filter(Boolean);
    const cleanStreamId = sanitizeStreamAppId(streamAppId, "");
    const sTokens = [normalizeAppToken(cleanStreamId), normalizeAppToken(streamAppName), normalizeAppToken(streamBinary)].filter(Boolean);
    for (let i = 0; i < pTokens.length; i++) {
        for (let j = 0; j < sTokens.length; j++) {
            if (_tokenPairMatches(pTokens[i], sTokens[j]))
                return true;
        }
    }
    return false;
}

function _titlesMatch(a, b, minLen) {
    const left = stripMediaTitleSuffix(a).toLowerCase();
    const right = stripMediaTitleSuffix(b).toLowerCase();
    if (!left || !right)
        return false;
    if (left === right)
        return true;
    const shorter = left.length <= right.length ? left : right;
    if (shorter.length < minLen)
        return false;
    return left.includes(right) || right.includes(left);
}

var _PAIR_NONE = 0;
var _PAIR_APP_COMPATIBLE = 1;
var _PAIR_CROSS_APP_TITLE = 2;
var _PAIR_APP_AND_TITLE = 3;

function _pairScore(player, stream) {
    const appMatches = appNamesMatch(player.identity, player.desktopEntry, stream.appName, stream.binary, stream.appId);
    if (appMatches && _titlesMatch(player.title, stream.mediaName, 3))
        return _PAIR_APP_AND_TITLE;
    const streamGeneric = isGenericMediaName(stream.mediaName, stream.appName, stream.binary, player.identity, player.desktopEntry);
    if (!streamGeneric && _titlesMatch(player.title, stream.mediaName, 4))
        return _PAIR_CROSS_APP_TITLE;
    const playerTitle = stripMediaTitleSuffix(player.title || "").trim();
    if (appMatches && (!playerTitle || streamGeneric))
        return _PAIR_APP_COMPATIBLE;
    return _PAIR_NONE;
}

function buildSources(players, streams, activeSourceKey) {
    const playerList = Array.isArray(players) ? players : [];
    const streamList = Array.isArray(streams) ? streams : [];
    const activeTarget = String(activeSourceKey || "");

    const filteredPlayers = [];
    for (let pi = 0; pi < playerList.length; pi++) {
        const p = playerList[pi];
        if (!p)
            continue;
        const entryKey = mprisKey(p.key !== undefined && p.key !== null && p.key !== "" ? p.key : pi);
        if (!isYoutubeHoverPreview(p) || (activeTarget !== "" && entryKey === activeTarget))
            filteredPlayers.push(p);
    }

    const candidates = [];
    for (let pi = 0; pi < filteredPlayers.length; pi++) {
        const player = filteredPlayers[pi];
        for (let si = 0; si < streamList.length; si++) {
            const stream = streamList[si];
            if (!stream)
                continue;
            const score = _pairScore(player, stream);
            if (score > 0)
                candidates.push({ pi: pi, si: si, score: score });
        }
    }

    candidates.sort((a, b) => {
        if (b.score !== a.score)
            return b.score - a.score;
        if (a.pi !== b.pi)
            return a.pi - b.pi;
        return a.si - b.si;
    });

    const pairedStreamByPlayer = Object.create(null);
    const usedStreams = Object.create(null);
    for (let i = 0; i < candidates.length; i++) {
        const cand = candidates[i];
        if (pairedStreamByPlayer[cand.pi] !== undefined || usedStreams[cand.si])
            continue;
        pairedStreamByPlayer[cand.pi] = cand.si;
        usedStreams[cand.si] = true;
    }

    const entries = [];
    let matchedActive = false;

    for (let pi = 0; pi < filteredPlayers.length; pi++) {
        const p = filteredPlayers[pi];
        const pairedIndex = pairedStreamByPlayer[pi];
        const pairedStream = pairedIndex !== undefined ? streamList[pairedIndex] : null;
        const baseLabel = String(p.identity || p.desktopEntry || "").trim();
        const title = String(p.title || "").trim();
        const entryKey = mprisKey(p.key !== undefined && p.key !== null && p.key !== "" ? p.key : pi);
        const isActive = activeTarget !== "" && entryKey === activeTarget;
        if (isActive)
            matchedActive = true;
        entries.push({
            key: entryKey,
            kind: "mpris",
            isActive: isActive,
            hasMprisSibling: false,
            held: false,
            player: p.ref !== undefined ? p.ref : p,
            stream: pairedStream ? (pairedStream.ref !== undefined ? pairedStream.ref : pairedStream) : null,
            baseLabel: baseLabel,
            title: title,
            chipLabel: baseLabel || title,
            appId: resolveAppId(p.desktopEntry, p.identity, pairedStream?.appId || pairedStream?.binary || pairedStream?.appName || ""),
            tooltip: [baseLabel, title].filter(Boolean).join(" — ")
        });
    }

    for (let si = 0; si < streamList.length; si++) {
        if (usedStreams[si])
            continue;
        const s = streamList[si];
        if (!s)
            continue;
        const baseLabel = String(s.appName || s.binary || "").trim();
        const title = stripMediaTitleSuffix(s.mediaName || "");
        const entryKey = "stream:" + String(s.key !== undefined && s.key !== null && s.key !== "" ? s.key : si);
        const isActive = activeTarget !== "" && entryKey === activeTarget;
        if (isActive)
            matchedActive = true;
        let hasMprisSibling = false;
        let siblingDesktopEntry = "";
        for (let pi = 0; pi < filteredPlayers.length; pi++) {
            const p = filteredPlayers[pi];
            if (appNamesMatch(p.identity, p.desktopEntry, s.appName, s.binary, s.appId)) {
                hasMprisSibling = true;
                if (!siblingDesktopEntry && p.desktopEntry)
                    siblingDesktopEntry = p.desktopEntry;
                break;
            }
        }
        const cleanStreamId = sanitizeStreamAppId(s.appId, "");
        entries.push({
            key: entryKey,
            kind: "stream",
            isActive: isActive,
            hasMprisSibling: hasMprisSibling,
            held: !!s.held,
            player: null,
            stream: s.ref !== undefined ? s.ref : s,
            baseLabel: baseLabel,
            title: title,
            chipLabel: baseLabel || title,
            appId: resolveAppId(cleanStreamId || siblingDesktopEntry, s.binary, baseLabel),
            tooltip: [baseLabel, title].filter(Boolean).join(" — ")
        });
    }

    if (!matchedActive && entries.length > 0)
        entries[0].isActive = true;

    const labelCounts = Object.create(null);
    for (let i = 0; i < entries.length; i++) {
        const norm = normalizeAppToken(entries[i].baseLabel);
        if (!norm)
            continue;
        labelCounts[norm] = (labelCounts[norm] || 0) + 1;
    }

    const dupIndex = Object.create(null);
    for (let i = 0; i < entries.length; i++) {
        const entry = entries[i];
        const norm = normalizeAppToken(entry.baseLabel);
        if (!norm || labelCounts[norm] <= 1)
            continue;
        if (entry.title) {
            entry.chipLabel = entry.baseLabel + " · " + entry.title;
            continue;
        }
        dupIndex[norm] = (dupIndex[norm] || 0) + 1;
        entry.chipLabel = entry.baseLabel + " " + dupIndex[norm];
    }

    return entries;
}

function activeSourceIndex(sources, activeSourceKey) {
    if (!Array.isArray(sources) || sources.length === 0)
        return -1;

    const target = String(activeSourceKey || "");
    let idx = -1;
    if (target)
        idx = sources.findIndex(s => s && s.key === target);
    if (idx < 0)
        idx = sources.findIndex(s => s && s.isActive);
    return idx < 0 ? 0 : idx;
}

function stepLinearIndex(count, activeIndex, delta) {
    if (!count || count <= 0)
        return -1;
    const current = Math.max(0, Math.min(count - 1, Number(activeIndex) || 0));
    const step = delta > 0 ? 1 : (delta < 0 ? -1 : 0);
    return Math.max(0, Math.min(count - 1, current + step));
}

function contentSignature(appHint, title, appName, binary) {
    const cleanHint = sanitizeStreamAppId(appHint, "");
    const app = normalizeAppToken(cleanHint || binary || appName);
    const cleanTitle = stripMediaTitleSuffix(title || "").toLowerCase().trim();
    if (!app || !cleanTitle || isGenericMediaName(title, appName, binary, appName, cleanHint))
        return "";
    return app + "::title::" + cleanTitle;
}

function sourceSignature(entry) {
    if (!entry)
        return "";
    return contentSignature(entry.appId, entry.title, entry.baseLabel, entry.appId) || String(entry.key || "");
}

function orderRecord(entry) {
    return {
        key: String(entry?.key || ""),
        sig: sourceSignature(entry)
    };
}

function stabilizeSourceOrder(entries, previousRecords) {
    if (!Array.isArray(entries))
        return [];
    if (entries.length <= 1 || !Array.isArray(previousRecords) || previousRecords.length === 0)
        return entries.slice();

    const slotted = new Array(previousRecords.length).fill(null);
    const usedEntry = Object.create(null);

    for (let ei = 0; ei < entries.length; ei++) {
        const sig = sourceSignature(entries[ei]);
        if (!sig)
            continue;
        for (let pi = 0; pi < previousRecords.length; pi++) {
            if (slotted[pi] !== null || !previousRecords[pi] || previousRecords[pi].sig !== sig)
                continue;
            slotted[pi] = entries[ei];
            usedEntry[ei] = true;
            break;
        }
    }

    for (let ei = 0; ei < entries.length; ei++) {
        if (usedEntry[ei])
            continue;
        const key = String(entries[ei]?.key || "");
        if (!key)
            continue;
        for (let pi = 0; pi < previousRecords.length; pi++) {
            if (slotted[pi] !== null || !previousRecords[pi] || previousRecords[pi].key !== key)
                continue;
            slotted[pi] = entries[ei];
            usedEntry[ei] = true;
            break;
        }
    }

    const ordered = [];
    for (let pi = 0; pi < slotted.length; pi++) {
        if (slotted[pi] !== null)
            ordered.push(slotted[pi]);
    }
    for (let ei = 0; ei < entries.length; ei++) {
        if (!usedEntry[ei])
            ordered.push(entries[ei]);
    }
    return ordered;
}

function _clampStripInt(val, lo, hi) {
    const n = Math.floor(Number(val) || 0);
    if (n < lo)
        return lo;
    if (n > hi)
        return hi;
    return n;
}

function _buildStackIndices(front, dir, limitIdx, maxIcons) {
    const out = [front];
    let cur = front + dir;
    while (out.length < maxIcons && cur >= 0 && cur <= limitIdx) {
        out.push(cur);
        cur += dir;
    }
    return out;
}

function _boundaryPeekWidth(hiddenCount, singleW, twoW, threeW, maxIcons) {
    const icons = Math.min(maxIcons, 1 + Math.max(0, hiddenCount));
    if (icons >= 3)
        return threeW;
    if (icons === 2)
        return twoW;
    return singleW;
}

function layoutSourceStrip(count, activeIndex, railWidth, metrics, prevStart) {
    const n = Math.max(0, Math.floor(Number(count) || 0));
    const m = metrics || {};
    const gap = Math.max(0, Math.floor(Number(m.gap) || 0));
    const singlePeekW = Math.max(1, Math.floor(Number(m.singlePeekWidth) || 28));
    const twoPeekW = Math.max(singlePeekW, Math.floor(Number(m.twoPeekWidth) || 37));
    const threePeekW = Math.max(twoPeekW, Math.floor(Number(m.threePeekWidth) || 44));
    const fullW = Math.max(singlePeekW, Math.floor(Number(m.fullWidth) || 48));
    const minActiveW = Math.max(fullW, Math.floor(Number(m.minActiveWidth) || 112));
    const w = Math.max(0, Math.floor(Number(railWidth) || 0));
    const maxActiveW = Math.max(minActiveW, Math.floor(Number(m.maxActiveWidth) || minActiveW));
    const cfgMaxIcons = Math.max(2, Math.floor(Number(m.maxStackIcons) || 3));
    const maxStackIcons = w >= minActiveW + threePeekW * 2 + gap * 2 ? cfgMaxIcons : 2;

    if (n <= 0) {
        return {
            start: 0,
            end: -1,
            activeCap: minActiveW,
            maxStackIcons: maxStackIcons,
            slots: [],
            totalMaxWidth: 0
        };
    }

    const active = _clampStripInt(activeIndex, 0, n - 1);

    if (w <= 0) {
        const initSlots = new Array(n);
        for (let i = 0; i < n; i++) {
            const isAct = i === active;
            initSlots[i] = {
                index: i,
                tier: isAct ? "active" : "full",
                targetWidth: isAct ? minActiveW : fullW,
                stackIndices: [i],
                hiddenBeyond: 0,
                side: "none"
            };
        }
        return {
            start: 0,
            end: n - 1,
            activeCap: minActiveW,
            maxStackIcons: maxStackIcons,
            slots: initSlots,
            totalMaxWidth: 0
        };
    }

    const makeHiddenSlot = idx => ({
        index: idx,
        tier: "hidden",
        targetWidth: 0,
        stackIndices: [],
        hiddenBeyond: 0,
        side: "none"
    });

    if (n === 1) {
        const actW = Math.min(maxActiveW, w);
        return {
            start: 0,
            end: 0,
            activeCap: actW,
            maxStackIcons: maxStackIcons,
            slots: [{
                index: 0,
                tier: "active",
                targetWidth: actW,
                stackIndices: [0],
                hiddenBeyond: 0,
                side: "none"
            }],
            totalMaxWidth: actW
        };
    }

    const fitAllWidth = maxActiveW + (n - 1) * fullW + (n - 1) * gap;
    if (fitAllWidth <= w) {
        const allSlots = new Array(n);
        for (let i = 0; i < n; i++) {
            const isAct = i === active;
            allSlots[i] = {
                index: i,
                tier: isAct ? "active" : "full",
                targetWidth: isAct ? maxActiveW : fullW,
                stackIndices: [i],
                hiddenBeyond: 0,
                side: "none"
            };
        }
        return {
            start: 0,
            end: n - 1,
            activeCap: maxActiveW,
            maxStackIcons: maxStackIcons,
            slots: allSlots,
            totalMaxWidth: fitAllWidth
        };
    }

    const minStart = Math.max(0, active - 1);
    const minEnd = Math.min(n - 1, active + 1);
    const minLeftReserve = minStart < active
        ? (gap + (minStart > 0
            ? _boundaryPeekWidth(minStart, singlePeekW, twoPeekW, threePeekW, maxStackIcons)
            : fullW))
        : 0;
    const minRightReserve = minEnd > active
        ? (gap + (minEnd < n - 1
            ? _boundaryPeekWidth(n - 1 - minEnd, singlePeekW, twoPeekW, threePeekW, maxStackIcons)
            : fullW))
        : 0;

    let activeCap = Math.min(maxActiveW, Math.max(minActiveW, w - minLeftReserve - minRightReserve));
    if (activeCap + minLeftReserve + minRightReserve > w)
        activeCap = Math.max(singlePeekW, Math.min(maxActiveW, w - minLeftReserve - minRightReserve));

    const windowCost = (s, e, actCap, compactOuterFull) => {
        const visCount = e - s + 1;
        let sum = Math.max(0, visCount - 1) * gap;
        for (let i = s; i <= e; i++) {
            if (i === active) {
                sum += actCap;
            } else if (i === s && s > 0) {
                sum += _boundaryPeekWidth(s, singlePeekW, twoPeekW, threePeekW, maxStackIcons);
            } else if (i === e && e < n - 1) {
                sum += _boundaryPeekWidth(n - 1 - e, singlePeekW, twoPeekW, threePeekW, maxStackIcons);
            } else if (compactOuterFull && (i === s || i === e)) {
                sum += singlePeekW;
            } else {
                sum += fullW;
            }
        }
        return sum;
    };

    const seedPrev = (typeof prevStart === "number" && !Number.isNaN(prevStart))
        ? _clampStripInt(prevStart, 0, n - 1)
        : minStart;
    let start = Math.max(0, Math.min(seedPrev, minStart));
    let end = Math.max(minEnd, start);

    while (start < minStart && windowCost(start, end, activeCap, false) > w)
        start++;
    while (end < n - 1 && windowCost(start, end + 1, activeCap, false) <= w)
        end++;
    while (start > 0 && windowCost(start - 1, end, activeCap, false) <= w)
        start--;

    const baseUsed = windowCost(start, end, activeCap, false);
    if (baseUsed < w && activeCap < maxActiveW)
        activeCap = Math.min(maxActiveW, activeCap + (w - baseUsed));

    let compactOuter = false;
    if (windowCost(start, end, activeCap, false) > w) {
        compactOuter = true;
        const compactNeighborCost = windowCost(start, end, 0, true);
        activeCap = Math.max(singlePeekW, Math.min(maxActiveW, w - compactNeighborCost));
    }

    const slots = new Array(n);
    for (let i = 0; i < n; i++) {
        if (i < start || i > end) {
            slots[i] = makeHiddenSlot(i);
            continue;
        }
        if (i === active) {
            slots[i] = {
                index: i,
                tier: "active",
                targetWidth: activeCap,
                stackIndices: [i],
                hiddenBeyond: 0,
                side: "none"
            };
        } else if (i === start && start > 0) {
            slots[i] = {
                index: i,
                tier: "peek",
                targetWidth: _boundaryPeekWidth(start, singlePeekW, twoPeekW, threePeekW, maxStackIcons),
                stackIndices: _buildStackIndices(i, -1, n - 1, maxStackIcons),
                hiddenBeyond: start,
                side: "left"
            };
        } else if (i === end && end < n - 1) {
            slots[i] = {
                index: i,
                tier: "peek",
                targetWidth: _boundaryPeekWidth(n - 1 - end, singlePeekW, twoPeekW, threePeekW, maxStackIcons),
                stackIndices: _buildStackIndices(i, 1, n - 1, maxStackIcons),
                hiddenBeyond: n - 1 - end,
                side: "right"
            };
        } else if (compactOuter && (i === start || i === end)) {
            slots[i] = {
                index: i,
                tier: "peek",
                targetWidth: singlePeekW,
                stackIndices: [i],
                hiddenBeyond: 0,
                side: i === start ? "left" : "right"
            };
        } else {
            slots[i] = {
                index: i,
                tier: "full",
                targetWidth: fullW,
                stackIndices: [i],
                hiddenBeyond: 0,
                side: "none"
            };
        }
    }

    const visCount = end - start + 1;
    const gapTotal = Math.max(0, visCount - 1) * gap;
    let pillSum = 0;
    for (let i = start; i <= end; i++)
        pillSum += slots[i].targetWidth;

    if (pillSum + gapTotal > w) {
        if (visCount > 1 && gapTotal >= w) {
            for (let i = start; i <= end; i++) {
                if (i !== active)
                    slots[i] = makeHiddenSlot(i);
            }
            start = active;
            end = active;
            slots[active].targetWidth = w;
            activeCap = w;
        } else {
            const avail = Math.max(0, w - gapTotal);
            const scale = pillSum > 0 ? avail / pillSum : 0;
            for (let i = start; i <= end; i++) {
                const sw = Math.max(0, Math.floor(slots[i].targetWidth * scale));
                slots[i].targetWidth = sw;
                if (i === active)
                    activeCap = sw;
            }
        }
    }

    let totalMaxWidth = Math.max(0, end - start) * gap;
    for (let i = start; i <= end; i++)
        totalMaxWidth += slots[i].targetWidth;

    return {
        start: start,
        end: end,
        activeCap: activeCap,
        maxStackIcons: maxStackIcons,
        slots: slots,
        totalMaxWidth: totalMaxWidth
    };
}
