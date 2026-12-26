import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const plain = value => JSON.parse(JSON.stringify(value));

function functionSource(name) {
    const source = readFileSync(new URL("../Services/UmbrielService.qml", import.meta.url), "utf8");
    const found = source.match(new RegExp(`^    function ${name}\\([^)]*\\)(?:: \\w+)? \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in UmbrielService.qml`);
    return found[0];
}

test("the overview event tracks the mode and closes cleanly", () => {
    const context = vm.createContext({
        log: { warn() {}, debug() {} },
        workspaces: [],
        windows: [],
        outputs: [],
        overviewOpen: false,
        overviewSpread: false,
        _overviewClosing: false,
        _overviewStepId: 0,
        _overviewStepPending: false,
        _pendingOverviewDirection: ""
    });
    context.root = context;
    vm.runInContext(functionSource("_handleMessage"), context);
    context._handleMessage(JSON.stringify({ event: "overview", data: { open: true, mode: "spread" } }));
    assert.deepEqual([context.overviewOpen, context.overviewSpread], [true, true]);
    context._handleMessage(JSON.stringify({ event: "overview", data: { open: false, mode: "spread" } }));
    assert.deepEqual([context.overviewOpen, context.overviewSpread], [false, false]);
    context._handleMessage(JSON.stringify({ event: "overview", data: { open: true, mode: "spread" } }));
    context._handleMessage(JSON.stringify({ event: "overview", data: { open: true, mode: "workspaces" } }));
    assert.deepEqual([context.overviewOpen, context.overviewSpread], [true, false]);
    context._handleMessage(JSON.stringify({ event: "overview", data: { open: false, mode: "workspaces" } }));
    assert.deepEqual([context.overviewOpen, context.overviewSpread], [false, false]);
});

test("sendAction falls back to the CLI while the socket is down", () => {
    const sent = [];
    const actions = [];
    const context = vm.createContext({
        socket: {
            linkUp: false,
            send: data => sent.push(data)
        },
        action: name => actions.push(name)
    });
    context.root = context;
    vm.runInContext(functionSource("sendAction"), context);
    context.sendAction("overview-toggle");
    assert.deepEqual(plain(sent), []);
    assert.deepEqual(plain(actions), ["overview-toggle"]);

    context.socket.linkUp = true;
    context.sendAction("overview-close");
    assert.deepEqual(plain(sent), [{ cmd: "action", action: "overview-close" }]);
    assert.deepEqual(plain(actions), ["overview-toggle"]);
});

test("horizontal workspace arrows use vertical focus and fall back to non-wrapping workspace stepping", () => {
    const actions = [];
    const commands = [];
    const switches = [];
    const context = vm.createContext({
        focusedOutputHorizontal: true,
        _overviewAxisReady: true,
        _overviewStepPending: false,
        _overviewStepId: 0,
        overviewOpen: true,
        overviewSpread: false,
        focusedOutput: "DP-1",
        workspaces: [
            { output: "DP-1", focused: true, index: 2 },
            { output: "DP-1", index: 1 },
            { output: "DP-1", index: 3 }
        ],
        sendAction: name => actions.push(name),
        switchWorkspace: (index, output) => switches.push([index, output]),
        Proc: {
            runCommand: (_name, args, callback) => {
                commands.push(args);
                callback("", typeof context.nextExitCode === "number" ? context.nextExitCode : 0);
            }
        }
    });
    context.root = context;
    vm.runInContext(functionSource("focusOverviewDirection"), context);
    vm.runInContext(functionSource("_stepOverviewWorkspace"), context);

    context.focusOverviewDirection("up");
    context.focusOverviewDirection("down");
    assert.deepEqual(plain(actions), ["window-focus-up", "window-focus-down"]);

    context.nextExitCode = 0;
    context.focusOverviewDirection("left");
    assert.deepEqual(plain(commands), [["umbriel", "msg", "window-focus-left"]]);
    assert.deepEqual(plain(actions), ["window-focus-up", "window-focus-down"]);
    assert.deepEqual(plain(switches), []);

    context.nextExitCode = 1;
    context.focusOverviewDirection("left");
    context.focusOverviewDirection("right");
    assert.deepEqual(plain(switches), [[1, "DP-1"], [3, "DP-1"]]);

    context.workspaces = [{ output: "DP-1", focused: true, index: 1 }, { output: "DP-1", index: 2 }];
    context.focusOverviewDirection("left");
    assert.deepEqual(plain(switches), [[1, "DP-1"], [3, "DP-1"]]);
});

test("horizontal fallback ignores overlapping presses and stale callbacks after closing", () => {
    const switches = [];
    const commands = [];
    const callbacks = [];
    const context = vm.createContext({
        log: { warn() {}, debug() {} },
        focusedOutputHorizontal: true,
        _overviewAxisReady: true,
        _overviewStepPending: false,
        _overviewStepId: 0,
        overviewOpen: true,
        overviewSpread: false,
        _overviewClosing: false,
        _pendingOverviewDirection: "",
        focusedOutput: "DP-1",
        workspaces: [{ output: "DP-1", focused: true, index: 2 }, { output: "DP-1", index: 1 }, { output: "DP-1", index: 3 }],
        sendAction() {},
        switchWorkspace: (index, output) => switches.push([index, output]),
        Proc: {
            runCommand: (_name, args, callback) => {
                commands.push(args);
                callbacks.push(callback);
            }
        }
    });
    context.root = context;
    vm.runInContext(functionSource("focusOverviewDirection"), context);
    vm.runInContext(functionSource("_stepOverviewWorkspace"), context);
    vm.runInContext(functionSource("_handleMessage"), context);

    context.focusOverviewDirection("left");
    context.focusOverviewDirection("right");
    assert.equal(commands.length, 1);
    callbacks.shift()("", 1);
    assert.deepEqual(plain(switches), [[1, "DP-1"]]);

    context.focusOverviewDirection("right");
    context._handleMessage(JSON.stringify({ event: "overview", data: { open: false, mode: "workspaces" } }));
    callbacks.shift()("", 1);
    assert.deepEqual(plain(switches), [[1, "DP-1"]]);
});

test("overview axis lookup resets stale values and flushes a pending direction", () => {
    const actions = [];
    const commands = [];
    const callbacks = [];
    const context = vm.createContext({
        focusedOutput: "DP-2",
        outputs: [{ name: "DP-2", config_name: "" }],
        focusedOutputHorizontal: true,
        _axisRequestId: 0,
        _overviewAxisReady: false,
        _overviewAxisCache: {},
        _pendingOverviewDirection: "",
        overviewOpen: true,
        sendAction: name => actions.push(name),
        Proc: {
            runCommand: (_name, args, callback) => {
                commands.push(args);
                callbacks.push(callback);
            }
        }
    });
    context.root = context;
    vm.runInContext(functionSource("_tomlKey"), context);
    vm.runInContext(functionSource("_refreshOverviewAxis"), context);
    vm.runInContext(functionSource("_setOverviewAxis"), context);
    vm.runInContext(functionSource("_queryOverviewAxis"), context);
    vm.runInContext(functionSource("focusOverviewDirection"), context);

    context._refreshOverviewAxis();
    assert.equal(commands.length, 1);
    assert.equal(context.focusedOutputHorizontal, false);
    assert.equal(context._overviewAxisReady, false);

    context.focusOverviewDirection("up");
    assert.deepEqual(plain(actions), []);
    callbacks.shift()("horizontal\n", 0);
    assert.equal(context.focusedOutputHorizontal, true);
    assert.equal(context._overviewAxisReady, true);
    assert.deepEqual(plain(actions), ["window-focus-up"]);
});

test("overview close requests are sent once until the overview event clears", () => {
    const actions = [];
    const context = vm.createContext({
        log: { warn() {}, debug() {} },
        overviewOpen: true,
        overviewSpread: false,
        _overviewClosing: false,
        _overviewStepId: 0,
        _overviewStepPending: false,
        _pendingOverviewDirection: "",
        sendAction: name => actions.push(name)
    });
    context.root = context;
    vm.runInContext(functionSource("_handleMessage"), context);
    vm.runInContext(functionSource("closeOverview"), context);

    context.closeOverview();
    context.closeOverview();
    assert.deepEqual(plain(actions), ["overview-close"]);

    context._handleMessage(JSON.stringify({ event: "overview", data: { open: false, mode: "workspaces" } }));
    assert.equal(context._overviewClosing, false);
});

test("vertical workspace arrows keep directional focus and workspace fallback", () => {
    const actions = [];
    const context = vm.createContext({
        focusedOutputHorizontal: false,
        _overviewAxisReady: true,
        sendAction: name => actions.push(name),
        Proc: { runCommand() { throw new Error("no subprocess expected"); } }
    });
    context.root = context;
    vm.runInContext(functionSource("focusOverviewDirection"), context);
    for (const direction of ["left", "right", "up", "down"])
        context.focusOverviewDirection(direction);
    assert.deepEqual(plain(actions), ["window-focus-left", "window-focus-right", "window-focus-or-workspace-up", "window-focus-or-workspace-down"]);
});

test("focus-on-type config lookup suppresses duplicates and ignores stale or irrelevant callbacks", () => {
    const commands = [];
    const callbacks = [];
    const parsed = [];
    const context = vm.createContext({
        active: false,
        typeInOverviewSupported: true,
        SettingsData: { umbrielOverviewOverlayEnabled: true },
        DMSService: { capabilities: ["umbriel.type-in-overview"] },
        _focusOnTypeRuleRequestId: 0,
        _focusOnTypeRuleQueryPending: false,
        _focusOnTypeRuleActive: false,
        Proc: {
            runCommand: (_name, args, callback) => {
                commands.push(args);
                callbacks.push(callback);
            }
        },
        UmbrielLayerRules: {
            configEnablesFocusOnTypeInOverview: (text, exitCode, capabilities) => {
                parsed.push([text, exitCode, capabilities]);
                return text === "enabled" && exitCode === 0 && Array.isArray(capabilities) && capabilities.includes("umbriel.type-in-overview");
            }
        }
    });
    context.root = context;
    for (const name of ["_focusOnTypeRuleRelevant", "_cancelFocusOnTypeRuleQuery", "_refreshFocusOnTypeRule"])
        vm.runInContext(functionSource(name), context);

    context._refreshFocusOnTypeRule();
    assert.equal(commands.length, 0, "an irrelevant state spawns nothing");
    assert.equal(context._focusOnTypeRuleActive, false);

    context.active = true;
    context._refreshFocusOnTypeRule();
    context._refreshFocusOnTypeRule();
    assert.deepEqual(plain(commands), [["umbriel", "config", "get", "layer_rule", "--json"]], "an in-flight query suppresses duplicates");
    callbacks.shift()("enabled", 0);
    assert.equal(context._focusOnTypeRuleActive, true);
    assert.equal(context._focusOnTypeRuleQueryPending, false);
    assert.deepEqual(plain(parsed), [["enabled", 0, ["umbriel.type-in-overview"]]]);

    context._refreshFocusOnTypeRule();
    const stale = callbacks.shift();
    context._cancelFocusOnTypeRuleQuery();
    assert.equal(context._focusOnTypeRuleActive, false);
    stale("enabled", 0);
    assert.equal(context._focusOnTypeRuleActive, false, "a cancelled callback cannot re-enable the rule");

    context._refreshFocusOnTypeRule();
    const irrelevant = callbacks.shift();
    context.typeInOverviewSupported = false;
    irrelevant("enabled", 0);
    assert.equal(context._focusOnTypeRuleActive, false, "a callback that loses relevance leaves the rule off");
    assert.equal(parsed.length, 1, "an irrelevant callback does not parse");
});

test("focused output prefers the outputs event and falls back to workspaces", () => {
    const context = vm.createContext({});
    context.root = context;
    vm.runInContext(functionSource("_focusedOutputName"), context);
    assert.equal(context._focusedOutputName(
        [{ name: "DP-2", focused: true }, { name: "DP-1", focused: false }],
        [{ output: "DP-1", focused: true }]
    ), "DP-2");
    assert.equal(context._focusedOutputName(
        [{ name: "DP-1", focused: false }],
        [{ output: "DP-2", focused: true }]
    ), "DP-2");
    assert.equal(context._focusedOutputName([], []), "");
});
