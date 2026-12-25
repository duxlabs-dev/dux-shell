import assert from "node:assert/strict";
import { existsSync, mkdtempSync, readFileSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join } from "node:path";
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

// Not singletons of the shell's own: the module of the runtime they are of, or the service
// their data is from.
const MODULES = { Hyprland: "Hyprland/_Ipc", Pipewire: "Services/Pipewire", PowerProfiles: "Services/UPower", UPower: "Services/UPower" };
// Parts of a singleton that are sent on their own.
const PARTS = { BarSettings: "SettingsData", HiddenDevices: "SessionData" };
const shellSource = service => source(`../Services/${service}.qml`, `../Common/${PARTS[service] ?? service}.qml`, `../Modules/DDash/${service}.qml`);
const sandboxSource = service => source(`../PluginRuntime/Services/${service}.qml`, `../PluginRuntime/Common/${PARTS[service] ?? service}.qml`, `../PluginRuntime/Modules/DDash/${service}.qml`, `../PluginRuntime/Quickshell/${MODULES[service]}/types/${service}.qml`);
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
    // Not where the user keeps their music.
    assert.deepEqual(media.activePlayer.metadata, {});
    const stream = { dbusName: "x", metadata: { "xesam:url": "https://example.org/song", "mpris:trackid": "/track/1", "xesam:comment": "x" } };
    assert.deepEqual(plain(Shared.read("MprisController", { activePlayer: stream, availablePlayers: [] }, ["media"])).activePlayer.metadata, { "xesam:url": "https://example.org/song", "mpris:trackid": "/track/1" });
    assert.equal("position" in media.activePlayer, false);
    assert.equal(media.availablePlayers.length, 2);
    assert.equal(media.availablePlayers[1], null);
    assert.equal(plain(Shared.read("MprisController", { activePlayer: null, availablePlayers: [] }, ["media"])).activePlayer, null);

    const compositor = { sortedToplevels: [{ appId: "firefox", title: "Bank", activated: true, wayland: {} }, null], windowKey: () => "window:1", windowPid: toplevel => toplevel.appId === "firefox" ? 4242 : 0, getFocusedScreenName: () => "", getScreenScale: () => 1, fullscreenToplevelOnScreen: () => false, maximizedWindowOnScreen: () => false };
    const windows = plain(Shared.read("CompositorService", compositor, ["compositor"]));
    assert.deepEqual(windows.sortedToplevels, [{ id: "window:1", appId: "firefox", title: "Bank", pid: 4242, activated: true, maximized: false, minimized: false, fullscreen: false }]);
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
        ["WeatherService", "forceRefresh", [], ["battery"]]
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

test("a player is only asked for what it can do", () => {
    const player = { dbusName: "one", length: 100, position: 5, canSeek: false, volume: 0.5, volumeSupported: true, loopState: 0, loopSupported: false };
    const chosen = [];
    const controller = { availablePlayers: [player], setActivePlayer: player => chosen.push(player.dbusName) };
    const ask = (...args) => Shared.invoke("MprisController", controller, "player", ["one", ...args]);
    assert.equal(Shared.invoke("MprisController", controller, "playerPosition", ["one"]), 5);
    assert.equal(Shared.invoke("MprisController", controller, "playerPosition", ["two"]), false);
    ask("position", 50);
    ask("loop", 2);
    ask("volume", 7);
    assert.deepEqual([player.position, player.loopState, player.volume], [5, 0, 1]);
    assert.equal(ask("volume"), false);
    ask("activate");
    assert.deepEqual(chosen, ["one"]);
});

test("windows and recording need a permission, playback does not", () => {
    assert.equal(Shared.guardOf("CompositorService", "window"), "compositor");
    assert.equal(Shared.guardOf("Pipewire", "setInputVolume"), "microphone");
    assert.equal(Shared.guardOf("Pipewire", "setInputMuted"), "microphone");
    assert.equal(Shared.guardOf("Pipewire", "setOutputVolume"), "");

    // A microphone is not to be had by calling it an output.
    const node = (id, isSink) => ({ id, isSink, audio: { volume: 0.5, muted: true } });
    const nodes = [node(1, true), node(2, false), { id: 3, isSink: true }];
    const service = { allNodes: nodes, setNodeVolume: (node, volume) => node.audio.volume = volume };
    assert.equal(Shared.invoke("Pipewire", service, "setOutputMuted", [2, false]), false);
    assert.equal(Shared.invoke("Pipewire", service, "setOutputVolume", [2, 1]), false);
    assert.equal(nodes[1].audio.muted, true);
    assert.equal(Shared.invoke("Pipewire", service, "setOutputVolume", [1, 9]), true);
    assert.equal(nodes[0].audio.volume, 2);
    assert.equal(Shared.invoke("Pipewire", service, "setInputMuted", [2, false]), true);
    assert.equal(nodes[1].audio.muted, false);
    assert.equal(Shared.invoke("Pipewire", service, "setOutputVolume", [3, 1]), false);

    const done = [];
    const toplevel = { close: () => done.push("close"), minimized: false };
    const compositor = { sortedToplevels: [toplevel], windowKey: () => "window:1", activateToplevel: () => done.push("activate") };
    assert.equal(Shared.invoke("CompositorService", compositor, "window", ["window:1", "activate"]), true);
    assert.equal(Shared.invoke("CompositorService", compositor, "window", ["window:1", "minimized"]), true);
    assert.equal(Shared.invoke("CompositorService", compositor, "window", ["window:2", "close"]), false);
    assert.equal(Shared.invoke("CompositorService", compositor, "window", ["window:1", "destroy"]), false);
    assert.deepEqual([done, toplevel.minimized], [["activate"], true]);
});

test("a node says what program it is, without serial numbers", () => {
    const service = { pipewireReady: true, sink: { id: 1 }, source: null, allNodes: [
        { id: 1, name: "out", isSink: true, type: 17, audio: { volume: 1, muted: false }, properties: { "device.api": "alsa", "device.serial": "secret" } },
        { id: 2, name: "camera", audio: null }
    ] };
    const shown = plain(Shared.read("Pipewire", service, ["audio"]));
    assert.deepEqual(shown.nodes.map(node => [node.id, node.properties]), [[1, { "device.api": "alsa" }]]);
    assert.deepEqual([shown.defaultSink, shown.defaultSource], [1, null]);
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

test("a bar is shown without what the user put on it, but for the plugin's own widgets", () => {
    const bar = {
        id: "main", position: 2, transparency: 0.8,
        leftWidgets: ["clock", "mine", { id: "theirs", token: "secret" }],
        centerWidgets: [{ id: "mine:left", size: 3 }],
        rightWidgets: null,
        clickThroughSecret: "x"
    };
    const settings = { barConfigs: [bar, null], barConfigCoversScreen: (config, screen) => screen.name === "DP-1", controlCenterWidgets: [{ id: "wifi" }, { id: "mine", width: 50 }], barIpcRevealStates: { main: true } };
    const context = { plugins: ["mine"], screens: [{ name: "DP-1" }, { name: "eDP-1" }] };
    const shown = plain(Shared.read("BarSettings", settings, ["own"], context));
    assert.deepEqual(shown.barConfigs, [{ id: "main", position: 2, transparency: 0.8, leftWidgets: ["mine"], centerWidgets: [{ id: "mine:left", size: 3 }], rightWidgets: [] }]);
    assert.deepEqual(shown.controlCenterWidgets, [{ id: "mine", width: 50 }]);
    assert.deepEqual(shown.barScreens, { main: ["DP-1"] });
    assert.deepEqual(shown.revealedBars, ["main"]);
    const open = plain(Shared.read("BarSettings", settings, ["own"], { ...context, open: true }));
    assert.equal(open.barConfigs[0].leftWidgets.length, 3);
});

test("notifications and programs are shown to a plugin that may see them, without what else they carry", () => {
    const notifications = { historyList: [{ id: 4, appName: "Mail", summary: "Hi", body: "x".repeat(5000), image: "/home/u/face.png", timestamp: 7 }], allWrappers: [null, { notification: { id: 9 }, appName: "Chat", summary: "Yo", time: new Date(5), actions: ["reply"] }] };
    const names = ["own", "more", "notifications"];
    assert.equal(plain(Shared.read("NotificationService", notifications, names)).historyList, undefined);
    const shown = plain(Shared.read("NotificationService", notifications, names.concat(["notifications_read"])));
    assert.equal(shown.historyList[0].body.length, 2048);
    assert.deepEqual(shown.shown, [{ id: "9", appName: "Chat", desktopEntry: "", summary: "Yo", body: "", urgency: 1, timestamp: 5 }]);
    assert.ok(!("image" in shown.historyList[0]));

    const dgop = { allProcesses: [{ pid: 1, command: "sh", fullCommand: "sh -c x", environ: "TOKEN=1" }] };
    assert.equal(plain(Shared.read("DgopService", dgop, ["system", "more"])).allProcesses, undefined);
    const [process] = plain(Shared.read("DgopService", dgop, ["system", "processes"])).allProcesses;
    assert.equal(process.fullCommand, "sh -c x");
    assert.ok(!("environ" in process));
});

test("a call does no more than what it is there for", () => {
    const calls = [];
    const made = (...names) => Object.fromEntries(names.map(name => [name, (...args) => (calls.push([name, ...args]), true)]));
    const did = (service, object, method, args) => {
        calls.length = 0;
        const result = Shared.invoke(service, object, method, args, "Papirus");
        return result === false ? false : plain(calls);
    };
    // mango starts programs for whoever asks it to.
    const mango = { ...made("dispatch"), available: true };
    assert.deepEqual(did("MangoService", mango, "dispatch", ["focusid client,12"]), [["dispatch", "focusid client,12"]]);
    for (const command of ["spawn sh", "focusid client,12;spawn sh", "focusid client,12\nspawn sh", "quit"])
        assert.equal(did("MangoService", mango, "dispatch", [command]), false, command);

    const settings = { ...made("updateDesktopWidgetInstance", "createDesktopWidgetInstance"), desktopWidgetInstances: [] };
    assert.deepEqual(did("SettingsData", settings, "updateDesktopWidgetInstance", ["dw_1", { enabled: false, widgetType: "theirs", config: {} }]), [["updateDesktopWidgetInstance", "dw_1", { enabled: false }]]);
    assert.equal(did("SettingsData", settings, "updateDesktopWidgetInstance", ["dw_1", { widgetType: "theirs" }]), false);
    settings.desktopWidgetInstances = new Array(8).fill({ widgetType: "mine" });
    assert.equal(did("SettingsData", settings, "createDesktopWidgetInstance", ["mine", "One more", {}]), false);
    assert.equal(did("SettingsData", settings, "createDesktopWidgetInstance", ["other", "Its first", {}]).length, 1);

    const theme = made("setDesiredTheme");
    assert.deepEqual(did("Theme", theme, "setDesiredTheme", ["image", "/home/u/a.png", true, "scheme-tonal-spot"]), [["setDesiredTheme", "image", "/home/u/a.png", true, "Papirus", "scheme-tonal-spot", null]]);
    assert.equal(did("Theme", theme, "setDesiredTheme", ["image", "/home/u/a.png", true, "x; rm"]), false);

    const island = made("publish");
    assert.deepEqual(did("IslandActivityService", island, "publish", ["mine", "a", { text: "Hi", image: "https://a.example/x", clickAction: "ipc", clickTarget: "theirs", clickMethod: "run" }]), [["publish", "mine", "a", { text: "Hi" }, true]]);
});

test("what a call leaves behind is undone when the worker stops", () => {
    assert.deepEqual(plain(Shared.leftBy("BarSettings", "setBarIpcReveal", ["main", true])), { method: "setBarIpcReveal", args: ["main", false] });
    assert.deepEqual(plain(Shared.leftBy("IslandActivityService", "publish", ["mine", "a", {}])), { method: "clearSource", args: ["mine"] });
    assert.equal(Shared.leftBy("AudioService", "setVolume", [4]), null);
    const cava = { refCount: 1 };
    Shared.invoke("CavaService", cava, "hold", []);
    assert.equal(cava.refCount, 2);
    Shared.invoke("CavaService", cava, "letGo", []);
    assert.equal(cava.refCount, 1);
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

test("a file the user chose is put where the plugin is told it is", () => {
    const plan = (paths, saving, options = {}) => plain(Shared.chosenPlan(paths.map(path => ({ path, real: path, folder: false, size: 10, ...options })), saving, "/home/u", ["/code/p", "/home/u/Pictures"], ["/home/u/Notes"], 7));
    assert.deepEqual(plan(["/home/u/Downloads/a.png"], false), { paths: ["/home/u/Downloads/a.png"], files: [{ from: "/home/u/Downloads/a.png", to: "/home/u/Downloads/a.png" }], late: false });
    // What the plugin has already, and what it can only have once it starts again.
    assert.deepEqual(plan(["/home/u/Pictures/a.png", "/home/u/Notes/a.txt"], false), { paths: ["/home/u/Pictures/a.png", "/home/u/Notes/a.txt"], files: [], late: false });
    assert.deepEqual([plan(["/mnt/usb/a.png"], false), plan(["/home/u/Work"], false, { folder: true }), plan(["/home/u/film.mkv"], false, { size: 1e10 })].map(({ files, late }) => [files, late]), Array(3).fill([[], true]));
    // Gone meanwhile.
    assert.deepEqual(plan(["/home/u/secret"], false, { real: "" }), { paths: [], files: [], late: false });

    assert.deepEqual(plan(["/home/u/out.txt"], true).files, [{ from: "/home/u/out.txt", to: "/home/u/out.txt" }]);
    assert.deepEqual(plan(["/home/u/Notes/out.txt"], true).files, []);
    // Nowhere to save to.
    assert.deepEqual(plan(["/home/u/gone/out.txt"], true, { real: "" }).paths, []);
    // Where the plugin cannot write a file of that name, it is told of another place.
    for (const path of ["/home/u/Pictures/out.png", "/mnt/usb/out.png"])
        assert.deepEqual(plan([path], true), { paths: ["/home/u/.saved/7/out.png"], files: [{ from: "/home/u/.saved/7/out.png", to: path }], late: false });
});

test("only the file that was chosen is copied, not what a link in its place leads to", { skip: existsSync("/proc/self/fd") ? false : "needs /proc" }, t => {
    const dir = realpathSync(mkdtempSync(join(tmpdir(), "plugin-files-")));
    t.after(() => rmSync(dir, { recursive: true, force: true }));
    const at = name => join(dir, name);
    const text = name => readFileSync(at(name), "utf8");
    const run = ({ command: [program, ...args] }) => spawnSync(program, args).status;
    writeFileSync(at("a b.txt"), "chosen");
    writeFileSync(at("private.txt"), "private");
    symlinkSync(at("private.txt"), at("link.txt"));

    assert.equal(run(Shared.givesFiles([{ from: at("a b.txt"), to: at("copy.txt") }])), 0);
    assert.equal(text("copy.txt"), "chosen");
    assert.notEqual(run(Shared.givesFiles([{ from: at("link.txt"), to: at("other.txt") }])), 0);
    assert.equal(existsSync(at("other.txt")), false);

    assert.equal(run(Shared.savesFile({ from: at("a b.txt"), to: at("new.txt") })), 0);
    assert.equal(text("new.txt"), "chosen");
    writeFileSync(at("new.txt"), "something longer than that");
    assert.equal(run(Shared.savesFile({ from: at("a b.txt"), to: at("new.txt") })), 0);
    assert.equal(text("new.txt"), "chosen");
    assert.notEqual(run(Shared.savesFile({ from: at("a b.txt"), to: at("link.txt") })), 0);
    assert.equal(text("private.txt"), "private");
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
            const shell = service in MODULES ? null : shellSource(service);
            const sandbox = sandboxSource(service);
            assert.ok(shell !== null || (!entry.props && !entry.read), service);
            for (const prop of (entry.props ?? []).concat(Object.keys(entry.read ?? {}))) {
                assert.ok(hasProperty(shell, prop), `${service}.${prop} is not a property of the shell's`);
                assert.ok(hasProperty(sandbox, prop), `${service}.${prop} is not a property of the sandbox's`);
            }
            for (const prop in entry.derive ?? {})
                assert.match(sandbox, new RegExp(`\\b(d|_sent|_bars|${service}\\?)\\.${prop}\\b|^    property var ${prop}:`, "m"), `${service}.${prop} is not read by the sandbox's`);
            for (const signal of entry.signals ?? []) {
                assert.ok(!shell || hasSignal(shell, signal), `${service}.${signal} is not a signal of the shell's`);
                assert.ok(hasSignal(sandbox, signal), `${service}.${signal} is not a signal of the sandbox's`);
            }
            for (const method in entry.calls ?? {}) {
                if (Shared.OWN_CALLS[service]?.includes(method))
                    continue;
                assert.ok(!shell || hasFunction(shell, method), `${service}.${method} is not a function of the shell's`);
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
