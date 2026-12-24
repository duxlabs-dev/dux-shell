import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const Catalog = loadScript(new URL("../PluginRuntime/Runtime/Catalog.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));
const folder = new URL("../translations/poexports/", import.meta.url);

test("the translations we ship read the same from the text of their files", () => {
    for (const file of readdirSync(folder).filter(name => name.endsWith(".json"))) {
        const text = readFileSync(new URL(file, folder), "utf8");
        const contexts = Catalog.contexts(text);
        const all = JSON.parse(text);
        // Every 25th, and all that have something escaped in them.
        for (const context of Object.keys(all).filter((name, i) => i % 25 === 0 || /["\\\n]/.test(name)))
            assert.deepEqual(plain(contexts[context]), all[context], `${file}: ${context}`);
    }
});

test("a term without its context gets the first translation there is", () => {
    const text = JSON.stringify({
        "Open": { "Open": "" },
        "verb": { "Open": "Öffnen", "Say \"hi\"": "Sag \"hallo\"" },
        "state": { "Open": "Offen" }
    }, null, 2);
    const terms = Catalog.terms(text);
    assert.equal(terms["Open"], "Öffnen");
    assert.equal(terms["Say \"hi\""], "Sag \"hallo\"");
    assert.equal(terms["verb"], undefined);
    assert.equal(terms["constructor"], undefined);
    assert.equal(Catalog.contexts(text)["constructor"], undefined);
});
