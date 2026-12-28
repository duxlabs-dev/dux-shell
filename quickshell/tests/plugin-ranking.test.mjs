import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const rank = vm.createContext({});
vm.runInContext(readFileSync(new URL("../Common/PluginRanking.js", import.meta.url), "utf8").replace(".pragma library", ""), rank);

const NOW = Date.UTC(2026, 9, 10);
const DAY = 86400000;
const ago = days => new Date(NOW - days * DAY).toISOString();
const plugin = (id, extra) => Object.assign({ id, name: id, author: "a-" + id, category: "utilities", upvotes: 0, status: ["reviewed"], compositors: ["any"], screenshot: "x.png", created_at: ago(100), updated_at: ago(100) }, extra || {});
const ids = list => Array.from(list, p => p.id);

test("installed, broken, unmaintained and wrong-compositor plugins are never recommended", () => {
    const list = [plugin("mine", { installed: true, upvotes: 50 }), plugin("broken", { status: ["broken"], upvotes: 50 }), plugin("old", { status: ["unmaintained"], upvotes: 50 }), plugin("hypr", { compositors: ["hyprland"], upvotes: 50 }), plugin("ok", { upvotes: 1 })];
    assert.deepEqual(ids(rank.recommend(list, { now: NOW, compositor: "niri" })), ["ok"]);
    assert.deepEqual(ids(rank.recommend(list, { now: NOW, compositor: "hyprland" })), ["hypr", "ok"]);
});

test("an upvote is posted to the reactions of the plugin's GitHub issue only", () => {
    assert.equal(rank.issueReactionsPath("https://github.com/duxlabs-dev/dux-plugin-registry/issues/42"), "repos/duxlabs-dev/dux-plugin-registry/issues/42/reactions");
    assert.equal(rank.issueReactionsPath("https://github.com/a/b.c/issues/7#issuecomment-1"), "repos/a/b.c/issues/7/reactions");
    for (const url of ["", undefined, "https://example.com/a/b/issues/1", "https://github.com/a/b/pull/1", "https://github.com/a/b/issues/1/../../x", "https://github.com/a/b/issues/1 -f x=y", "http://github.com/a/b/issues/1", "https://github.com/../b/issues/1", "https://github.com/a/../issues/1", "https://github.com/./b/issues/1", "https://github.com/a/./issues/1"])
        assert.equal(rank.issueReactionsPath(url), "");
    assert.equal(rank.issueReactionsPath("https://github.com/a/.github/issues/3"), "repos/a/.github/issues/3/reactions");
});

test("the upvote count follows each click without double counting a vote the registry already has", () => {
    const click = (state, removed, created) => rank.nextUpvoteDelta(state, removed, created);
    // New vote, taken back, voted again.
    let delta = click(0, false, true);
    assert.equal(rank.upvoteCount(10, delta), 11);
    delta = click(delta, true, false);
    assert.equal(rank.upvoteCount(10, delta), 10);
    delta = click(delta, false, true);
    assert.equal(rank.upvoteCount(10, delta), 11);
    // The account had already voted before this session: GitHub answers 200, the registry count already holds it.
    delta = click(0, false, false);
    assert.equal(rank.upvoteCount(10, delta), 10);
    delta = click(delta, true, false);
    assert.equal(rank.upvoteCount(10, delta), 9);
    // A stale registry count never shows below zero.
    assert.equal(rank.upvoteCount(0, click(0, true, false)), 0);
    assert.equal(rank.upvoteCount(undefined, undefined), 0);
});

test("the reaction id is read from a gh reply, so the vote can be taken back", () => {
    const body = JSON.stringify({ id: 987, node_id: "x", user: { login: "someone", id: 5 }, content: "+1" });
    assert.equal(rank.reactionId("HTTP/2.0 201 Created\r\nEtag: \"a{b\"\r\n\r\n" + body), 987);
    assert.equal(rank.reactionId("HTTP/2.0 201 Created\r\nServer: github.com\r\n\r\n" + body), 987);
    assert.equal(rank.reactionId("HTTP/2.0 200 OK\n\n" + body), 987);
    for (const reply of ["", undefined, "HTTP/2.0 401 Unauthorized\n\n{\"message\":\"Bad credentials\"}", "HTTP/2.0 200 OK\n\n{\"id\":3,\"content\":\"heart\"}", "{not json"])
        assert.equal(rank.reactionId(reply), 0);
});

test("lists that are not real arrays (QML sequences) are still read", () => {
    const seq = items => Object.assign(Object.create(null), items, { length: items.length });
    assert.equal(rank.isUsable(plugin("a", { compositors: seq(["hyprland"]) }), "niri"), false);
    assert.equal(rank.isUsable(plugin("b", { status: seq(["broken"]) }), "niri"), false);
    assert.deepEqual(Array.from(rank.unsupportedOn(plugin("c", { compositors: seq(["hyprland"]) }), "niri")), ["hyprland"]);
});

const found = (list, query) => ids(list.filter(p => rank.searchRank(p, rank.searchPlan(list, query)) > 0));

test("a typo is forgiven, accents and camelCase do not matter", () => {
    const list = [plugin("wallpaperCarousel", { name: "Wallpaper Carousel" }), plugin("cafe", { name: "Café Timer" }), plugin("dockerManager", { name: "dockerManager" })];
    assert.deepEqual(found(list, "walpaper"), ["wallpaperCarousel"]);
    assert.deepEqual(found(list, "wallpapre"), ["wallpaperCarousel"]);
    assert.deepEqual(found(list, "carousle"), ["wallpaperCarousel"]);
    assert.deepEqual(found(list, "cafe"), ["cafe"]);
    assert.deepEqual(found(list, "manager"), ["dockerManager"]);
    assert.deepEqual(found(list, "dokcer"), ["dockerManager"]);
});

test("a huge query is cut to its first eight whole words of at most 100 characters", () => {
    const list = [plugin("orbitBluetooth", { name: "Orbit Bluetooth" }), plugin("weather", { name: "Weather" }), plugin("clock", { name: "World Clock" })];
    const tokens = query => Array.from(rank.searchPlan(list, query), t => t.token);
    assert.equal(tokens("aA".repeat(5000)).length, 8);
    assert.deepEqual(tokens("orbit " + "blutooth ".repeat(3000)), ["orbit", "blutooth", "blutooth", "blutooth", "blutooth", "blutooth", "blutooth", "blutooth"]);
    assert.deepEqual(found(list, "orbit " + "blutooth ".repeat(3000)), ["orbitBluetooth"]);
    assert.deepEqual(tokens("x".repeat(200)), ["x".repeat(100)]);
    assert.deepEqual(tokens("clock" + " ".repeat(94) + "weather"), ["clock"]);
    assert.deepEqual(ids(rank.closest(list, "weather ".repeat(8) + "qqqqqqqq qqqqqqqq", 4)), ["weather"]);
});

test("a correctly typed word never picks up look-alikes", () => {
    const list = [plugin("dark", { name: "Dark Mode" }), plugin("dank", { name: "Dank Clock" }), plugin("lock", { name: "Lock" })];
    assert.deepEqual(found(list, "dark"), ["dark"]);
    assert.deepEqual(found(list, "lock"), ["dank", "lock"]);
    assert.deepEqual(found(list, "zzzzzz"), []);
    assert.deepEqual(found(list, "do"), []);
});

test("dependencies are checked by command, libraries stay unknown", () => {
    const deps = ["curl", "jq", "wl-clipboard", "qt6-websockets", "imagemagick"];
    const states = rank.dependencyStates(deps, ["curl", "wl-copy", "convert"], ["curl", "jq", "wl-copy", "magick", "convert"]);
    assert.deepEqual(Array.from(states, s => s.name + ":" + s.state), ["curl:ok", "jq:missing", "wl-clipboard:ok", "qt6-websockets:unknown", "imagemagick:ok"]);
    // Before the lookup answers, or when it fails, nothing is reported missing.
    assert.deepEqual(Array.from(rank.dependencyStates(deps, [], []), s => s.state), ["unknown", "unknown", "unknown", "unknown", "unknown"]);
    assert.deepEqual(Array.from(rank.dependencyStates(["imagemagick"], [], ["magick"]), s => s.state), ["unknown"]);
    assert.deepEqual(Array.from(rank.dependencyCommands("lib; rm -rf")), []);
});

test("the report link is prefilled and only built for GitHub repositories", () => {
    const url = rank.issueReportUrl({ id: "clock", name: "World Clock", version: "1.2.0", repo: "https://github.com/ada/clock" }, { dms: "1.4.0", compositor: "niri" });
    assert.ok(url.startsWith("https://github.com/ada/clock/issues/new?title=%5BWorld%20Clock%5D%20&body="));
    const body = decodeURIComponent(url.split("&body=")[1]);
    assert.ok(body.includes("World Clock (`clock`) v1.2.0") && body.includes("**DMS:** 1.4.0") && body.includes("**Compositor:** niri"));
    assert.equal(rank.issueReportUrl({ id: "x", repo: "https://example.org/x" }, {}), "");
    assert.equal(rank.shareUrl({ issueUrl: "https://github.com/a/b/issues/1", repo: "https://github.com/a/b" }), "https://github.com/a/b/issues/1");
    assert.equal(rank.shareUrl({ repo: "javascript:alert(1)" }), "");
});
