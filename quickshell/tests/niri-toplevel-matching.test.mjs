import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../Services/NiriService.qml", import.meta.url), "utf8");

function service(windows) {
    const context = vm.createContext({
        CompositorService: { isNiri: true },
        allWorkspaces: [
            { id: 1, idx: 1, output: "A", is_active: true, active_window_id: 11 },
            { id: 2, idx: 1, output: "B", is_active: true, active_window_id: 20 }
        ],
        outputs: { A: { logical: { x: 0, y: 0 } }, B: { logical: { x: 100, y: 0 } } },
        windows
    });
    context.workspaces = Object.fromEntries(context.allWorkspaces.map(ws => [ws.id, ws]));
    for (const [, fn, name] of source.matchAll(/^    (function (\w+)\([^\n]*\) \{[\s\S]*?^    \})/gm)) {
        if (["sortWindowsByLayout", "sortToplevels", "_matchAndEnrichToplevels", "filterCurrentWorkspace"].includes(name))
            vm.runInContext(fn, context);
    }
    return context;
}

test("Niri indexes toplevels by app ID and preserves their title-based matching", () => {
    const state = service([
        { id: 20, workspace_id: 2, app_id: "notes", title: "draft" },
        { id: 11, workspace_id: 1, app_id: "editor", title: "draft" },
        { id: 12, workspace_id: 1, app_id: "editor", title: "release" }
    ]);
    let appIdReads = 0;
    const toplevel = (appId, title) => ({
        get appId() {
            appIdReads++;
            return appId;
        },
        title
    });
    const notes = toplevel("notes", "draft");
    const exact = toplevel("editor", "draft");
    const partial = toplevel("editor", "release draft");
    const unmatched = [toplevel("other"), toplevel("editor", "scratch")];
    const input = [notes, unmatched[0], partial, exact, unmatched[1]];

    const sorted = state.sortToplevels(input);
    assert.deepEqual(Array.from(sorted, t => t.sourceToplevel ?? t), [exact, partial, notes, ...unmatched]);
    assert.deepEqual(Array.from(sorted.slice(0, 3), t => [t.niriWindowId, t.activated]), [[11, true], [12, false], [20, true]]);

    const filtered = state.filterCurrentWorkspace(input, "A");
    assert.deepEqual(Array.from(filtered, t => t.sourceToplevel), [exact, partial]);

    const matchedCount = sorted.length - unmatched.length + filtered.length;
    const maxReads = 2 * input.length + matchedCount;
    assert.ok(appIdReads <= maxReads, `read app IDs ${appIdReads} times, expected at most ${maxReads}`);
});
