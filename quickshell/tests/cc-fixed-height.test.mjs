import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const layout = loadScript(new URL("../Common/ControlCenterLayout.js", import.meta.url));
const grid = loadScript(new URL("../Common/GridLayout.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));

test("dock pills narrow into half-column gaps without displacing their neighbors", () => {
    const items = [{ id: "top", w: 7, h: 1, col: 0, row: 0 }, { id: "neighbor", w: 3.5, h: 1, col: 0, row: 1 }];
    const widget = { id: "new", w: 4, h: 1 };
    for (const mirror of [false, true]) {
        const packed = grid.packCards(items, [0, 1], 7, 496, 8, 64, mirror, null, 0.5, true);
        for (const geometry of [packed, grid.shrinkRows(packed, [false, true], 36)]) {
            for (const rowLimit of [0, 2]) {
                for (const col of [3.5, 6.5]) {
                    const logicalX = col * 72 + 4;
                    const x = mirror ? geometry.width - logicalX : logicalX;
                    const y = geometry.slots[1].y + geometry.slots[1].h / 2;
                    const fit = layout.externalPlacement(widget, geometry, x, y, 400, rowLimit, size => size);
                    assert.deepEqual(plain(fit), { id: "new", w: 3.5, h: 1, col: 3.5, row: 1 });
                    const trial = items.concat([{ ...widget, ...fit }]);
                    const cells = grid.packCells(trial, [2, 0, 1], 7, null, 0.5, true).cells;
                    const saved = grid.placedItems(trial, cells);
                    assert.deepEqual(plain(layout.paginate(saved, 7, rowLimit)), trial);
                }
            }
        }
    }
    assert.equal(widget.w, 4, "fitting a preview must not change the default for the next hover");
});

test("overflow previews retain the tile that owns the resize grab", () => {
    const items = Array.from({ length: 4 }, (_, row) => ({ w: 4, h: row === 3 ? 2 : 1, col: 0, row }));
    const packed = grid.packCards(items, [3, 0, 1, 2], 4, 280, 8, 64, false, null, 0.5, true);
    const preview = layout.pageLayout(packed, 4, 3);
    assert.ok(preview.slots[3], "the active delegate must retain its pointer grab");
    assert.equal(preview.totalHeight, 280, "the overflow must not grow the panel");
    assert.equal(preview.commitSlots[3].rows, 2);
});

test("fixed gravity never settles a dragged fractional tile beyond the last row", () => {
    const items = [[0, 0, 1.5, 1], [1.5, 0, 1.5, 1], [0, 1, 2, 1.5], [3, 0, 1, 1.5], [2, 1.5, 1.5, 2], [0, 2.5, 1, 1]].map(([col, row, w, h], i) => ({ id: String(i), col, row, w, h }));
    const cells = grid.packCells(items, items.map((_, i) => i), 4, null, 0.5, true).cells;
    const order = grid.interactionOrder(items, cells, 0, false);
    const pack = trial => grid.packCells(trial, order, 4, null, 0.5, true).cells;
    const target = { col: 0, row: 3 };
    const changed = items.map((item, i) => i === 0 ? { ...item, ...target } : item);
    const result = pack(grid.dropInto(changed, cells, 0, target, pack, 0.5, 4));
    assert.ok(result[0].row + result[0].rows <= 4);
    assert.equal(items[0].row, 0);
});

test("dragging below a short auto layout does not throw when gravity has no trial rows", () => {
    const items = [{ w: 1, h: 1, col: 0, row: 0 }];
    const cells = grid.packCells(items, [0], 4, null, 0.5, true).cells;
    const changed = [{ ...items[0], row: 20 }];
    assert.doesNotThrow(() => grid.dropInto(changed, cells, 0, { col: 0, row: 20 }, trial => grid.packCells(trial, [0], 4, null, 0.5, true).cells, 0.5));
});

test("growing consolidates sparse pages in one pass and settles idempotently", () => {
    const widgets = [
        { id: "a", w: 4, h: 1, col: 0, row: 0 },
        { id: "b", page: 2, w: 4, h: 1 },
        { id: "c", page: 3, w: 4, h: 1 }
    ];
    const result = layout.paginate(widgets, 4, 3, undefined, true);
    assert.deepEqual(Array.from(result, widget => widget.page ?? 0), [0, 0, 0]);
    assert.equal(layout.paginate(result, 4, 3, undefined, true), result);
});

test("fixed height spills tiles before the next page's tiles and carries group members", () => {
    const widgets = [
        { id: "a", w: 4, h: 1, col: 0, row: 0 },
        { id: "quickTiles", instanceId: "group", w: 4, h: 1, col: 0, row: 1 },
        { id: "member", group: "group" },
        { id: "b", page: 1, w: 4, h: 1, col: 0, row: 0 }
    ];
    const result = plain(layout.paginate(widgets, 4, 1));
    assert.deepEqual(result.map(widget => widget.page ?? 0), [0, 1, 1, 2]);
    assert.equal(result[1].row, 0);
    assert.equal(result[3].row, 0);
    assert.equal(widgets[1].page, undefined);
    assert.equal(layout.paginate(result, 4, 1), result, "settled layouts do not cause another settings write");
});

test("oversized tiles fit, unavailable tiles stay saved, and orphaned members remain on the grid", () => {
    const widgets = [
        { id: "tall", w: 8, h: 5 },
        { id: "hidden", page: 1, w: 4, h: 1 },
        { id: "orphan", group: "missing", w: 2, h: 1 }
    ];
    const result = plain(layout.paginate(widgets, 4, 2, widget => widget.id !== "hidden"));
    assert.deepEqual([result[0].w, result[0].h], [4, 2]);
    assert.deepEqual(result[1], widgets[1]);
    assert.equal(result[2].page, 1);
    assert.equal(result[2].row, 0);
});

test("a resize rebuilt from its grab snapshot returns to the original layout", () => {
    const base = [
        { id: "a", w: 2, h: 1, col: 0, row: 0 },
        { id: "b", w: 2, h: 1, col: 2, row: 0 },
        { id: "c", w: 4, h: 1, col: 0, row: 1 },
        { id: "d", page: 1, w: 4, h: 1, col: 0, row: 0 }
    ];
    assert.deepEqual(Array.from(layout.paginate(base, 4, 1), widget => widget.page ?? 0), [0, 0, 1, 2]);
    assert.deepEqual(plain(layout.paginate(base, 4, 2)), base);
    assert.deepEqual(Array.from(layout.paginate(base, 4, 3, undefined, true), widget => widget.page ?? 0), [0, 0, 0, 0]);
});

test("fixed pagination keeps every shown tile inside the row budget without overlapping", () => {
    for (const columns of [4, 6, 8]) {
        for (const rows of [1, 2, 3]) {
            const widgets = Array.from({ length: 18 }, (_, i) => ({ id: `tile${i}`, w: i % 3 + 1, h: i % 2 ? 1 : 1.5, page: i % 4 }));
            const result = plain(layout.paginate(widgets, columns, rows));
            assert.equal(new Set(result.map(widget => widget.id)).size, widgets.length);
            for (const page of new Set(result.map(widget => widget.page ?? 0))) {
                const items = result.filter(widget => (widget.page ?? 0) === page);
                const packed = grid.packCells(items, items.map((_, i) => i), columns, null, 0.5, true);
                assert.ok(packed.rows <= rows, `${columns} columns, ${rows} rows, page ${page}`);
                assert.deepEqual(plain(packed.cells).map(cell => [cell.col, cell.row]), items.map(widget => [widget.col, widget.row]));
            }
        }
    }
});

test("fixed pages reorder within the last row without spilling a tile", () => {
    const drag = (items, index, target, rowLimit) => {
        const cells = grid.packCells(items, items.map((_, i) => i), 7, null, 0.5, true).cells;
        const order = grid.interactionOrder(items, cells, index, false);
        const pack = trial => grid.packCells(trial, order, 7, null, 0.5, true).cells;
        const changed = items.map((item, i) => i === index ? { ...item, ...target } : item);
        return plain(pack(grid.dropInto(changed, cells, index, target, pack, 0.5, rowLimit))).map(cell => [cell.col, cell.row]);
    };
    const pills = [[0, 0], [3.5, 0], [0, 1], [3.5, 1], [0, 2], [3.5, 2]].map(([col, row], i) => ({ id: String(i), w: 3.5, h: 1, col, row }));
    for (const [index, other] of [[4, 5], [5, 4], [2, 3]]) {
        const placed = drag(pills, index, { col: pills[other].col, row: pills[other].row }, 3);
        assert.deepEqual([placed[index], placed[other]], [[pills[other].col, pills[other].row], [pills[index].col, pills[index].row]], `swap ${index} with ${other}`);
    }
    const stack = [0, 1, 2].map(row => ({ id: String(row), w: 7, h: 1, col: 0, row }));
    assert.deepEqual(drag(stack, 0, { col: 0, row: 2 }, 3), [[0, 2], [0, 0], [0, 1]], "the last row takes a tile dragged onto it");
});
