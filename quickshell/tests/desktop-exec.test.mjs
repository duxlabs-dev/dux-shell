import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const DesktopExec = loadScript(new URL("../Common/DesktopExec.js", import.meta.url));
const hostile = "https://x.test/?q='$(echo pwned)`echo pwned`\"; echo pwned; '";

const argv = (exec, positions, ...args) => execFileSync("sh", ["-c", DesktopExec.shellScript(exec, positions), "sh", ...args], { encoding: "utf8" }).trim().split("\n");

test("the url reaches the program as one argument however the Exec line quotes its field code", () => {
    const url = { u: 1, U: 1, f: 1, F: 1 };
    for (const [exec, expected] of [
        ["printf '[%%s]\\n' %u", [`[${hostile}]`]],
        ["printf '[%%s]\\n' '%u'", [`[${hostile}]`]],
        ["printf '[%%s]\\n' \"%U\"", [`[${hostile}]`]],
        ["printf '[%%s]\\n' --new-window '--url=%f' %i %c", ["[--new-window]", `[--url=${hostile}]`]],
        ["printf '[%%s]\\n' \"--url=%u\" %k", [`[--url=${hostile}]`]],
        ["printf '[%%s]\\n' --new-tab", ["[--new-tab]", `[${hostile}]`]],
        ["printf '[%%s]\\n' \"$@\" $1 %u", [`[${hostile}]`]]
    ])
        assert.deepEqual(argv(exec, url, hostile), expected, exec);
});

test("files and uris read their own positional parameters", () => {
    const positions = { f: 1, F: 1, u: 2, U: 2 };
    assert.deepEqual(argv("printf '[%%s]\\n' %F '%u'", positions, "/tmp/a 'b'.txt", "file:///tmp/a 'b'.txt"), ["[/tmp/a 'b'.txt]", "[file:///tmp/a 'b'.txt]"]);
    assert.deepEqual(argv("printf '[%%s]\\n'", positions, "/tmp/$(x).txt", "file:///tmp/$(x).txt"), ["[/tmp/$(x).txt]"]);
});
