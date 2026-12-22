import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const split = loadScript(new URL("../Modules/DIsland/NotchSplit.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));
const cell = (index, width, lead = -1, trail = -1) => ({ index, width, lead, trail });

test("a compact row opens where its two sides come out most even", () => {
    const clock = (index, lead, trail) => cell(index, lead + trail + 24, lead, trail);
    const cases = [
        ["clock splits between time and date", [cell(0, 20), clock(1, 70, 90), cell(2, 20)], { index: 1, inside: true }],
        ["a lopsided clock gives way to a boundary", [cell(0, 120), clock(1, 40, 40), cell(2, 20)], { index: 1, inside: false }],
        ["plain cells split at the middle boundary", [cell(0, 40), cell(1, 40), cell(2, 40), cell(3, 40)], { index: 2, inside: false }],
        ["hidden cells keep their repeater index", [cell(0, 40), cell(3, 40)], { index: 3, inside: false }],
        ["one plain cell cannot split", [cell(0, 120)], null],
        ["nothing to split", [], null]
    ];
    for (const [name, cells, expected] of cases)
        assert.deepEqual(plain(split.plan(cells, 8)), expected, name);
});

test("the island offset leans the split toward its side", () => {
    const row = [cell(0, 40), cell(1, 40), cell(2, 40), cell(3, 40)];
    assert.deepEqual(plain(split.plan(row, 8, 40)), { index: 1, inside: false }, "a right offset grows the right side");
    assert.deepEqual(plain(split.plan(row, 8, -40)), { index: 3, inside: false }, "a left offset grows the left side");
});
