import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const sky = vm.createContext({});
vm.runInContext(readFileSync(new URL("../Common/SkyPath.js", import.meta.url), "utf8").replace(/^\.pragma.*$/m, ""), sky);

test("rise and set are interpolated between samples", () => {
    const samples = sky.sample(t => 5 - Math.abs(t - 10), 0, 20, 5);
    const { rise, set } = sky.riseSet(samples, 0);
    assert.equal(rise, 5);
    assert.equal(set, 15);
});

test("a body that sets before it rises reports both, and a missing event is null", () => {
    const both = sky.riseSet([[0, 1], [1, -1], [2, -1], [3, 1]], 0);
    assert.equal(both.set, 0.5);
    assert.equal(both.rise, 2.5);
    assert.equal(sky.riseSet([[0, -1], [1, 1]], 0).set, null);
});

test("a zone resolves to its zone.tab coordinates", () => {
    const table = "# comment\nKR\t+3733+12658\tAsia/Seoul\nAR\t-3436-05827\tAmerica/Argentina/Buenos_Aires\n";
    assert.equal(sky.zoneLocation(table, "Asia/Seoul").latitude, 37 + 33 / 60);
    assert.equal(sky.zoneLocation(table, "America/Argentina/Buenos_Aires").longitude, -(58 + 27 / 60));
    assert.equal(sky.zoneLocation(table, "UTC"), null);
});
