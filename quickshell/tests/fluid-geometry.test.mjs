import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../Common/FluidGeometry.js", import.meta.url), "utf8").replace(".pragma library", "");
const fluid = vm.createContext({});
vm.runInContext(source, fluid);

test("compactOpacity fades out over [0, 0.34] and clamps outside", () => {
    assert.equal(fluid.compactOpacity(-0.5), 1);
    assert.equal(fluid.compactOpacity(0), 1);
    assert.ok(fluid.compactOpacity(0.17) > 0.49 && fluid.compactOpacity(0.17) < 0.51);
    assert.equal(fluid.compactOpacity(0.34), 0);
    assert.equal(fluid.compactOpacity(1), 0);
    assert.equal(fluid.compactOpacity(1.5), 0);
});

test("expandedOpacity fades in over [0.22, 0.64] and clamps outside", () => {
    assert.equal(fluid.expandedOpacity(-0.5), 0);
    assert.equal(fluid.expandedOpacity(0), 0);
    assert.equal(fluid.expandedOpacity(0.22), 0);
    assert.ok(fluid.expandedOpacity(0.43) > 0.49 && fluid.expandedOpacity(0.43) < 0.51);
    assert.equal(fluid.expandedOpacity(0.64), 1);
    assert.equal(fluid.expandedOpacity(1), 1);
    assert.equal(fluid.expandedOpacity(1.5), 1);
});

test("compactOpacity and expandedOpacity overlap with no blank gap", () => {
    for (let i = 0; i <= 100; i++) {
        const p = i / 100;
        const c = fluid.compactOpacity(p);
        const e = fluid.expandedOpacity(p);
        assert.ok(c > 0 || e > 0, `expected non-zero opacity at progress=${p}`);
    }
});
