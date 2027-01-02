import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const DefaultApps = loadScript(new URL("../Common/DefaultApps.js", import.meta.url));

test("file manager default includes inode/directory and never claims x-scheme-handler/file", () => {
    const mimes = DefaultApps.MIME_TYPES[DefaultApps.CATEGORY.FileManager];
    assert.ok(mimes.includes("inode/directory"));
    assert.ok(!mimes.includes("x-scheme-handler/file"));
});
