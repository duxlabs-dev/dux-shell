import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const plain = value => JSON.parse(JSON.stringify(value));

function functionSource(name, indent = "    ") {
    const source = readFileSync(new URL("../Services/UmbrielService.qml", import.meta.url), "utf8");
    const found = source.match(new RegExp(`^${indent}function ${name}\\([^)]*\\)(?:: \\w+)? \\{\\n[\\s\\S]*?^${indent}\\}`, "m"));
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

test("a new choice discards the option check still in flight, so the row is not briefly locked", () => {
    const callbacks = [];
    const timer = () => ({ restart() {}, stop() {} });
    const context = vm.createContext({
        CompositorService: { isUmbriel: true },
        SettingsData: { umbrielOptions: { "appearance.tab_bar.style": "titles" } },
        UmbrielConfig: {
            OPTION_TABLES: [],
            parseActiveOptions: output => ({ style: output }),
            lockedOptions: (active, stored) => active.style === stored["appearance.tab_bar.style"] ? [] : ["appearance.tab_bar.style"]
        },
        Proc: { runCommand: (id, command, callback) => callbacks.push(callback) },
        log: { warn() {} },
        shadowRefreshTimer: timer(),
        shadowConfirmTimer: timer(),
        optionsConfirmTimer: timer(),
        writeFragmentScript: "",
        dmsDir: "",
        optionsWanted: true,
        optionSchema: {},
        layoutIncluded: true,
        activeOptions: {},
        lockedOptions: [],
        _shadowRevision: 0,
        _fragmentWriting: {},
        _fragmentPending: {},
        _fragmentLastContent: {}
    });
    for (const name of ["refreshActiveOptions", "writeFragment", "runFragmentWrite"])
        vm.runInContext(functionSource(name), context);

    context.refreshActiveOptions(true);
    context.SettingsData.umbrielOptions = { "appearance.tab_bar.style": "indicator" };
    context.writeFragment("layout", "layout.toml", "new");
    callbacks[0]("titles", 0);
    assert.deepEqual(plain(context.lockedOptions), []);

    context.refreshActiveOptions(true);
    callbacks.at(-1)("titles", 0);
    assert.deepEqual(plain(context.lockedOptions), ["appearance.tab_bar.style"], "a settled mismatch still locks");
});

test("resetting an option shows its default right away, but not over a value config.toml sets", () => {
    const toggle = "layout.dwindle.new_toward_cursor";
    const split = "layout.dwindle.preserve_split";
    const context = vm.createContext({
        SettingsData: {
            umbrielOptions: { [toggle]: true, [split]: false },
            set(key, value) {
                this[key] = value;
            }
        },
        optionSchema: { [toggle]: { def: false }, [split]: { def: false } },
        activeOptions: { [toggle]: true, [split]: true },
        lockedOptions: [split]
    });
    context.root = context;
    // Qt's JS engine lacks it
    vm.runInContext("delete Object.fromEntries", context);
    for (const name of ["defaultFor", "isLocked", "setting", "apply", "applyAll", "isDefault", "resetToDefault"])
        vm.runInContext(functionSource(name, "        "), context);
    context.resetToDefault([toggle, split]);
    assert.deepEqual(plain(context.SettingsData.umbrielOptions), {});
    assert.equal(context.setting(toggle), false);
    assert.equal(context.setting(split), true);

    context.apply(toggle, true);
    assert.equal(context.isDefault([toggle]), false);
    context.apply(toggle, false);
    assert.equal(context.isDefault([toggle]), true, "no reset button once the value is back at its default");
    assert.deepEqual(plain(context.SettingsData.umbrielOptions), {});
});

test("saved options wait for the schema, so the first write already has them", () => {
    const written = [];
    let reply;
    const context = vm.createContext({
        CompositorService: { isUmbriel: true },
        SettingsData: { _hasLoaded: true, umbrielOptions: { "layout.mode": "master" }, getPrimaryBarConfig: () => null },
        Theme: { windowRadius: 10 },
        UmbrielConfig: { parseOptionSchema: JSON.parse, layoutConfig: (settings, radius, spacing, schema) => ({ content: Object.keys(schema) }) },
        Proc: { runCommand: (id, command, callback) => (reply = callback) },
        log: { warn() {} },
        layoutPath: "",
        writeFragment: (kind, path, content) => written.push(content),
        optionSchema: null,
        _optionSchemaWaiters: []
    });
    for (const name of ["generateLayoutConfig", "_withOptionSchema"])
        vm.runInContext(functionSource(name), context);
    context.generateLayoutConfig();
    context.generateLayoutConfig();
    assert.deepEqual(written, []);
    reply('{"layout.mode":{}}', 0);
    assert.deepEqual(plain(written), [["layout.mode"]]);
});

test("picking a hot corner action saves it with the switch that enables it, in one write", () => {
    const enabled = "hot_corners.top_right.enabled";
    const action = "hot_corners.top_right.action";
    const writes = [];
    const context = vm.createContext({
        SettingsData: {
            umbrielOptions: {},
            set(key, value) {
                this[key] = value;
                writes.push(plain(value));
            }
        },
        optionSchema: { [enabled]: { def: false }, [action]: { def: null } },
        activeOptions: { [enabled]: false, [action]: null },
        lockedOptions: []
    });
    context.root = context;
    for (const name of ["defaultFor", "isLocked", "applyAll", "resetToDefault"])
        vm.runInContext(functionSource(name, "        "), context);
    context.applyAll({ [enabled]: true, [action]: "overview-open" });
    context.resetToDefault([enabled, action]);
    assert.deepEqual(writes, [{ [enabled]: true, [action]: "overview-open" }, {}]);
});

test("a failed schema read is retried and does not rewrite the layout without the saved options", () => {
    const replies = [["", 1], ["not json", 0], ["{}", 0]];
    let runs = 0;
    const context = vm.createContext({
        log: { warn() {} },
        optionSchema: null,
        _optionSchemaWaiters: [],
        UmbrielConfig: { parseOptionSchema: output => JSON.parse(output) },
        Proc: { runCommand: (_id, _command, callback) => callback(...replies[runs++]) }
    });
    vm.runInContext(functionSource("_withOptionSchema"), context);
    let written = 0;
    const write = () => written++;
    context._withOptionSchema(write);
    context._withOptionSchema(write);
    assert.deepEqual([written, context.optionSchema], [0, null]);
    context._withOptionSchema(write);
    assert.deepEqual([written, runs], [1, 3]);
});
