import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const keys = loadScript(new URL("../Common/KeyUtils.js", import.meta.url));

const xkbStub = {
    fromName(name) {
        const names = {
            "bracketleft": 0x5b,
            "BracketLeft": 0x5b,
            "bracketright": 0x5d,
            "l": 0x6c,
            "L": 0x6c,
            "A": 0x61,
            "a": 0x61,
            "0xfc": 0xfc,
            "udiaeresis": 0xfc
        };
        return names[name] ?? 0;
    }
};

// Shaped like `dms keybinds keymap` on de:neo, where bracketleft sits on layer 4
// and so appears on no key's first level.
const neoKeymap = {
    keysyms: { 26: ["l"], 27: ["c"], 10: ["1"] },
};

const usKeymap = {
    keysyms: { 26: ["e"], 34: ["bracketleft"], 38: ["a"] },
};

test("a bracket that only exists on layer 4 is unreachable", () => {
    assert.equal(keys.keysymUnreachable("bracketleft", neoKeymap, xkbStub), true);
    assert.equal(keys.keysymUnreachable("bracketright", neoKeymap, xkbStub), true);
});

test("a key on the first level is fine", () => {
    assert.equal(keys.keysymUnreachable("l", neoKeymap, xkbStub), false);
    assert.equal(keys.keysymUnreachable("bracketleft", usKeymap, xkbStub), false);
});

test("letter case does not matter", () => {
    assert.equal(keys.keysymUnreachable("A", usKeymap, xkbStub), false);
    assert.equal(keys.keysymUnreachable("L", neoKeymap, xkbStub), false);
});

test("a key the resolver cannot name is never flagged", () => {
    assert.equal(keys.keysymUnreachable("F5", neoKeymap, xkbStub), false);
    assert.equal(keys.keysymUnreachable("XF86AudioPlay", neoKeymap, xkbStub), false);
    assert.equal(keys.keysymUnreachable("UnknownKeysym", neoKeymap, xkbStub), false);
});

test("a missing, empty or unchecked keymap never flags", () => {
    assert.equal(keys.keysymUnreachable("bracketleft", undefined, xkbStub), false);
    assert.equal(keys.keysymUnreachable("bracketleft", {}, xkbStub), false);
    assert.equal(keys.keysymUnreachable("bracketleft", { keysyms: {} }, xkbStub), false);
    assert.equal(keys.keysymUnreachable("", neoKeymap, xkbStub), false);
    assert.equal(keys.keysymUnreachable("bracketleft", neoKeymap), false);
});

// A second layout keeps the bind alive, so de,us must not be warned about.
test("a second layout group counts", () => {
    assert.equal(keys.keysymUnreachable("bracketleft", { keysyms: { 34: ["0xfc", "bracketleft"] } }, xkbStub), false);
});
