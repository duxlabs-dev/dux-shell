import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const live = loadScript(new URL("../Modals/DLauncherV2/LiveSections.js", import.meta.url));
const section = (id, priority) => ({ id, priority, items: [] });

test("cards keep the plugin's order and drop items without an id or with a repeated one", () => {
    const cards = live.cards("p", [{ id: "a" }, { name: "b" }, { id: 0, name: "z" }, { id: "a", name: "x" }, { id: "c", name: "c" }], raw => ({ name: raw.name }));
    assert.deepEqual(Array.from(cards, c => c.id), ["live:p:a", "live:p:0", "live:p:c"]);
    assert.deepEqual(cards[2], { name: "c", id: "live:p:c", section: "live_p" });
});

test("a live section goes before the first section of higher priority, ties by user order then id, after ones last", () => {
    const base = [section("pinned", 1), section("apps", 2), section("files", 3)];
    const merged = live.merge(base, [section("live_b", 1.5), section("live_a", 1.5), section("live_c", 0), { ...section("live_z", 0), after: true }, section("live_d", 2), section("live_e", 9), { ...section("live_f", 1.5), order: -1 }]);
    assert.deepEqual(Array.from(merged, s => s.id), ["live_c", "pinned", "live_f", "live_a", "live_b", "apps", "live_d", "files", "live_e", "live_z"]);
    assert.notEqual(merged[1], base[0], "flattening writes flatStartIndex into sections, so base ones are copied");
    assert.equal(live.merge(base, []), base);
});

test("placement follows sectionWhen, the user's mode and the plugin's own trigger", () => {
    const place = (userMode, sectionWhen, query, own) => live.placement(live.when(userMode, sectionWhen), query, own);
    assert.equal(place(undefined, undefined, "", false), "priority");
    assert.equal(place(undefined, undefined, "fi", false), "after");
    assert.equal(place(undefined, "always", "fi", false), "priority");
    assert.equal(place(undefined, "empty", "fi", false), "");
    assert.equal(place("shown", "empty", "fi", false), "after", "the user keeps it while typing");
    assert.equal(place("shown", "always", "fi", false), "priority");
    assert.equal(place("empty", "always", "fi", false), "");
    assert.equal(place("hidden", undefined, "", false), "");
    assert.equal(place("hidden", "empty", "t 5", true), "priority", "own trigger always shows");
});

test("maxCards keeps the first cards and one card for the rest", () => {
    const more = n => ({ id: "more", n });
    assert.deepEqual(live.cap([1, 2, 3, 4], 2, more), [1, 2, { id: "more", n: 2 }]);
    assert.deepEqual(live.cap([1, 2], 2, more), [1, 2]);
    assert.deepEqual(live.cap([1, 2], undefined, more), [1, 2]);
});

test("moving a section swaps it with its shown neighbour of equal rank and numbers every section plugin", () => {
    const list = [section("pinned", 1), section("live_a", 1.5), section("live_b", 1.5), section("live_c", 2), { ...section("live_d", 1.5), after: true }];
    const ids = ["a", "b", "c", "d", "gone"];
    const settings = { a: { order: 0 }, gone: { order: 1 }, b: { order: 2 }, c: { order: 3 }, d: { order: 4 } };
    assert.equal(JSON.stringify(live.move(list, "live_b", -1, ids, settings)), JSON.stringify({ b: { order: 0 }, gone: { order: 1 }, a: { order: 2 }, c: { order: 3 }, d: { order: 4 } }), "the absent one keeps its place");
    assert.equal(live.move(list, "live_a", -1, ids, {}), null);
    assert.equal(live.move(list, "live_b", 1, ids, {}), null, "live_c has another priority");
    assert.equal(live.move(list, "live_d", -1, ids, {}), null, "after ones only move among themselves");
});

test("a vanished card hands the selection to its neighbour, else to what followed its section", () => {
    const flat = (...ids) => ids.map(id => ({ isHeader: !id.includes("."), sectionId: id.split(".")[0] }));
    const model = flat("pinned", "pinned.0", "live", "live.0", "live.1", "apps", "apps.0");
    assert.equal(live.reselect(model, "live", 1, 2), 4, "same place in the row");
    assert.equal(live.reselect(model, "live", 5, 2), 4, "clamped to the last card");
    assert.equal(live.reselect(flat("pinned", "pinned.0", "apps", "apps.0"), "live", 0, 2), 3, "section gone: next item");
    assert.equal(live.reselect(flat("pinned", "pinned.0"), "live", 0, 2), 1, "nothing below: previous item");
    assert.equal(live.reselect(flat(), "live", 0, 2), -1);
});

test("the open card follows the selection onto an expandable card of its row", () => {
    const row = [{ id: "a", data: { expandable: true } }, { id: "b", data: { expandable: true } }, { id: "c", data: {} }];
    assert.equal(live.expansion("a", row, row[1]), "b");
    assert.equal(live.expansion("a", row, row[2]), "a", "a card that cannot open keeps the open one");
});

test("paging counts a row section as one row", () => {
    const nav = loadScript(new URL("../Modals/DLauncherV2/NavigationHelpers.js", import.meta.url));
    const model = [{ isHeader: true, section: { id: "live" } }, ...[0, 1, 2, 3].map(() => ({ sectionId: "live" })), { isHeader: true, section: { id: "apps" } }, ...[0, 1, 2].map(() => ({ sectionId: "apps" }))];
    const mode = id => (id === "live" ? "row" : "list");
    assert.equal(nav.calculatePageDownIndex(model, 1, 2, mode), 7, "card, then apps 0 and 1");
    assert.equal(nav.calculatePageUpIndex(model, 7, 2, mode), 4, "apps 0, then the row");
});
