import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const geometry = loadScript(new URL("../Common/NotchGeometry.js", import.meta.url));
const menubar = loadScript(new URL("../Common/NotchMenubar.js", import.meta.url));
const center = loadScript(new URL("../Modules/DBar/CenterLayout.js", import.meta.url));
const overflow = loadScript(new URL("../Modules/DBar/OverflowLayout.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));
const apple = ["apple,j514s", "apple,t6030", "apple,arm-platform"];

test("a notch is found only on an Apple device tree at a native notched mode", () => {
    const pick = value => value && { start: value.start, end: value.end, height: value.height };
    const cases = [
        [apple, 1512, 982, 2, { start: 664, end: 848, height: 31.5 }],
        [apple, 3024, 1964, 1, { start: 1328, end: 1696, height: 63 }],
        [["apple,j314s", "apple,t6000", "apple,arm-platform"], 1728, 1122, 1.75, { start: 864 - 368 / 3.5, end: 864 + 368 / 3.5, height: 63 / 1.75 }],
        [apple, 1512, 945, 2, null],
        [apple, 982, 1512, 2, null],
        [apple, 1920, 1080, 1, null],
        [["raspberrypi,4-model-b", "brcm,bcm2711"], 1512, 982, 2, null],
        [[], 1512, 982, 2, null],
        [undefined, 1512, 982, 2, null],
        [apple, 0, 0, 2, null]
    ];
    for (const [compatible, width, height, scale, expected] of cases)
        assert.deepEqual(plain(pick(geometry.cutout(compatible, width, height, scale))), expected, `${width}x${height}@${scale}`);
});

test("the kernel's cutout wins over the table and still hides in a cropped mode", () => {
    const panel = { panelWidth: 3024, panelHeight: 1964, x: 1300, y: 0, width: 368, height: 63, topRadius: 0, bottomRadius: 20, joinRadius: 10, notchRows: 74 };
    const cases = [
        [1890, 1227.5, 1.6, { start: 812.5, end: 1042.5, height: 39.375, bandHeight: 46.25, bottomRadius: 12.5, joinRadius: 6.25 }],
        [1890, 1181.25, 1.6, null],
        [3024, 1964, 1, { start: 1300, end: 1668, height: 63, bandHeight: 74, bottomRadius: 20, joinRadius: 10 }]
    ];
    for (const [width, height, scale, expected] of cases) {
        assert.deepEqual(plain(geometry.cutout([], width, height, scale, panel)), expected, `${width}x${height}@${scale}`);
        assert.deepEqual(plain(geometry.cutout(apple, width, height, scale, panel)), expected, `apple ${width}x${height}@${scale}`);
    }
});

test("notch blackout menubar activates only on notched top bars and aligns height with redundancy", () => {
    const panel = { panelWidth: 3024, panelHeight: 1964, x: 1328, y: 0, width: 368, height: 63, topRadius: 0, bottomRadius: 20, joinRadius: 10, notchRows: 74 };
    const cutout = geometry.cutout(apple, 1512, 982, 2, panel);
    assert.equal(cutout.height, 31.5);
    assert.equal(cutout.bandHeight, 37);

    assert.equal(menubar.isActive({ position: 0, notchBlackout: true }, cutout), true);
    assert.equal(menubar.isActive({ position: 0, notchBlackout: false }, cutout), false);
    assert.equal(menubar.isActive({ position: 0, notchBlackout: true }, null), false);
    assert.equal(menubar.isActive({ position: 1, notchBlackout: true }, cutout), false);
    assert.equal(menubar.isActive({ position: 0, island: true, notchBlackout: true }, cutout), false);

    assert.equal(menubar.thickness({ notchBlackout: true, notchHeightExtra: 0 }, cutout, 2), 37);
    assert.equal(menubar.thickness({ notchBlackout: true, notchHeightExtra: 3 }, cutout, 2), 40);
    assert.equal(menubar.thickness({ notchBlackout: true, notchHeightExtra: -10 }, cutout, 2), 32);
    assert.equal(menubar.thickness({ notchBlackout: true, notchHeightExtra: 50 }, cutout, 2), 61);
    assert.equal(menubar.widgetThickness(40, 28, 2), 28);
    assert.equal(menubar.widgetThickness(32, 30, 2), 26);
    assert.equal(menubar.horizontalInset(-1, 4, true), 12);
    assert.equal(menubar.horizontalInset(-1, 4, false), 4);
    assert.equal(menubar.horizontalInset(6, 4, true), 6);

    assert.equal(menubar.cornersActive({ position: 0, notchBlackout: true }, cutout), true);
    assert.equal(menubar.cornersActive({ position: 0, notchBlackout: true, notchScreenCorners: true }, cutout), true);
    assert.equal(menubar.cornersActive({ position: 0, notchBlackout: true, notchScreenCorners: false }, cutout), false);
    assert.equal(menubar.cornersActive({ position: 0, notchBlackout: true, visible: false }, cutout), false);
    assert.equal(menubar.cornersActive({ position: 0, notchBlackout: true, enabled: false }, cutout), false);
    assert.equal(menubar.cornersActive({ position: 0, notchBlackout: false, notchScreenCorners: true }, cutout), false);
    assert.equal(menubar.cornersActive({ position: 0, notchBlackout: true, notchScreenCorners: true }, null), false);

    assert.equal(menubar.cornerRadius({ notchBlackout: true }, 2), 14);
    assert.equal(menubar.cornerRadius({ notchBlackout: true, notchCornerRadius: 16 }, 2), 16);
    assert.equal(menubar.cornerRadius({ notchBlackout: true, notchCornerRadius: 1 }, 2), 4);
    assert.equal(menubar.cornerRadius({ notchBlackout: true, notchCornerRadius: 99 }, 2), 32);
    assert.equal(menubar.cornerRadius({ notchBlackout: true, notchCornerRadius: 14.2 }, 2), 14);
    assert.equal(menubar.cornerRadius({ notchBlackout: true, notchCornerRadius: 14.6 }, 2), 14.5);

    assert.equal(menubar.topCornerRadius({ position: 0, notchBlackout: true, notchCornerRadius: 16 }, cutout, 2), 16);
    assert.equal(menubar.topCornerRadius({ position: 0, notchBlackout: true, autoHide: true, notchCornerRadius: 16 }, cutout, 2), 16);
    assert.equal(menubar.topCornerRadius({ position: 0, notchBlackout: true, notchScreenCorners: false, notchCornerRadius: 16 }, cutout, 2), 0);
    assert.equal(menubar.topCornerRadius({ position: 0, notchBlackout: false, notchCornerRadius: 16 }, cutout, 2), 0);
    assert.equal(menubar.topCornerRadius({ position: 0, notchBlackout: true, notchCornerRadius: 16 }, null, 2), 0);
    assert.equal(menubar.topCornerRadius({ position: 0, notchBlackout: true, visible: false, notchCornerRadius: 16 }, cutout, 2), 0);

    assert.equal(menubar.cornerSvgPath("topLeft", 14, 1), "M 0 15 L 0 0 L 15 0 L 15 1 A 14 14 0 0 0 1 15 Z");
    assert.equal(menubar.cornerSvgPath("topRight", 14, 1), "M 15 15 L 15 0 L 0 0 L 0 1 A 14 14 0 0 1 14 15 Z");
    assert.equal(menubar.cornerSvgPath("bottomLeft", 14, 1), "M 0 0 L 0 15 L 15 15 L 15 14 A 14 14 0 0 1 1 0 Z");
    assert.equal(menubar.cornerSvgPath("bottomRight", 14, 1), "M 0 15 L 15 15 L 15 0 L 14 0 A 14 14 0 0 1 0 14 Z");
    assert.equal(menubar.cornerSvgPath("topLeft", 0, 1), "");
    assert.equal(menubar.cornerSvgPath("unknown", 14, 1), "");
});

test("a split center keeps its order and never enters the gap", () => {
    const gap = { start: 656, end: 856 };
    const cases = [
        [[30, 80, 60], [542, 576, 856], 2],
        [[30, null, 60, 20], [562, null, 596, 856], 3],
        [[10, 20, 30, 40], [622, 636, 856, 890], 2],
        [[50], [606], -1]
    ];
    for (const mode of ["geometric", "index"]) {
        for (const [sizes, positions, split] of cases) {
            const result = center.resolve(sizes, 1512, 4, mode, { min: 700, max: 800 }, undefined, gap);
            assert.deepEqual(plain(result.positions), positions, `${mode} ${sizes}`);
            assert.equal(result.split, split);
            const live = sizes.map((size, index) => [result.positions[index], size]).filter(([position]) => position !== null);
            for (let index = 0; index < live.length; index++) {
                const [position, size] = live[index];
                assert.ok(position + size <= gap.start || position >= gap.end, `${sizes} widget ${index} enters the gap`);
                if (index > 0)
                    assert.ok(position >= live[index - 1][0] + live[index - 1][1] + 4, `${sizes} widget ${index} overlaps its neighbour`);
            }
            assert.equal(result.totalSize, Math.max(live.at(-1)[0] + live.at(-1)[1], gap.end) - live[0][0], `${sizes} extent stops short of the gap`);
        }
    }
    assert.deepEqual(plain(center.resolve([30, 80, 60], 600, 4, "index", null, undefined, null)), plain(center.resolve([30, 80, 60], 600, 4, "index")));
});

const entry = (size, mode = "bar") => ({ size, mode, priority: 0 });
const solve = (left, middle, right, extra = {}) => overflow.resolve({ left, center: middle, right }, { length: 400, spacing: 4, triggerSize: 30, restoreMargin: 8, notch: { start: 180, end: 220 }, ...extra });

test("side widgets reaching under the notch overflow", () => {
    const result = solve([entry(100), entry(90, "auto")], [], []);
    assert.deepEqual(plain(result.hidden), { left: [1], center: [], right: [] });
    assert.equal(result.fits, true);
});
