.pragma library

const PREFIX = "live_";

function sectionOf(pluginId) {
    return PREFIX + pluginId;
}

function isLive(id) {
    return !!id?.startsWith(PREFIX);
}

function pluginOf(id) {
    return id.slice(PREFIX.length);
}

// Items without an id or with a repeated one are dropped: selection and expansion follow the id across refreshes
function cards(pluginId, rawItems, transform) {
    var seen = {};
    return rawItems.filter(raw => (raw?.id ?? "") !== "" && !seen[raw.id] && (seen[raw.id] = true)).map(raw => Object.assign(transform(raw), {
        id: "live:" + pluginId + ":" + raw.id,
        section: sectionOf(pluginId)
    }));
}

function cap(cards, max, more) {
    return max > 0 && cards.length > max ? cards.slice(0, max).concat(more(cards.length - max)) : cards;
}

// The user's mode wins over the plugin's sectionWhen; "shown" also keeps an "empty" section while typing
function when(userMode, sectionWhen) {
    return userMode === "shown" ? (sectionWhen === "always" ? "always" : "") : userMode || sectionWhen || "";
}

// "" hides the section, "after" puts it below the ranked results; under its own trigger it always shows
function placement(when, query, ownTrigger) {
    if (ownTrigger)
        return "priority";
    if (when === "hidden" || query && when === "empty")
        return "";
    return !query || when === "always" ? "priority" : "after";
}

// Base sections are copied because flattening writes flatStartIndex into them
function merge(base, live) {
    var merged = live.length > 0 ? base.map(s => Object.assign({}, s)) : base;
    live.slice().sort((a, b) => !!a.after - !!b.after || a.priority - b.priority || (a.order ?? 0) - (b.order ?? 0) || (a.id < b.id ? -1 : 1)).forEach(s => {
        var at = s.after ? -1 : merged.findIndex(m => m.priority > s.priority);
        merged.splice(at < 0 ? merged.length : at, 0, s);
    });
    return merged;
}

// Move up/down swaps a live section with its shown neighbour of the same rank in the order of all
// section plugins (ids), so one absent now keeps its place when it returns (null at an end)
function move(sections, sectionId, step, ids, settings) {
    var me = sections.find(s => s.id === sectionId);
    var run = sections.filter(s => isLive(s.id) && s.priority === me?.priority && !!s.after === !!me.after);
    var other = run[run.indexOf(me) + step];
    if (!me || !other)
        return null;
    var order = ids.slice().sort((a, b) => (settings[a]?.order ?? 0) - (settings[b]?.order ?? 0) || (a < b ? -1 : 1));
    var i = order.indexOf(pluginOf(sectionId)), j = order.indexOf(pluginOf(other.id));
    [order[i], order[j]] = [order[j], order[i]];
    var orders = {};
    order.forEach((id, k) => orders[id] = {
            order: k
        });
    return orders;
}

// A vanished card hands the selection to the card now at its place, else to what followed its section (from = its old header index)
function reselect(flat, sectionId, offset, from) {
    var cards = flat.map((e, i) => i).filter(i => !flat[i].isHeader && flat[i].sectionId === sectionId);
    if (cards.length > 0)
        return cards[Math.min(offset, cards.length - 1)];
    var next = flat.findIndex((e, i) => i >= from && !e.isHeader);
    return next >= 0 ? next : flat.slice(0, Math.max(0, from)).map(e => !e.isHeader).lastIndexOf(true);
}

// An open card stays open while the selection moves along its row, and moves onto another expandable card of that row
function expansion(expandedId, rowItems, selected) {
    if (!expandedId || !rowItems.some(it => it.id === expandedId && it.data?.expandable))
        return "";
    return selected?.data?.expandable ? selected.id : expandedId;
}
