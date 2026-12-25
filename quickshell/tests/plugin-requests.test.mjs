import assert from "node:assert/strict";
import { existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const PluginCompat = loadScript(new URL("../Common/PluginCompat.js", import.meta.url));
const PluginScan = loadScript(new URL("../Common/PluginScan.js", import.meta.url));
const PluginApi = loadScript(new URL("../Common/PluginApi.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value ?? null));

function folder(t, files = {}) {
    const dir = realpathSync(mkdtempSync(join(tmpdir(), "plugin-requests-")));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    for (const [file, text] of Object.entries(files)) {
        mkdirSync(dirname(join(dir, file)), { recursive: true });
        writeFileSync(join(dir, file), text);
    }
    return dir;
}

function scan(dir) {
    const [program, ...args] = PluginCompat.command(dir);
    return PluginCompat.parse(spawnSync(program, args, { encoding: "utf8" }).stdout, dir);
}

const lacks = text => plain(PluginCompat.analyze({ "Widget.qml": PluginCompat.tokens(text) }, ["Widget.qml"], PluginApi).blockers);

test("a request the sandbox has no answer for is something the plugin lacks", () => {
    assert.deepEqual(lacks(`const id = DMSService.sendRequest("wallpaper.setConfig", {}, done);`), ["DMSService wallpaper.setConfig"]);
    assert.deepEqual(lacks(`onClicked: service.sendRequest( 'wellbeing.summary', null)`), ["DMSService wellbeing.summary"]);
    assert.deepEqual(lacks(`DMSService.sendRequest("clipboard.search", { limit: 5 }, show)`), []);
    // A plugin's own function of that name.
    assert.deepEqual(lacks(`backend.sendRequest("chat.history", {})`), []);
});

test("every group of requests the daemon answers is known", () => {
    const router = readFileSync(new URL("../../core/internal/server/router.go", import.meta.url), "utf8");
    const groups = Array.from(router.matchAll(/Handle(?:Prefix)?\("([a-z0-9]+)\./g), match => match[1]);
    assert.ok(groups.length > 10);
    assert.deepEqual(groups.filter(name => !PluginCompat.DAEMON.includes(name)), []);
});

test("tests, docs and examples of a plugin are not looked at, like in the other scan", t => {
    const dir = folder(t, {
        "demo/Widget.qml": "DMSService.sendRequest(\"clipboard.copy\")\n",
        "demo/parts/Row.qml": "Socket {\n",
        "demo/tests/Fake.qml": "XMLHttpRequest\n",
        "demo/parts/docs/Sample.qml": "XMLHttpRequest\n"
    });
    // The plugin's own folder may be called that.
    assert.deepEqual(plain(scan(join(dir, "demo"))), { "Widget.qml": ["request clipboard.copy"], "parts/Row.qml": ["type Socket"] });
    assert.deepEqual(plain(PluginCompat._ASIDE), plain(PluginScan._ASIDE));
});

test("a plugin that uses the camera is told from one with a type of that name", t => {
    const dir = folder(t, {
        "Mirror.qml": "import QtMultimedia\nCaptureSession {\n    camera: Camera {\n    }\n}\n",
        "Named.qml": "import QtMultimedia as Media\nMedia.Camera {\n}\n",
        "List.qml": "text: devices.videoInputs.length\n",
        "Scene.qml": "import QtQuick3D\nCamera {\n}\n"
    });
    const found = scan(dir);
    assert.deepEqual(Object.keys(found).filter(file => found[file].includes("device camera")).sort(), ["List.qml", "Mirror.qml", "Named.qml"]);
    for (const file in found)
        assert.equal(PluginCompat.tokens(readFileSync(join(dir, file), "utf8")).includes("device camera"), found[file].includes("device camera"));
});

test("only values a request takes are passed on, within limits", () => {
    const params = (method, given) => plain(PluginCompat.requestParams(method, given));
    assert.deepEqual(params("clipboard.search", { query: "x".repeat(9000), limit: 1e9, offset: -4, path: "/etc/passwd" }), { limit: 2000, offset: 0, query: "x".repeat(256) });
    assert.deepEqual(params("clipboard.copyEntry", { id: 7, textOnly: true, cut: true }), { id: 7, textOnly: true });
    for (const id of ["7", 0, -1, 1.5, NaN, undefined])
        assert.equal(params("clipboard.deleteEntry", { id }), null);
    // A weather provider can be the command of another plugin.
    assert.deepEqual(params("weather.get", { latitude: 10.123456, longitude: -20, providers: ["openmeteo", "plugin_other", "../x"] }), { latitude: 10.123, longitude: -20, providers: ["openmeteo"], air_quality: false });
    assert.equal(params("weather.get", { latitude: 91, longitude: 0 }), null);
    // Where the file is would tell whether it is there.
    assert.deepEqual(params("mime.getDefault", { path: "/somewhere/private/a.pdf" }), { path: "/nonexistent/a.pdf" });
    assert.equal(params("mime.getDefault", { path: "/somewhere/.." }), null);
    assert.equal(params("mime.queryDefaults", { mimeTypes: ["text/plain", "../x"] }), null);
});

test("the clipboard history is only read once the user allowed it", () => {
    const allowed = (method, has) => PluginCompat.requestAllowed(method, { derived: true, ...has });
    for (const method of PluginCompat.REQUESTS.filter(name => name.startsWith("clipboard.")))
        assert.equal(allowed(method), "ask", method);
    assert.equal(allowed("clipboard.search", { clipboardRead: true }), "yes");
    assert.equal(allowed("mime.getDefault"), "yes");
    // A manifest that lists what it needs gets what was copied last, not what was before.
    assert.equal(allowed("clipboard.paste", { derived: false, clipboardRead: true }), "yes");
    assert.equal(allowed("clipboard.getHistory", { derived: false, clipboardRead: true }), "no");
    assert.equal(allowed("weather.get", { derived: false }), "no");
});

test("an entry too large for a plugin is an error, not silence", () => {
    assert.equal(PluginCompat.requestAnswer("clipboard.getEntry", { data: "x".repeat(4 << 20) }), null);
    assert.equal(PluginCompat.requestAnswer("clipboard.getHistory", Array(5000).fill({})).length, 2000);
});

test("a plugin copies its own files and no others", { skip: existsSync("/proc/self/fd") ? false : "needs /proc" }, t => {
    const dir = folder(t, { "home/own.txt": "mine", "home/-n b.txt": "odd name", "private/key.txt": "not the plugin's", "home-other/x.txt": "next to it" });
    const home = join(dir, "home"), base = join(dir, "copies");
    symlinkSync("own.txt", join(home, "inside.txt"));
    symlinkSync(join(dir, "private/key.txt"), join(home, "outside.txt"));
    symlinkSync(join(dir, "private"), join(home, "folder"));
    spawnSync("mkfifo", [join(home, "pipe")]);
    const copy = (files, most = 1000, roots = [join(dir, "nothing"), home]) => {
        const [program, ...args] = PluginCompat.copyCommand(base, most, roots, files);
        const run = spawnSync(program, args, { encoding: "utf8", timeout: 5000 });
        return run.status === 0 ? files.map((file, i) => readFileSync(join(run.stdout, String(i), file.slice(file.lastIndexOf("/") + 1)), "utf8")) : run.status;
    };
    assert.deepEqual(copy([join(home, "own.txt"), join(home, "-n b.txt"), join(home, "inside.txt")]), ["mine", "odd name", "mine"]);
    for (const file of ["outside.txt", "folder/key.txt", "../private/key.txt", "../home-other/x.txt", "pipe", "gone.txt"])
        assert.equal(copy([home + "/" + file]), 2, file);
    // All of them together.
    assert.equal(copy([join(home, "own.txt"), join(home, "own.txt")], 7), 3);
    // What was refused leaves nothing behind.
    assert.equal(readdirSync(base).length, 1);
    for (let i = 0; i < 6; i++)
        copy([join(home, "own.txt")]);
    assert.equal(readdirSync(base).length, 4);
});
