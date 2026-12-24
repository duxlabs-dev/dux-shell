import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const Shared = loadScript(new URL("../Common/PluginShared.js", import.meta.url));

const plain = value => JSON.parse(JSON.stringify(value));

function source(...candidates) {
    for (const candidate of candidates) {
        const url = new URL(candidate, import.meta.url);
        if (existsSync(url))
            return readFileSync(url, "utf8");
    }
    throw new Error("none of " + candidates.join(", ") + " exists");
}

const shellSource = service => source(`../Services/${service}.qml`, `../Common/${service}.qml`);
const sandboxSource = service => source(`../PluginRuntime/Services/${service}.qml`, `../PluginRuntime/Common/${service}.qml`);
const hasProperty = (text, name) => new RegExp(`^    (?:readonly )?property [\\w<>.]+ ${name}\\b`, "m").test(text);
const hasSignal = (text, name) => new RegExp(`^    signal ${name}\\b`, "m").test(text);
const hasFunction = (text, name) => new RegExp(`^    function ${name}\\(`, "m").test(text);

test("only granted properties of a service are shown", () => {
    const battery = { batteryAvailable: true, batteryLevel: 42, isCharging: false, device: { serial: "secret" }, refCount: 3 };
    const shown = plain(Shared.read("BatteryService", battery, ["battery"]));
    assert.equal(shown.batteryLevel, 42);
    assert.equal(shown.batteryAvailable, true);
    assert.equal("device" in shown, false);
    assert.equal("refCount" in shown, false);
    assert.deepEqual(plain(Shared.read("BatteryService", battery, ["weather", "network"])), {});
    assert.deepEqual(plain(Shared.read("BatteryService", battery, [])), {});
    assert.deepEqual(plain(Shared.read("BatteryService", null, ["battery"])), {});
    assert.deepEqual(plain(Shared.read("NoSuchService", battery, ["battery"])), {});

    const session = { doNotDisturb: true, doNotDisturbUntil: 5, wallpaperPath: "/w.png", weatherLocation: "Paris", nightModeEnabled: true, launcherQueryHistory: ["private"] };
    assert.deepEqual(Object.keys(plain(Shared.read("SessionData", session, ["notifications"]))).sort(), ["doNotDisturb", "doNotDisturbUntil"]);
    const both = plain(Shared.read("SessionData", session, ["notifications", "wallpaper"]));
    assert.equal(both.wallpaperPath, "/w.png");
    assert.equal(both.doNotDisturb, true);
    assert.equal("weatherLocation" in both, false);
    assert.equal("launcherQueryHistory" in both, false);
});

test("picking takes the values that are there and no functions", () => {
    const source = { a: 1, b: false, c: "", d: null, f: () => 1, secret: "x" };
    assert.deepEqual(plain(Shared.pick(source, ["a", "b", "c", "d", "e", "f"])), { a: 1, b: false, c: "" });
});

test("nodes, players and windows are reduced to plain fields", () => {
    const node = { id: 7, name: "alsa_output", description: "Speakers", isSink: true, audio: { volume: 0.5, muted: true, channels: [1, 2] }, properties: { "device.serial": "x" } };
    const service = { sink: node, source: null, sinkVolumePercent: 50, displayName: n => "My " + n.description, sinkIcon: () => "headset", getMaxVolumePercent: () => 150 };
    const audio = plain(Shared.read("AudioService", service, ["audio"]));
    assert.deepEqual(audio.sink, { id: 7, name: "alsa_output", description: "Speakers", nickname: "", displayName: "My Speakers", icon: "headset", maxVolume: 150, audio: { volume: 0.5, muted: true } });
    assert.equal(audio.source, null);
    assert.equal(audio.sinkVolumePercent, 50);

    const player = { identity: "Player", dbusName: "org.mpris.MediaPlayer2.x", trackTitle: "Song", isPlaying: true, position: 12.5, length: 200, canGoNext: true, metadata: { "xesam:url": "file:///home/user/private.mp3" } };
    const media = plain(Shared.read("MprisController", { activePlayer: player, availablePlayers: [player, null] }, ["media"]));
    assert.equal(media.activePlayer.trackTitle, "Song");
    assert.equal(media.activePlayer.isPlaying, true);
    assert.equal(media.activePlayer.canGoNext, true);
    assert.equal(media.activePlayer.canSeek, false);
    assert.equal("metadata" in media.activePlayer, false);
    assert.equal("position" in media.activePlayer, false);
    assert.equal(media.availablePlayers.length, 2);
    assert.equal(media.availablePlayers[1], null);
    assert.equal(plain(Shared.read("MprisController", { activePlayer: null, availablePlayers: [] }, ["media"])).activePlayer, null);

    const compositor = { sortedToplevels: [{ appId: "firefox", title: "Bank", activated: true, wayland: {} }, null], windowPid: toplevel => toplevel.appId === "firefox" ? 4242 : 0, getFocusedScreenName: () => "", getScreenScale: () => 1, fullscreenToplevelOnScreen: () => false, maximizedWindowOnScreen: () => false };
    const windows = plain(Shared.read("CompositorService", compositor, ["compositor"]));
    assert.deepEqual(windows.sortedToplevels, [{ appId: "firefox", title: "Bank", pid: 4242, activated: true, maximized: false, minimized: false, fullscreen: false }]);
});

test("calls need a granted permission and valid arguments", () => {
    const allowed = (service, method, args, names) => plain(Shared.callArguments(service, method, args, names));
    assert.deepEqual(allowed("SessionData", "setDoNotDisturb", [true, 30], ["notifications"]), [true, 30]);
    assert.deepEqual(allowed("SessionData", "setDoNotDisturb", [false], ["notifications"]), [false]);
    assert.deepEqual(allowed("AudioService", "playNormalNotificationSound", [], ["audio"]), []);
    assert.deepEqual(allowed("AudioService", "playNormalNotificationSound", undefined, ["audio"]), []);
    assert.deepEqual(allowed("AudioService", "setVolume", [40], ["battery", "audio"]), [40]);
    assert.deepEqual(allowed("MprisController", "player", ["org.mpris.MediaPlayer2.x", "next"], ["media"]), ["org.mpris.MediaPlayer2.x", "next"]);

    for (const [service, method, args, names] of [
        ["SessionData", "setDoNotDisturb", [true], ["wallpaper"]],
        ["SessionData", "setDoNotDisturb", [true], []],
        ["SessionData", "setDoNotDisturb", ["yes"], ["notifications"]],
        ["SessionData", "setDoNotDisturb", [true, "30"], ["notifications"]],
        ["SessionData", "setDoNotDisturb", [true, 30, "screenshare"], ["notifications"]],
        ["SessionData", "setDoNotDisturb", [true, Infinity], ["notifications"]],
        ["SessionData", "saveSettings", [], ["notifications"]],
        ["SessionData", "setIdleInhibited", [true], ["notifications"]],
        ["SessionData", "constructor", [], ["notifications"]],
        ["SessionData", "toString", [], ["notifications"]],
        ["SessionData", "__proto__", [], ["notifications"]],
        ["SessionData", 5, [], ["notifications"]],
        ["AudioService", "setVolume", ["loud"], ["audio"]],
        ["AudioService", "setSoundTheme", ["x"], ["audio"]],
        ["BatteryService", "setVolume", [40], ["audio"]],
        ["MprisController", "player", ["x".repeat(300), "next"], ["media"]],
        ["WeatherService", "forceRefresh", [], ["weather"]]
    ])
        assert.equal(allowed(service, method, args, names), null, `${service}.${method}(${JSON.stringify(args)})`);
});

test("calls reach the service and the named player", () => {
    const calls = [];
    Shared.invoke("SessionData", { setDoNotDisturb: (...args) => calls.push(args) }, "setDoNotDisturb", [true, 30]);
    assert.deepEqual(calls, [[true, 30]]);

    const made = [];
    const player = name => ({ dbusName: name, canSeek: true, length: 100, position: 95, next: () => made.push(name + " next"), togglePlaying: () => made.push(name + " toggle"), raise: () => made.push(name + " raise") });
    const first = player("one");
    const second = player("two");
    const controller = { availablePlayers: [first, null, second] };
    assert.equal(Shared.invoke("MprisController", controller, "player", ["two", "next"]), true);
    assert.equal(Shared.invoke("MprisController", controller, "player", ["one", "togglePlaying"]), true);
    assert.deepEqual(made, ["two next", "one toggle"]);
    assert.equal(Shared.invoke("MprisController", controller, "player", ["three", "next"]), false);
    // Not a player control.
    assert.equal(Shared.invoke("MprisController", controller, "player", ["one", "raise"]), false);
    assert.equal(Shared.invoke("MprisController", controller, "player", ["one", "constructor"]), false);
    assert.deepEqual(made, ["two next", "one toggle"]);
    assert.equal(Shared.invoke("MprisController", controller, "player", ["one", "seek", 30]), true);
    assert.equal(first.position, 100);
    Shared.invoke("MprisController", controller, "player", ["one", "seek", -500]);
    assert.equal(first.position, 0);
    assert.equal(second.position, 95);
});

test("signal arguments become plain data", () => {
    assert.deepEqual(plain(Shared.plainArguments([{ preparingForSleep: true, nested: { a: 1 } }, 5, () => 1, undefined])), [{ preparingForSleep: true, nested: { a: 1 } }, 5, null, null]);
    assert.equal(Shared.plainArguments(new Array(20).fill(1)).length, 8);
});

test("derived values come from the shell's functions", () => {
    const battery = { batteryLevel: 40, formatTimeRemaining: () => "2h 5m", getBatteryIcon: () => "battery_4_bar", formatPowerRate: compact => compact ? "-9W" : "-9.2W" };
    const shown = plain(Shared.read("BatteryService", battery, ["battery"]));
    assert.equal(shown.timeRemaining, "2h 5m");
    assert.equal(shown.batteryIcon, "battery_4_bar");
    assert.equal(shown.powerRate, "-9.2W");
    assert.equal(shown.powerRateCompact, "-9W");

    const screens = [{ name: "DP-1" }, { name: "eDP-1" }];
    const compositor = { sortedToplevels: [], windowPid: () => 0, getFocusedScreenName: () => "eDP-1", getScreenScale: screen => screen.name === "DP-1" ? 1.5 : 0, fullscreenToplevelOnScreen: name => name === "DP-1", maximizedWindowOnScreen: () => false };
    const where = plain(Shared.read("CompositorService", compositor, ["compositor"], { screens }));
    assert.equal(where.focusedScreenName, "eDP-1");
    assert.deepEqual(where.screenScales, { "DP-1": 1.5, "eDP-1": 1 });
    assert.deepEqual(where.fullscreenScreens, ["DP-1"]);
    assert.deepEqual(where.maximizedScreens, []);
    // A throwing function costs only its own value.
    const broken = plain(Shared.read("CompositorService", Object.assign({}, compositor, { getFocusedScreenName: () => { throw new Error("no compositor"); } }), ["compositor"], { screens }));
    assert.equal(broken.focusedScreenName, null);
    assert.deepEqual(broken.fullscreenScreens, ["DP-1"]);
});

test("only workers with full access see the settings of other plugins", () => {
    const settings = {
        launcherPluginVisibility: { mine: { allowWithoutTrigger: false }, theirs: { allowWithoutTrigger: true } },
        desktopWidgetInstances: [{ id: "dw_1", widgetType: "mine", config: { a: 1 } }, { id: "dw_2", widgetType: "theirs", config: { secret: "x" } }, { id: "dw_3", widgetType: "desktopClock" }, null]
    };
    const own = plain(Shared.read("SettingsData", settings, ["own"], { plugins: ["mine"] }));
    assert.deepEqual(own.launcherPluginVisibility, { mine: { allowWithoutTrigger: false } });
    assert.deepEqual(own.desktopWidgetInstances, [{ id: "dw_1", widgetType: "mine", config: { a: 1 } }]);
    assert.deepEqual(plain(Shared.read("SettingsData", settings, ["own"], { plugins: [] })), { launcherPluginVisibility: {}, desktopWidgetInstances: [] });
    const open = plain(Shared.read("SettingsData", settings, ["own"], { plugins: ["mine"], open: true }));
    assert.equal(open.desktopWidgetInstances.length, 3);
    assert.deepEqual(Object.keys(open.launcherPluginVisibility), ["mine", "theirs"]);
});

test("calls can only name the worker's own plugins, files and entries", () => {
    const editor = { id: "org.example.Editor", command: ["editor"], actions: [{ id: "new-window", command: ["editor", "--new"] }] };
    const resolve = {
        plugin: id => id === "mine" ? id : null,
        instance: id => id === "dw_1" ? id : null,
        entry: id => id === editor.id ? editor : null,
        image: path => path.startsWith("/home/u/Pictures/") ? path : null
    };
    const allowed = (service, method, args, names) => plain(Shared.callArguments(service, method, args, names, resolve));
    assert.deepEqual(allowed("SettingsData", "setPluginAllowWithoutTrigger", ["mine", false], ["own"]), ["mine", false]);
    assert.equal(allowed("SettingsData", "setPluginAllowWithoutTrigger", ["theirs", false], ["own"]), null);
    assert.equal(allowed("SettingsData", "setPluginAllowWithoutTrigger", ["mine", "no"], ["own"]), null);
    assert.deepEqual(allowed("SettingsData", "updateDesktopWidgetInstanceConfig", ["dw_1", { size: 3, nested: { a: [1] } }], ["own"]), ["dw_1", { size: 3, nested: { a: [1] } }]);
    assert.equal(allowed("SettingsData", "updateDesktopWidgetInstanceConfig", ["dw_2", { size: 3 }], ["own"]), null);
    assert.equal(allowed("SettingsData", "updateDesktopWidgetInstanceConfig", ["dw_1", [1, 2]], ["own"]), null);
    assert.equal(allowed("SettingsData", "updateDesktopWidgetInstanceConfig", ["dw_1", { big: "x".repeat(20000) }], ["own"]), null);
    assert.deepEqual(allowed("SessionData", "updateDesktopWidgetInstancePosition", ["dw_1", "DP-1", { x: 0.5 }], ["own"]), ["dw_1", "DP-1", { x: 0.5 }]);
    assert.equal(allowed("SessionData", "updateDesktopWidgetInstancePosition", ["dw_2", "DP-1", { x: 0.5 }], ["own"]), null);
    for (const method of ["set", "updateDesktopWidgetInstance", "updateBarConfig", "setPluginSetting", "savePluginSettings", "createDesktopWidgetInstance"])
        assert.equal(allowed("SettingsData", method, ["dw_1", {}], ["own"]), null, method);

    // The shell launches its own copy of the entry, never one a plugin sends.
    const launch = Shared.callArguments("SessionService", "launchDesktopEntry", [editor.id, false], ["apps"], resolve);
    assert.equal(launch[0], editor);
    assert.equal(allowed("SessionService", "launchDesktopEntry", ["evil"], ["apps"]), null);
    assert.equal(allowed("SessionService", "launchDesktopEntry", [{ id: editor.id, command: ["sh"] }], ["apps"]), null);
    assert.equal(allowed("SessionService", "launchDesktopEntry", [editor.id, false, ["--exec", "sh"]], ["apps"]), null);
    assert.equal(allowed("SessionService", "launchDesktopEntry", [editor.id], ["session"]), null);
    const started = [];
    const session = { launchDesktopEntry: (...args) => started.push(args), launchDesktopAction: (...args) => started.push(args) };
    assert.equal(Shared.invoke("SessionService", session, "launchDesktopEntry", [editor, false]), true);
    assert.equal(Shared.invoke("SessionService", session, "launchDesktopAction", [editor, "new-window", false]), true);
    assert.equal(Shared.invoke("SessionService", session, "launchDesktopAction", [editor, "no-such-action", false]), false);
    assert.deepEqual(started, [[editor, false], [editor, editor.actions[0], false]]);

    assert.deepEqual(allowed("SessionData", "setWallpaper", ["/home/u/Pictures/a.PNG"], ["wallpaper"]), ["/home/u/Pictures/a.PNG"]);
    assert.deepEqual(allowed("SessionData", "setMonitorWallpaper", ["DP-1", ""], ["wallpaper"]), ["DP-1", ""]);
    for (const path of ["/home/u/.ssh/id_ed25519", "/home/u/Pictures/a.sh", "/home/u/Documents/a.png", "a.png", 7, null])
        assert.equal(allowed("SessionData", "setWallpaper", [path], ["wallpaper"]), null, String(path));
    // Without resolvers nothing can be named.
    assert.equal(Shared.callArguments("SessionData", "setWallpaper", ["/home/u/Pictures/a.png"], ["wallpaper"]), null);
    assert.equal(Shared.callArguments("SettingsData", "setPluginAllowWithoutTrigger", ["mine", false], ["own"]), null);

    assert.deepEqual(allowed("DgopService", "addRef", [["cpu", "memory"]], ["system"]), [["cpu", "memory"]]);
    assert.deepEqual(allowed("DgopService", "addRef", [[]], ["system"]), [[]]);
    // Process lists contain command lines.
    for (const modules of [["processes"], ["cpu", "process-io"], "cpu", [5], new Array(20).fill("cpu")])
        assert.equal(allowed("DgopService", "addRef", [modules], ["system"]), null, JSON.stringify(modules));
    assert.equal(allowed("DgopService", "setSortBy", ["cpu"], ["system"]), null);
    assert.equal(allowed("NiriService", "send", [{ Action: { Spawn: { command: ["sh"] } } }], ["compositor"]), null);
    assert.deepEqual(allowed("NiriService", "focusWindow", [12], ["compositor"]), [12]);
});

test("worker paths map to host paths", () => {
    const granted = ["/home/u/Pictures", "/home/u/.config/dms/plugins"];
    const at = path => Shared.hostPath(path, "/home/u/.local/share/dms/plugin-homes/shared", "/home/u", granted);
    assert.equal(at("/home/u/Pictures/a.png"), "/home/u/Pictures/a.png");
    assert.equal(at("/home/u/.cache/plugin/a.png"), "/home/u/.local/share/dms/plugin-homes/shared/.cache/plugin/a.png");
    assert.equal(at("/home/u/Picturesque/a.png"), "/home/u/.local/share/dms/plugin-homes/shared/Picturesque/a.png");
    // Only inside the worker, or not a clean path.
    for (const path of ["/tmp/a.png", "/etc/passwd", "/home/u", "/home/u/Pictures/../.ssh/a.png", "/home/u/./a.png", "relative/a.png", "", null])
        assert.equal(at(path), null, String(path));
    // Full access: no home of its own.
    assert.equal(Shared.hostPath("/tmp/a.png", "", "/home/u", []), "/tmp/a.png");
    assert.equal(Shared.hostPath("/home/u/a/../b.png", "", "/home/u", []), null);
});

test("ref calls are paired with their release", () => {
    assert.deepEqual(plain(Shared.refOf("DgopService", "addRef", ["system"])), { release: "removeRef", releases: false });
    assert.deepEqual(plain(Shared.refOf("DgopService", "removeRef", ["system"])), { release: "removeRef", releases: true });
    assert.deepEqual(plain(Shared.refOf("DgopService", "removeGpuPciId", ["system"])), { release: "removeGpuPciId", releases: true });
    assert.equal(Shared.refOf("DgopService", "addRef", ["battery"]), null);
    assert.equal(Shared.refOf("AudioService", "setVolume", ["audio"]), null);
    for (const name in Shared.STATE) {
        for (const service in Shared.STATE[name]) {
            const entry = Shared.STATE[name][service];
            for (const hold in entry.refs ?? {}) {
                assert.ok(entry.calls[hold], `${service}.${hold}`);
                assert.ok(entry.calls[entry.refs[hold]], `${service}.${entry.refs[hold]}`);
            }
        }
    }
});

// Catches renames in the shell that the tables miss.
test("everything in the tables exists in the shell and the sandbox", () => {
    for (const name in Shared.STATE) {
        for (const service in Shared.STATE[name]) {
            const entry = Shared.STATE[name][service];
            const shell = shellSource(service);
            const sandbox = sandboxSource(service);
            for (const prop of (entry.props ?? []).concat(Object.keys(entry.read ?? {}))) {
                assert.ok(hasProperty(shell, prop), `${service}.${prop} is not a property of the shell's`);
                assert.ok(hasProperty(sandbox, prop), `${service}.${prop} is not a property of the sandbox's`);
            }
            for (const prop in entry.derive ?? {})
                assert.match(sandbox, new RegExp(`\\b(d|_sent)\\.${prop}\\b|^    property var ${prop}:`, "m"), `${service}.${prop} is not read by the sandbox's`);
            for (const signal of entry.signals ?? []) {
                assert.ok(hasSignal(shell, signal), `${service}.${signal} is not a signal of the shell's`);
                assert.ok(hasSignal(sandbox, signal), `${service}.${signal} is not a signal of the sandbox's`);
            }
            for (const method in entry.calls ?? {}) {
                if (service === "MprisController" && method === "player")
                    continue;
                assert.ok(hasFunction(shell, method), `${service}.${method} is not a function of the shell's`);
                assert.ok(hasFunction(sandbox, method), `${service}.${method} is not a function of the sandbox's`);
            }
        }
    }
    const shown = [...Object.entries(Shared.OPEN), ["SettingsData", Shared.SETTINGS], ["SessionData", Shared.SESSION]];
    for (const [service, props] of shown) {
        for (const prop of props) {
            assert.ok(hasProperty(shellSource(service), prop), `${service}.${prop} is not a property of the shell's`);
            assert.ok(hasProperty(sandboxSource(service), prop), `${service}.${prop} is not a property of the sandbox's`);
        }
    }
    for (const [, signal] of shellSource("DMSService").matchAll(/^    signal (\w+)/gm))
        assert.ok(hasSignal(sandboxSource("DMSService"), signal), signal);
});
