import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const visuals = loadScript(new URL("../Modules/DDash/Weather/WeatherVisuals.js", import.meta.url));

// The WHO's Global Solar UV Index: 0-2 low, 3-5 moderate, 6-7 high, 8-10 very high,
// 11+ extreme, for the index rounded to a whole number.
test("uvCategory rounds the index before the WHO categories", () => {
    const values = [0, 2.4, 2.5, 5.4, 5.5, 7.4, 7.5, 10.4, 10.5, 14];
    assert.deepEqual(values.map(visuals.uvCategory), [0, 0, 1, 1, 2, 2, 3, 3, 4, 4]);
});
