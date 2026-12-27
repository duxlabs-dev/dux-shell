import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const lockWallpaper = loadScript(new URL("../Common/LockWallpaper.js", import.meta.url));

test("the lock background follows the desktop video unless a custom path overrides it", () => {
    const cases = [
        ["", "/home/me/rain.mp4", "/home/me/rain.mp4", true],
        ["", "/home/me/sea.png", "/home/me/sea.png", false],
        ["/home/me/snow.png", "/home/me/rain.mp4", "/home/me/snow.png", false],
        ["/home/me/loop.webm", "/home/me/sea.png", "/home/me/loop.webm", true],
        ["", "#1e1e2e", "#1e1e2e", false],
        ["", "", "", false],
        ["", undefined, "", false]
    ];
    for (const [custom, desktop, expectedSource, expectedVideo] of cases) {
        assert.equal(lockWallpaper.source(custom, desktop), expectedSource);
        assert.equal(lockWallpaper.usesVideo(custom, desktop), expectedVideo);
    }
});
