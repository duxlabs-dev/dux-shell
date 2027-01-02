import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const model = vm.createContext({});
vm.runInContext(readFileSync(new URL("../Common/WorkspaceModel.js", import.meta.url), "utf8").replace(/^\.pragma.*$/m, ""), model);
const fixture = name => JSON.parse(readFileSync(new URL(`fixtures/workspaces/${name}.json`, import.meta.url), "utf8"));
const plain = value => JSON.parse(JSON.stringify(value));
const pick = (records, key) => Array.from(records, record => record[key]);

function niri(scenario) {
    const s = fixture("niri")[scenario];
    const focused = s.allWorkspaces.findIndex(ws => ws.id === s.focusedWorkspaceId);
    return {
        allWorkspaces: s.allWorkspaces,
        currentOutputWorkspaces: s.currentOutput ? s.allWorkspaces.filter(ws => ws.output === s.currentOutput) : s.allWorkspaces,
        focusedIdx: focused >= 0 ? s.allWorkspaces[focused].idx : 1,
        windows: s.windows
    };
}

function hyprland(scenario) {
    const s = fixture("hyprland")[scenario];
    const monitors = s.monitors.map(monitor => ({ name: monitor.name, description: monitor.description ?? "" }));
    const monitor = name => monitors.find(m => m.name === name) ?? { name };
    const workspaces = s.workspaces.map(ws => ({ id: ws.id, name: ws.name, monitor: monitor(ws.monitor), lastIpcObject: { monitor: ws.ipcMonitor }, active: ws.active, urgent: ws.urgent }));
    const workspace = id => workspaces.find(ws => ws.id === id) ?? null;
    monitors.forEach((m, i) => m.activeWorkspace = workspace(s.monitors[i].activeWorkspaceId));
    const toplevels = s.toplevels.map(tl => ({ workspace: workspace(tl.workspace), wayland: tl.wayland ? { address: tl.address } : null }));
    return { workspaces, monitors, focusedWorkspace: workspace(s.focusedWorkspaceId), toplevels, windows: toplevels.filter(tl => tl.wayland).map(tl => tl.wayland), visibleSpecials: {} };
}

function i3(scenario) {
    const s = fixture("i3")[scenario];
    const monitors = {};
    return { workspaces: s.workspaces.map(ws => ({ ...ws, number: ws.num, monitor: monitors[ws.monitor] ??= { name: ws.monitor } })), windows: s.windows };
}

function mango(scenario, screenName) {
    const s = fixture("mango")[scenario];
    const output = s.outputs[screenName];
    return { available: s.available, tagCount: s.tagCount, output: output ? { tags: output.tags } : null, visibleTags: output?.visibleTags ?? [], activeTags: output?.activeTags ?? [], windows: s.windows };
}


test("neighbor stepping stops at the ends", () => {
    const list = ["a", "b", "c"];
    assert.equal(model.neighbor(list, 0, 1), "b");
    assert.equal(model.neighbor(list, 2, 1), null);
});

test("niri workspaces follow the bar screen, focus and occupied filter", () => {
    const raw = niri("twoScreens");
    const screen = model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, false, {});
    assert.deepEqual(pick(screen, "id"), [5, 6, 7]);
    assert.deepEqual(pick(screen, "idx"), [1, 2, 3]);
    assert.deepEqual(pick(screen, "active"), [true, false, false]);
    assert.deepEqual(pick(screen, "output"), ["HDMI-A-1", "HDMI-A-1", "HDMI-A-1"]);
    assert.deepEqual(pick(model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, true, {}), "id"), [5, 6]);
    const followed = model.niriWorkspacesForScreen(raw, "HDMI-A-1", true, false, {});
    assert.deepEqual(pick(followed, "id"), [1, 2]);
    assert.deepEqual(pick(followed, "name"), ["", "web"]);
    assert.deepEqual(pick(model.niriWorkspacesForScreen(raw, "", false, false, {}), "id"), [1, 2]);
    assert.deepEqual(pick(model.niriWorkspacesForScreen(raw, "DP-9", false, true, {}), "id"), [2]);
    assert.equal(model.niriCurrentIdx(raw, "HDMI-A-1", false), 1);
    assert.equal(model.niriCurrentIdx(raw, "HDMI-A-1", true), 2);
    assert.equal(model.niriCurrentIdx(raw, "", false), 2);
    assert.equal(model.niriCurrentIdx(raw, "DP-9", false), 1);
});

test("niri empty backend keeps both placeholder workspaces, unfiltered", () => {
    const raw = niri("empty");
    for (const occupiedOnly of [false, true]) {
        const list = model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, occupiedOnly, {});
        assert.deepEqual(plain(list), [
            { id: 1, idx: 0, name: "", output: "", active: false, placeholder: false },
            { id: 2, idx: 1, name: "", output: "", active: false, placeholder: false }
        ]);
    }
    assert.equal(model.niriCurrentIdx(raw, "HDMI-A-1", true), 1);
    assert.equal(model.niriActiveWorkspace(raw, "DP-1"), null);
});

test("niri records keep identity until a field changes and drop closed workspaces", () => {
    const raw = niri("twoScreens");
    const cache = {};
    const first = model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, false, cache);
    const second = model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, true, cache);
    assert.equal(second[0], first[0]);
    assert.equal(second[1], first[1]);
    raw.allWorkspaces = raw.allWorkspaces.map(ws => ({ ...ws }));
    assert.equal(model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, false, cache)[1], first[1]);
    raw.allWorkspaces = raw.allWorkspaces.map(ws => ws.id === 6 ? { ...ws, is_active: true } : ws);
    const changed = model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, false, cache);
    assert.equal(changed[0], first[0]);
    assert.notEqual(changed[1], first[1]);
    assert.equal(changed[1].active, true);
    raw.allWorkspaces = raw.allWorkspaces.filter(ws => ws.id !== 6);
    model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, false, cache);
    assert.deepEqual(Object.keys(cache).includes("6"), false);
});

test("niri active workspace, windows, occupancy and urgency", () => {
    const raw = niri("twoScreens");
    assert.deepEqual(plain(model.niriActiveWorkspace(raw, "HDMI-A-1")), { id: 5, idx: 1, name: "", output: "HDMI-A-1", active: true, placeholder: false });
    assert.equal(model.niriActiveWorkspace(raw, "DP-1").name, "web");
    assert.equal(model.niriActiveWorkspace(raw, "").id, 5);
    assert.deepEqual(pick(model.niriWindowsOnWorkspace(raw.windows, { id: 6 }), "id"), [11, 12]);
    assert.deepEqual(plain(model.niriWindowsOnWorkspace(raw.windows, { id: 7 })), []);
    assert.equal(model.niriWorkspaceOccupied(raw.windows, { id: 6 }), true);
    assert.equal(model.niriWorkspaceOccupied(raw.windows, { id: 7 }), false);
    assert.equal(model.niriWorkspaceUrgent(raw.windows, { id: 6 }), true);
    assert.equal(model.niriWorkspaceUrgent(raw.windows, { id: 2 }), false);
    assert.equal(model.niriWorkspaceActive(raw.allWorkspaces, { id: 5 }), true);
    assert.equal(model.niriWorkspaceActive(raw.allWorkspaces, { id: 6 }), false);
});

test("niri hides scratchpad workspaces from lists and the active workspace", () => {
    const raw = niri("scratchpad");
    assert.deepEqual(pick(model.niriWorkspacesForScreen(raw, "DP-1", false, false, {}), "id"), [1, 4]);
    assert.deepEqual(pick(model.niriWorkspacesForScreen(raw, "HDMI-A-1", true, false, {}), "id"), [1, 4]);
    assert.deepEqual(pick(model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, false, {}), "id"), [5, 7]);
    assert.deepEqual(pick(model.niriWorkspacesForScreen(raw, "HDMI-A-1", false, true, {}), "id"), []);
    assert.equal(model.niriActiveWorkspace(raw, "HDMI-A-1"), null);
});

test("niri scratchpad pills list each pad once, active while shown", () => {
    const raw = { ...niri("scratchpad"), shownScratchpads: { 20: "scratchpad:MUSIC", 99: "Scratchpad" } };
    const pads = model.niriWorkspacesForScreen(raw, "DP-1", false, false, {}, true).filter(ws => ws.special);
    assert.deepEqual(pads.map(ws => [ws.name, ws.active]), [["music", true], ["notes", false], ["special", false]]);
});

test("niri scratchpad names map IPC names to workspaces and back", () => {
    for (const [ipc, ws] of [["", "scratchpad"], ["special", "scratchpad"], ["Scratchpad", "scratchpad"], ["special:Foo", "scratchpad:Foo"], ["Foo", "scratchpad:Foo"]])
        assert.equal(model.niriScratchpadWorkspaceName(ipc), ws, ipc);
    for (const [ws, name] of [["SCRATCHPAD", "special"], ["Scratchpad:Foo", "Foo"], ["scratchpads", ""], ["web", ""], [null, ""]])
        assert.equal(model.niriScratchpadName(ws), name, String(ws));
});

test("niri scratchpad toggle leaves the pad, hides shown windows on the focused workspace, else shows the pad", () => {
    const raw = niri("scratchpad");
    const plan = (windows, shown, pad, focused = 1) => plain(model.niriScratchpadToggle(windows, raw.allWorkspaces, shown, pad, focused));
    const at = (id, workspace) => raw.windows.map(win => win.id === id ? { ...win, workspace_id: workspace } : win);
    assert.deepEqual(plan(raw.windows, {}, "scratchpad"), { action: "show", ids: [21] });
    assert.deepEqual(plan(at(21, 1), { 21: "scratchpad" }, "scratchpad"), { action: "hide", ids: [21] });
    assert.deepEqual(plan(at(21, 5), { 21: "scratchpad" }, "scratchpad"), { action: "show", ids: [21] });
    assert.deepEqual(plan(at(22, 1), { 22: "scratchpad:notes" }, "scratchpad"), { action: "show", ids: [21] });
    assert.deepEqual(plan(raw.windows, {}, "scratchpad:none"), { action: "empty", ids: [] });
    assert.deepEqual(plan(raw.windows, {}, "SCRATCHPAD", 2), { action: "leave", ids: [] });
    assert.equal(model.niriScratchpadExit(raw.allWorkspaces, raw.allWorkspaces[2]).id, 4);
});

test("hyprland lists skip special workspaces and fall back per monitor", () => {
    const raw = hyprland("twoScreens");
    const screen = model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, false);
    assert.deepEqual(pick(screen, "id"), [2, 4, -1337]);
    assert.deepEqual(pick(screen, "idx"), [2, 4, null]);
    assert.deepEqual(pick(screen, "name"), ["2", "4", "chat"]);
    assert.deepEqual(pick(screen, "urgent"), [true, false, false]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, true), "id"), [2, 4]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", true, false), "id"), [1, 2, 3, 4, -1337]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(hyprland("staleMonitor"), "DP-2", false, false), "id"), [5]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(hyprland("staleMonitor"), "DP-2", false, false, 0, false, true), "id"), [2, 3, 4, 5]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(hyprland("onlySpecial"), "DP-1", false, false), "name"), ["1"]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(hyprland("empty"), "DP-1", false, true), "id"), [1]);
    assert.equal(model.hyprlandCurrentId(raw, "HDMI-A-1", false), 2);
    assert.equal(model.hyprlandCurrentId(raw, "HDMI-A-1", true), 3);
    assert.equal(model.hyprlandCurrentId(hyprland("empty"), "DP-1", false), 1);
});

test("hyprland padding fills numbered ids up to the minimum, skipping ids owned by other monitors", () => {
    const raw = hyprland("twoScreens");
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, false, 5), "id"), [2, 4, 5, -1337]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", true, false, 6), "id"), [1, 2, 3, 4, 5, 6, -1337]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, true, 4), "id"), [2, 4]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(hyprland("empty"), "DP-1", false, false, 3), "id"), [1, 2, 3]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, false, 0), "id"), [2, 4, -1337]);
    const filled = model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, false, 5).find(ws => ws.id === 5);
    assert.deepEqual(plain(filled), { id: 5, idx: 5, address: "", name: "5", output: "HDMI-A-1", active: false, placeholder: false, urgent: false });
    raw.workspaces.push({ id: 5, name: "5", monitor: null, lastIpcObject: {} });
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, false, 5), "id"), [2, 4, 5, -1337]);
});

test("hyprland padding honours workspace rules that bind ids to a monitor", () => {
    const raw = hyprland("twoScreens");
    raw.monitors.find(m => m.name === "HDMI-A-1").description = "Acme Ultra 27 0x1234";
    raw.workspaceRules = [
        { workspaceString: "r[1-5]", monitor: "DP-1" },
        { workspaceString: "6", monitor: "desc:Acme Ultra" },
        { workspaceString: "7 s[true]", monitor: "DP-1" },
        { workspaceString: "8", monitor: "DP-3" }
    ];
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, false, 8), "id"), [2, 4, 6, 7, 8, -1337]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "DP-1", false, false, 8), "id"), [1, 3, 5, 7, 8]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "DP-1", true, false, 8), "id"), [1, 2, 3, 4, 5, 6, 7, 8, -1337]);
});

test("i3 padding fills numbers up to the minimum and keeps named workspaces last", () => {
    const raw = i3("twoScreens");
    assert.deepEqual(pick(model.i3WorkspacesForScreen(raw, "HDMI-A-1", false, 4), "id"), [2, 4, "chat", "notes"]);
    assert.deepEqual(pick(model.i3WorkspacesForScreen(raw, "DP-1", false, 4), "id"), [1, 3, 4]);
    assert.deepEqual(pick(model.i3WorkspacesForScreen(raw, "HDMI-A-1", true, 4), "id"), [1, 2, 3, 4, "chat", "notes"]);
    assert.deepEqual(pick(model.i3WorkspacesForScreen(i3("empty"), "DP-1", false, 3), "id"), [1, 2, 3]);
    assert.deepEqual(plain(model.i3WorkspacesForScreen(i3("empty"), "DP-1", false, 3)[1]), { id: 2, idx: 2, name: "2", output: "DP-1", active: false, placeholder: false, urgent: false, focused: false });
    assert.deepEqual(plain(model.i3WorkspacesForScreen(raw, "HDMI-A-1", false, 0)), plain(model.i3WorkspacesForScreen(raw, "HDMI-A-1", false)));
});

test("mango padding shows the first tags as real targets and caps at the tag count", () => {
    const dp1 = mango("available", "DP-1");
    assert.deepEqual(pick(model.mangoWorkspacesForScreen(dp1, "DP-1", false, 2), "id"), [0, 1, 2, 3]);
    assert.deepEqual(pick(model.mangoWorkspacesForScreen(dp1, "DP-1", false, 9), "id"), [0, 1, 2, 3, 4]);
    assert.deepEqual(plain(model.mangoWorkspacesForScreen(dp1, "DP-1", false, 0)), plain(model.mangoWorkspacesForScreen(dp1, "DP-1", false)));
    assert.deepEqual(pick(model.mangoWorkspacesForScreen(dp1, "DP-1", true, 2), "id"), [0, 1, 2, 3, 4]);
});

test("hyprland special workspaces are opt-in, listed last on their monitor and active while overlaid", () => {
    const raw = hyprland("twoScreens");
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "DP-1", false, false, 0, false), "id"), [1, 3]);
    const shown = model.hyprlandWorkspacesForScreen(raw, "DP-1", false, false, 0, true);
    assert.deepEqual(pick(shown, "name"), ["1", "3", "scratch", "special"]);
    assert.deepEqual(plain(shown[2]), { id: -98, idx: null, name: "scratch", output: "DP-1", active: false, placeholder: false, urgent: false, special: true });
    assert.deepEqual(plain(shown[3]), { id: null, idx: null, name: "special", output: "DP-1", active: false, placeholder: false, urgent: false, special: true });
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, false, 0, true), "name"), ["2", "4", "chat", "special"]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", true, false, 0, true), "name"), ["1", "2", "3", "4", "chat", "scratch", "special"]);
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "DP-1", false, true, 0, true), "name"), ["1", "3", "special"]);
    raw.visibleSpecials = { "DP-1": "special:scratch" };
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "DP-1", false, true, 0, true), "active"), [false, true, true, false]);
    raw.visibleSpecials = { "HDMI-A-1": "special:special" };
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "HDMI-A-1", false, false, 0, true), "active"), [true, false, false, true]);
    assert.equal(model.hyprlandWorkspacesForScreen(raw, "DP-1", true, false, 0, true).at(-1).active, true);
    assert.deepEqual(plain(model.hyprlandActiveWorkspace(raw, "HDMI-A-1")), { id: "special:special", idx: null, name: "special", output: "HDMI-A-1", active: true, placeholder: false, special: true });
    assert.deepEqual(pick([model.hyprlandActiveWorkspace(raw, "DP-1")], "id"), [3]);
    raw.visibleSpecials = { "DP-1": "special:scratch" };
    assert.deepEqual(plain(model.hyprlandActiveWorkspace(raw, "DP-1")), { id: -98, idx: null, name: "scratch", output: "DP-1", active: true, placeholder: false, special: true });
});

test("hyprland visible specials come from the native monitor property, not the stale query", () => {
    const closed = { specialWorkspace: { address: "", type: "", name: "" } };
    const open = { specialWorkspace: { name: "special:foo" } };
    assert.deepEqual(plain(model.hyprlandVisibleSpecials([
        { name: "DP-1", specialWorkspace: null, lastIpcObject: open },
        { name: "DP-2", specialWorkspace: { name: "special:foo" }, lastIpcObject: closed },
        { name: "DP-3", specialWorkspace: { name: "special" }, lastIpcObject: closed }
    ])), { "DP-2": "special:foo", "DP-3": "special:special" });
});

test("hyprland specials without ids match windows by name", () => {
    const raw = hyprland("twoScreens");
    const scratch = raw.workspaces.find(ws => ws.name === "special:scratch");
    scratch.id = 0;
    raw.workspaces.push({ id: 0, name: "special:special", monitor: raw.monitors[0], lastIpcObject: { monitor: "DP-1" }, active: false, urgent: false });
    const win = { address: "0xd" };
    raw.toplevels.push({ workspace: scratch, wayland: win });
    raw.windows.push(win);
    const shown = model.hyprlandWorkspacesForScreen(raw, "DP-1", false, true, 0, true);
    assert.deepEqual(pick(shown, "name"), ["1", "3", "scratch", "special"]);
    assert.equal(model.hyprlandWorkspaceOccupied(raw.toplevels, shown[2]), true);
    assert.equal(model.hyprlandWorkspaceOccupied(raw.toplevels, shown[3]), false);
    assert.deepEqual(pick(model.hyprlandWindowsOnWorkspace(raw.windows, shown[2], raw.toplevels), "address"), ["0xd"]);
    assert.deepEqual(model.hyprlandWindowsOnWorkspace(raw.windows, shown[3], raw.toplevels), []);
    raw.visibleSpecials = { "DP-1": "special:scratch" };
    assert.equal(model.hyprlandActiveWorkspace(raw, "DP-1").id, "special:scratch");
});

test("hyprland scroll targets use ipc monitors, numbered ids and ignore follow focus for current", () => {
    const raw = hyprland("twoScreens");
    assert.deepEqual(pick(model.hyprlandScrollWorkspaces(raw, "HDMI-A-1", false), "id"), [2, 4]);
    assert.deepEqual(pick(model.hyprlandScrollWorkspaces(raw, "HDMI-A-1", true), "id"), [1, 2, 3, 4]);
    assert.deepEqual(pick(model.hyprlandScrollWorkspaces(hyprland("staleMonitor"), "DP-2", false), "id"), [5]);
    assert.deepEqual(pick(model.hyprlandScrollWorkspaces(hyprland("empty"), "DP-1", false), "id"), [1]);
    assert.equal(model.hyprlandScrollCurrentId(raw, "HDMI-A-1"), 2);
    assert.equal(model.hyprlandScrollCurrentId(raw, ""), 1);
});

test("hyprland active workspace, windows and occupancy", () => {
    const raw = hyprland("twoScreens");
    assert.deepEqual(plain(model.hyprlandActiveWorkspace(raw, "HDMI-A-1")), { id: 2, idx: 2, name: "", output: "HDMI-A-1", active: true, placeholder: false });
    assert.equal(model.hyprlandActiveWorkspace(raw, "").id, 3);
    assert.equal(model.hyprlandActiveWorkspace(hyprland("specialActive"), "DP-1"), null);
    assert.deepEqual(plain(model.hyprlandActiveWorkspace(hyprland("namedActive"), "HDMI-A-1")), { id: -1337, idx: null, name: "chat", output: "HDMI-A-1", active: true, placeholder: false });
    assert.equal(model.hyprlandActiveWorkspace(hyprland("empty"), "DP-1"), null);
    assert.deepEqual(pick(model.hyprlandWindowsOnWorkspace(raw.windows, { id: 3 }, raw.toplevels), "address"), ["0xa"]);
    assert.deepEqual(plain(model.hyprlandWindowsOnWorkspace(raw.windows, { id: 1 }, raw.toplevels)), []);
    assert.equal(model.hyprlandWorkspaceOccupied(raw.toplevels, { id: 1 }), true);
    assert.equal(model.hyprlandWorkspaceOccupied(raw.toplevels, { id: 2 }), false);
});

test("hyprland main: named workspaces all report id -1, so identity and targets come from the address", () => {
    const monitor = { name: "DP-1" };
    const ws = (id, address, name) => ({ id, address, name, monitor, lastIpcObject: {} });
    const workspaces = [ws(1, "1", "1"), ws(-1, "music", "Tunes"), ws(-1, "chat", "chat"), ws(-1, "notes", "notes")];
    const [one, music, chat] = workspaces;
    monitor.activeWorkspace = chat;
    const win = { address: "0xa" };
    const toplevels = [{ workspace: one, wayland: null }, { workspace: music, wayland: win }];
    const raw = { workspaces, monitors: [monitor], focusedWorkspace: chat, toplevels, visibleSpecials: {} };
    assert.equal(model.hyprlandCurrentId(raw, "DP-1", false), "chat");
    assert.deepEqual(pick(model.hyprlandWorkspacesForScreen(raw, "DP-1", false, true), "name"), ["1", "chat", "Tunes"]);
    assert.deepEqual(Array.from(model.hyprlandWorkspacesForScreen(raw, "DP-1", false, false), model.slotKey), [1, "name:chat", "name:notes", "name:music"]);
    const chatRecord = model.hyprlandWorkspacesForScreen(raw, "DP-1", false, false).find(record => record.name === "chat");
    assert.equal(model.hyprlandWorkspaceOccupied(toplevels, chatRecord), false);
    assert.deepEqual(model.hyprlandWindowsOnWorkspace([win], chatRecord, toplevels), []);
    assert.deepEqual([one, music, { id: -1337, address: "-1337", name: "chat" }, { id: -1, address: "special:scratch", name: "special:scratch" }].map(model.hyprlandSelector), [1, "name:music", "name:chat", "special:scratch"]);
});

test("mango tags come from the output state, visible or all", () => {
    const dp1 = mango("available", "DP-1");
    const visible = model.mangoWorkspacesForScreen(dp1, "DP-1", false);
    assert.deepEqual(pick(visible, "id"), [1, 2, 3]);
    assert.deepEqual(pick(visible, "idx"), [2, 3, 4]);
    assert.deepEqual(pick(visible, "active"), [false, true, false]);
    assert.deepEqual(pick(visible, "urgent"), [false, false, true]);
    assert.deepEqual(pick(visible, "occupied"), [true, true, true]);
    assert.deepEqual(pick(model.mangoWorkspacesForScreen(dp1, "DP-1", true), "id"), [0, 1, 2, 3, 4]);
    assert.deepEqual(pick(model.mangoWorkspacesForScreen(mango("available", "HDMI-A-1"), "HDMI-A-1", false), "active"), [true, true, false]);
    assert.deepEqual(pick(model.mangoWorkspacesForScreen(mango("available", "HDMI-A-1"), "HDMI-A-1", false), "urgent"), [false, true, false]);
    assert.deepEqual(plain(model.mangoWorkspacesForScreen(mango("available", "DP-2"), "DP-2", false)), []);
    assert.deepEqual(plain(model.mangoWorkspacesForScreen(mango("unavailable", "DP-1"), "DP-1", true)), []);
    assert.equal(model.mangoCurrentTag(dp1), 2);
    assert.equal(model.mangoCurrentTag(mango("available", "DP-2")), -1);
    assert.equal(model.mangoCurrentTag(mango("unavailable", "DP-1")), -1);
});

test("mango scroll targets, active tag and windows", () => {
    const dp1 = mango("available", "DP-1");
    assert.deepEqual(pick(model.mangoScrollWorkspaces(dp1, "DP-1", false), "id"), [1, 2, 3]);
    assert.deepEqual(pick(model.mangoScrollWorkspaces(dp1, "DP-1", true), "id"), [0, 1, 2, 3, 4]);
    assert.deepEqual(pick(model.mangoScrollWorkspaces(dp1, "DP-1", false), "active"), [false, true, false]);
    assert.deepEqual(plain(model.mangoScrollWorkspaces(mango("unavailable", "DP-1"), "DP-1", true)), [{ id: 0, idx: 1, name: "", output: "DP-1", active: true, placeholder: false }]);
    assert.equal(model.mangoScrollCurrentTag(mango("available", "DP-2")), 0);
    assert.equal(model.mangoScrollCurrentTag(mango("available", "DP-9")), 0);
    assert.deepEqual(plain(model.mangoActiveWorkspace(dp1, "DP-1")), { id: 2, idx: 3, name: "", output: "DP-1", active: true, placeholder: false });
    assert.equal(model.mangoActiveWorkspace(mango("available", "HDMI-A-1"), "HDMI-A-1").id, 0);
    assert.equal(model.mangoActiveWorkspace(mango("available", "DP-2"), "DP-2"), null);
    assert.deepEqual(pick(model.mangoWindowsOnWorkspace(dp1.windows, { id: 2, output: "DP-1" }), "appId"), ["alacritty", "firefox"]);
    assert.deepEqual(pick(model.mangoWindowsOnWorkspace(dp1.windows, { id: 1, output: "DP-1" }), "appId"), ["firefox"]);
});

test("mango workspace apps follow their output when windows share a tag", () => {
    const windows = [
        { appId: "app1", mangoMonitor: "DP-1", mangoTags: [1] },
        { appId: "app2", mangoMonitor: "HDMI-A-1", mangoTags: [1] }
    ];
    const dp1 = model.mangoRecord(0, {}, "DP-1");
    const hdmi = model.mangoRecord(0, {}, "HDMI-A-1");
    assert.deepEqual(pick(model.mangoWindowsOnWorkspace(windows, dp1), "appId"), ["app1"]);
    assert.deepEqual(pick(model.mangoWindowsOnWorkspace(windows, hdmi), "appId"), ["app2"]);

    windows[0].mangoMonitor = "HDMI-A-1";
    assert.deepEqual(pick(model.mangoWindowsOnWorkspace(windows, dp1), "appId"), []);
    assert.deepEqual(pick(model.mangoWindowsOnWorkspace(windows, hdmi), "appId"), ["app1", "app2"]);
});

test("i3 lists order numbered before named and strip the number prefix", () => {
    const raw = i3("twoScreens");
    const screen = model.i3WorkspacesForScreen(raw, "HDMI-A-1", false);
    assert.deepEqual(pick(screen, "id"), [2, "chat", "notes"]);
    assert.deepEqual(pick(screen, "idx"), [2, null, null]);
    assert.deepEqual(pick(screen, "urgent"), [true, false, false]);
    const followed = model.i3WorkspacesForScreen(raw, "HDMI-A-1", true);
    assert.deepEqual(pick(followed, "id"), [1, 2, 3, "chat", "notes"]);
    assert.deepEqual(pick(followed, "name"), ["1", "2", "code", "chat", "notes"]);
    assert.deepEqual(plain(model.i3WorkspacesForScreen(i3("empty"), "DP-1", false)), [{ id: 1, idx: 1, name: "", output: "", active: false, placeholder: false, urgent: false, focused: false }]);
    assert.deepEqual(pick(model.i3WorkspacesForScreen(raw, "DP-9", false), "id"), [1]);
    assert.equal(model.i3CurrentKey(raw, "HDMI-A-1", false), 1);
    assert.equal(model.i3CurrentKey(raw, "HDMI-A-1", true), 3);
    assert.equal(model.i3CurrentKey(raw, "DP-1", false), 3);
    assert.equal(model.i3StripNumber(3, "3:code"), "code");
    assert.equal(model.i3StripNumber(-1, "3:code"), "3:code");
    assert.equal(model.i3StripNumber(-1, undefined), "");
});

test("i3 scroll order, active workspace, focus and windows", () => {
    const raw = i3("twoScreens");
    assert.deepEqual(pick(model.i3ScrollWorkspaces(raw, "HDMI-A-1", false), "id"), ["notes", "chat", 2]);
    assert.deepEqual(pick(model.i3ScrollWorkspaces(raw, "HDMI-A-1", true), "id"), ["notes", "chat", 1, 2, 3]);
    assert.deepEqual(pick(model.i3ScrollWorkspaces(i3("empty"), "DP-1", false), "id"), [1]);
    assert.deepEqual(plain(model.i3ActiveWorkspace(raw, "HDMI-A-1")), { id: 2, idx: 2, name: "2", output: "HDMI-A-1", active: true, placeholder: false });
    assert.deepEqual(plain(model.i3ActiveWorkspace(raw, "DP-1")), { id: 3, idx: 3, name: "code", output: "DP-1", active: true, placeholder: false });
    assert.equal(model.i3ActiveWorkspace(raw, "").id, 3);
    assert.deepEqual(plain(model.i3ActiveWorkspace(i3("namedActive"), "HDMI-A-1")), { id: "notes", idx: null, name: "notes", output: "HDMI-A-1", active: true, placeholder: false });
    assert.equal(model.i3ActiveWorkspace(i3("empty"), "DP-1"), null);
    assert.equal(model.i3WorkspaceFocused(raw, { id: 3 }), true);
    assert.equal(model.i3WorkspaceFocused(raw, { id: 2 }), false);
    assert.deepEqual(pick(model.i3WindowsOnWorkspace(raw.windows, { id: 2 }), "appId"), ["mpv"]);
    assert.deepEqual(pick(model.i3WindowsOnWorkspace(raw.windows, { id: "chat" }), "appId"), ["zathura"]);
    assert.deepEqual(plain(model.i3WindowsOnWorkspace(raw.windows, { id: 1 })), []);
});

test("umbriel reorder moves the active workspace one slot per action without switching", () => {
    const workspaces = [
        { id: "a", index: 1, output: "DP-1", focused: true, named: false, occupied: true },
        { id: "b", index: 2, output: "DP-1", focused: false, named: false, occupied: true },
        { id: "c", index: 3, output: "DP-1", focused: false, named: false, occupied: false }
    ];
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "a" }, { idx: 2 }).actions), [{ action: "workspace-move-down" }]);
    const up = workspaces.map(ws => ({ ...ws, focused: ws.id === "b" }));
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(up, { id: "b" }, { idx: 1 }).actions), [{ action: "workspace-move-up" }]);
    // The trailing empty dynamic slot is a sentinel: the drag clamps before it instead of failing.
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "a" }, { idx: 3 }).actions), [{ action: "workspace-move-down" }]);
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "a" }, { idx: 1 }).actions), []);
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "gone" }, { idx: 2 }).actions), []);
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "a" }, {}).actions), []);
});

test("umbriel reorder switches to an inactive workspace and back to the adjusted active index", () => {
    const workspaces = [
        { id: "chats", index: 1, output: "DP-2", focused: true, named: true, occupied: true },
        { id: "music", index: 2, output: "DP-2", focused: false, named: true, occupied: true },
        { id: "three", index: 3, output: "DP-2", focused: false, named: false, occupied: false }
    ];
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "music" }, { idx: 1 }).actions), [
        { action: "workspace-switch", workspace: 2, output: "DP-2" },
        { action: "workspace-move-up" },
        { action: "workspace-switch", workspace: 2, output: "DP-2" }
    ]);
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "chats" }, { idx: 2 }).actions), [{ action: "workspace-move-down" }]);
    // Two steps up cross the active workspace, which shifts down by one.
    const four = [
        { id: "chats", index: 1, output: "DP-2", focused: true, named: true, occupied: true },
        { id: "mid", index: 2, output: "DP-2", focused: false, named: true, occupied: true },
        { id: "music", index: 3, output: "DP-2", focused: false, named: true, occupied: true }
    ];
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(four, { id: "music" }, { idx: 1 }).actions), [
        { action: "workspace-switch", workspace: 3, output: "DP-2" },
        { action: "workspace-move-up" },
        { action: "workspace-move-up" },
        { action: "workspace-switch", workspace: 2, output: "DP-2" }
    ]);
});

test("umbriel reorder keeps the focused workspace index when the drag happens on another output", () => {
    const workspaces = [
        { id: "one", index: 1, output: "DP-1", focused: false, named: false, occupied: true },
        { id: "two", index: 2, output: "DP-1", focused: false, named: false, occupied: true },
        { id: "chat", index: 1, output: "DP-2", focused: true, named: true, occupied: true }
    ];
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "one" }, { idx: 2 }).actions), [
        { action: "workspace-switch", workspace: 1, output: "DP-1" },
        { action: "workspace-move-down" },
        { action: "workspace-switch", workspace: 1, output: "DP-2" }
    ]);
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "two" }, { idx: 1 }).actions), [
        { action: "workspace-switch", workspace: 2, output: "DP-1" },
        { action: "workspace-move-up" },
        { action: "workspace-switch", workspace: 1, output: "DP-2" }
    ]);
});

test("umbriel reorder clamps or skips when the trailing dynamic slot blocks the drop", () => {
    const workspaces = [
        { id: "one", index: 1, output: "DP-1", focused: true, named: false, occupied: true },
        { id: "two", index: 2, output: "DP-1", focused: false, named: false, occupied: false }
    ];
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "one" }, { idx: 2 }).actions), []);
    assert.deepEqual(plain(model.umbrielWorkspaceReorder(workspaces, { id: "two" }, { idx: 1 }).actions), [
        { action: "workspace-switch", workspace: 2, output: "DP-1" },
        { action: "workspace-move-up" },
        { action: "workspace-switch", workspace: 2, output: "DP-1" }
    ]);
});

test("umbriel reorder destination reports the clamped 1-based workspace index", () => {
    const workspaces = [
        { id: "a", index: 1, output: "DP-1", focused: true, named: false, occupied: true },
        { id: "b", index: 2, output: "DP-1", focused: false, named: false, occupied: true },
        { id: "c", index: 3, output: "DP-1", focused: false, named: false, occupied: false }
    ];
    const destination = (source, idx) => model.umbrielWorkspaceReorder(workspaces, source, { idx }).destination;
    assert.equal(destination({ id: "a" }, 2), 2);
    assert.equal(destination({ id: "a" }, 3), 2);
    assert.equal(destination({ id: "b" }, 1), 1);
    assert.equal(destination({ id: "a" }, 1), -1);
});
