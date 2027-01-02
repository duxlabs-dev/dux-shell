import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const read = name => readFileSync(new URL(`../Services/${name}.qml`, import.meta.url), "utf8");
const slice = (source, from, to) => source.slice(source.indexOf(from), source.indexOf(to, source.indexOf(from)));
const code = slice(read("LaunchTracker"), "    function resolveLaunchId(", "    Timer {");

function tracker(entries = [], windows = []) {
    const context = vm.createContext({
        launchingApps: {},
        timeoutMs: 10000,
        now: 1000000,
        timeoutTimer: { restart() {}, stop() {} },
        Paths: { moddedAppId: id => id },
        CompositorService: { sortedToplevels: windows, getFocusedScreenName: () => "DP-1" },
        DesktopEntries: { heuristicLookup: id => entries.find(entry => entry.id === id || entry.startupClass === id) ?? null }
    });
    vm.runInContext("Date.now = () => now;" + code, context);
    return context;
}

const launching = context => Object.keys(context.launchingApps);

test("window app IDs resolve to the launched entry, an exact launch ID first", () => {
    const context = tracker([{ id: "foo", startupClass: "Bar" }, { id: "other", startupClass: "baz" }]);
    context.markLaunching({ id: "foo", startupClass: "Bar" });
    context.markLaunching({ id: "baz" });
    assert.equal(context.resolveLaunchId("Bar"), "foo");
    assert.equal(context.resolveLaunchId("baz"), "baz");
});

test("an app with an open window is not marked, a launch ends when its window opens", () => {
    const entry = { id: "foo", startupClass: "Bar" };
    const running = tracker([entry], [{ appId: "Bar" }]);
    running.markLaunching(entry);
    assert.deepEqual(launching(running), []);

    const context = tracker([entry], [{ appId: "other" }]);
    context.markLaunching(entry);
    assert.deepEqual(launching(context), ["foo"]);
    context.CompositorService.sortedToplevels.push({ appId: "Bar" });
    context.clearFinished();
    assert.deepEqual(launching(context), []);
});

test("a launch ends at the timeout or when the clock is set back", () => {
    for (const [step, expected] of [[9999, ["foo"]], [10000, []], [-3600000, []]]) {
        const context = tracker();
        context.markLaunching({ id: "foo" });
        context.now += step;
        context.clearFinished();
        assert.deepEqual(launching(context), expected);
    }
});

test("autostart entries run without being tracked as launches", () => {
    const tracked = [], spawned = [];
    const context = vm.createContext({
        root: { log: { debug() {}, warn() {} } },
        _autostartRunnerStarted: false,
        _autostartRunnerReady: true,
        nvidiaCommand: "",
        CompositorService: { closeOverviewOnWindowFocus() {} },
        LaunchTracker: { markLaunching: entry => tracked.push(entry.id) },
        Quickshell: { env: () => "" },
        SettingsData: {},
        restoreWrapperEnv: env => env,
        spawnApp: command => spawned.push(command[0]),
        Proc: { runCommand: (id, command, done) => done(JSON.stringify([{ id: "daemon", command: ["daemon"] }]), 0) }
    });
    context.SessionService = context;
    vm.runInContext(slice(read("SessionService"), "    function launchDesktopEntry(", "    function launchDesktopAction("), context);
    vm.runInContext(slice(read("DesktopService"), "    function runAutostartEntries(", "    function _validAutostartEntry("), context);
    context.root._validAutostartEntry = () => true;
    context.runAutostartEntries();
    assert.deepEqual(spawned, ["daemon"]);
    assert.deepEqual(tracked, []);
});
