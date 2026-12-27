import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const lockWallpaper = loadScript(new URL("../Common/LockWallpaper.js", import.meta.url));
const settingsSpec = loadScript(new URL("../Common/settings/SettingsSpec.js", import.meta.url)).SPEC;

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

test("lock screen video wallpaper playback is opt-in and only runs on an active video background", () => {
    assert.equal(settingsSpec.lockScreenVideoWallpaperEnabled.def, false);
    assert.equal(lockWallpaper.shouldPlayVideo(undefined, true, false, true, "/home/me/rain.mp4"), false);
    assert.equal(lockWallpaper.shouldPlayVideo(false, true, false, true, "/home/me/rain.mp4"), false);
    assert.equal(lockWallpaper.shouldPlayVideo(true, true, false, true, "/home/me/rain.mp4"), true);
    assert.equal(lockWallpaper.shouldPlayVideo(true, false, false, true, "/home/me/rain.mp4"), false);
    assert.equal(lockWallpaper.shouldPlayVideo(true, true, true, true, "/home/me/rain.mp4"), false);
    assert.equal(lockWallpaper.shouldPlayVideo(true, true, false, false, "/home/me/sea.png"), false);
    assert.equal(lockWallpaper.shouldPlayVideo(true, true, false, true, ""), false);
});
