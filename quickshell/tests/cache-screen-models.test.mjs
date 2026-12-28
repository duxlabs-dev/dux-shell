import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Common/CacheData.qml", import.meta.url), "utf8");
const match = source.match(/^    function updateScreenModels\([^\n]*\) \{\n[\s\S]*?^    \}/m);
if (!match)
    throw new Error("updateScreenModels not found");

function cache(initial) {
    const store = { screenModels: initial, saved: undefined, loaded: 0 };
    const context = vm.createContext({
        _hasLoaded: true,
        get screenModels() {
            return store.screenModels;
        },
        set screenModels(value) {
            store.screenModels = value;
        },
        get saved() {
            return store.saved;
        },
        loadCache() {
            store.loaded++;
            this._hasLoaded = true;
        },
        set(key, value) {
            store[key] = value;
            store.saved = key;
        }
    });
    vm.runInContext(match[0], context);
    return { context, store };
}

test("updateScreenModels caches usable wlr models by connector name", () => {
    const { context, store } = cache({ "HDMI-A-1": "Old Panel" });
    context.updateScreenModels([
        { name: "DP-1", model: " Panel " },
        { name: "DP-2", model: "Unknown" },
        { name: "DP-3", model: "" },
        { model: "Missing Name" }
    ]);
    assert.deepEqual(JSON.parse(JSON.stringify(store.screenModels)), { "HDMI-A-1": "Old Panel", "DP-1": "Panel" });
    assert.equal(store.saved, "screenModels");
});

test("updateScreenModels skips saving when nothing changed", () => {
    const { context, store } = cache({ "DP-1": "Panel" });
    context.updateScreenModels([{ name: "DP-1", model: "Panel" }, { name: "DP-2", model: "Unknown" }]);
    assert.equal(store.saved, undefined);
});
