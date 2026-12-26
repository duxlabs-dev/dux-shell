import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const utils = loadScript(new URL("../Modals/DLauncherV2/ControllerUtils.js", import.meta.url));

test("file search input accepts slash and home paths", () => {
    assert.equal(utils.isFileSearchInput("/work/owo"), true);
    assert.equal(utils.isFileSearchInput("~/work/owo"), true);
    assert.equal(utils.isFileSearchInput("~"), false);
    assert.equal(utils.isFileSearchInput("owo"), false);
    assert.equal(utils.isFileSearchInput(""), false);
});

test("direct path parsing keeps type prefixes out of normal searches", () => {
    const cases = [
        ["/work/owo", "/work/owo"],
        ["/work/owo ", "/work/owo"],
        ["/home/nil/work/owo", "/home/nil/work/owo"],
        ["~/work/owo", "~/work/owo"],
        ["~/work/owo ", "~/work/owo"],
        ["/f /work/owo", "/work/owo"],
        ["/f ~/work/owo", "~/work/owo"],
        ["/d work/owo", "work/owo"],
        ["/f owo", null],
        ["/d owo", null],
        ["/f", null],
        ["/", null],
        ["~", null],
        ["owo", null],
        ["", null]
    ];
    for (const [query, expected] of cases)
        assert.equal(utils.parseDirectPathQuery(query), expected, query);
});

test("path candidates try the literal path before the home fallback", () => {
    const cases = [
        ["/work/owo", "/home/nil", ["/work/owo", "/home/nil/work/owo"]],
        ["work/owo", "/home/nil", ["/work/owo", "/home/nil/work/owo"]],
        ["work/owo/", "/home/nil/", ["/work/owo", "/home/nil/work/owo"]],
        ["~/work/owo", "/home/nil", ["/home/nil/work/owo"]],
        ["/home/nil/work/owo/", "/home/nil", ["/home/nil/work/owo"]],
        ["/home/nil", "/home/nil/", ["/home/nil"]],
        ["/", "/home/nil", ["/"]],
        ["//", "/home/nil", ["/"]],
        ["owo", "", ["/owo"]]
    ];
    for (const [path, home, expected] of cases)
        assert.equal(JSON.stringify(utils.resolvePathCandidates(path, home)), JSON.stringify(expected), path);
});

test("path probe parses the first existing candidate result", () => {
    assert.equal(JSON.stringify(utils.parseDirectPathProbe("dir\n/home/nil/work/owo", 0)), JSON.stringify({
        kind: "dir",
        path: "/home/nil/work/owo"
    }));
    assert.equal(JSON.stringify(utils.parseDirectPathProbe("file\n/tmp/a file\nwith newline", 0)), JSON.stringify({
        kind: "file",
        path: "/tmp/a file\nwith newline"
    }));
    assert.equal(utils.parseDirectPathProbe("", 1), null);
    assert.equal(utils.parseDirectPathProbe("dir\n", 0), null);
    assert.equal(utils.parseDirectPathProbe("other\n/tmp/a", 0), null);
    assert.equal(utils.parseDirectPathProbe("dir\n/tmp/a", 1), null);
});
