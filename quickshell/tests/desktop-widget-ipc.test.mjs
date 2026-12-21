import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../DMSShellIPC.qml", import.meta.url), "utf8");
const widgetBlock = source.slice(source.indexOf("    function applyDesktopWidgetOverlay("), source.indexOf('        target: "desktopWidget"'));
const functions = [...widgetBlock.matchAll(/^( {4}| {8})function (\w+)\(([^)]*)\)(?:: \w+)? \{\n[\s\S]*?^\1\}$/gm)];
const untyped = functions.map(match => match[0].replace(/\((.*?)\)(?:: \w+)? \{/, (_, params) => "(" + params.replace(/: \w+/g, "") + ") {"));

const registrySource = readFileSync(new URL("../Services/DesktopWidgetRegistry.qml", import.meta.url), "utf8");
const layerOfMatch = registrySource.match(/^ {4}function layerOf\([^)]*\) \{\n[\s\S]*?^ {4}\}$/m);
assert.ok(layerOfMatch, "DesktopWidgetRegistry.layerOf must exist");

function createIpcContext(initialInstances = []) {
    const instances = JSON.parse(JSON.stringify(initialInstances));
    const configUpdates = [];
    const instanceUpdates = [];

    const SettingsData = {
        desktopWidgetInstances: instances,
        getDesktopWidgetInstance(id) {
            return instances.find(inst => inst.id === id) ?? null;
        },
        updateDesktopWidgetInstanceConfig(id, patch) {
            configUpdates.push([id, patch]);
            const inst = instances.find(i => i.id === id);
            if (inst) {
                inst.config = Object.assign({}, inst.config || {}, patch);
            }
        },
        updateDesktopWidgetInstance(id, patch) {
            instanceUpdates.push([id, patch]);
            const inst = instances.find(i => i.id === id);
            if (inst) {
                Object.assign(inst, patch);
            }
        }
    };

    const DesktopWidgetRegistry = { editing: false };
    vm.runInNewContext(layerOfMatch[0].replace(/^ {4}/gm, ""), DesktopWidgetRegistry);
    const context = vm.createContext({ SettingsData, DesktopWidgetRegistry });
    context.root = context;

    for (const body of untyped) {
        vm.runInContext(body.replace(/^ {4}/gm, ""), context);
    }

    return { context, DesktopWidgetRegistry, instances, configUpdates, instanceUpdates };
}

test("DesktopWidgetRegistry.layerOf resolves layers and legacy showOnOverlay", () => {
    const { DesktopWidgetRegistry } = createIpcContext();

    assert.equal(DesktopWidgetRegistry.layerOf(undefined), "bottom");
    assert.equal(DesktopWidgetRegistry.layerOf({}), "bottom");
    assert.equal(DesktopWidgetRegistry.layerOf({ showOnOverlay: true }), "overlay");
    assert.equal(DesktopWidgetRegistry.layerOf({ layer: "background" }), "background");
    assert.equal(DesktopWidgetRegistry.layerOf({ layer: "background", showOnOverlay: true }), "background");
    assert.equal(DesktopWidgetRegistry.layerOf({ layer: "bottom" }), "bottom");
    assert.equal(DesktopWidgetRegistry.layerOf({ layer: "overlay" }), "overlay");
    assert.equal(DesktopWidgetRegistry.layerOf({ layer: "wallpaper" }), "bottom");
    assert.equal(DesktopWidgetRegistry.layerOf({ layer: "invalid", showOnOverlay: true }), "overlay");
});

test("setLayer validates arguments and errors early", () => {
    const { context } = createIpcContext([{ id: "w1", widgetType: "desktopClock", enabled: true, config: {} }]);

    assert.equal(context.setLayer("", "overlay"), "ERROR: No instance ID specified");
    assert.equal(context.setLayer("nonexistent", "overlay"), "DESKTOP_WIDGET_NOT_FOUND: nonexistent");
    assert.equal(context.setLayer("w1", "top"), "ERROR: Invalid layer 'top'. Must be one of: background, bottom, overlay");
    assert.equal(context.setLayer("w1", "wallpaper"), "ERROR: Invalid layer 'wallpaper'. Must be one of: background, bottom, overlay");
    assert.equal(context.setLayer("w1", "invalid"), "ERROR: Invalid layer 'invalid'. Must be one of: background, bottom, overlay");
});

test("setLayer updates layer and keeps showOnOverlay synchronized", () => {
    const { context, configUpdates } = createIpcContext([{ id: "w1", widgetType: "desktopClock", enabled: true, config: {} }]);

    assert.equal(context.setLayer("w1", "background"), "DESKTOP_WIDGET_LAYER_SET: w1 -> background");
    assert.deepEqual(JSON.parse(JSON.stringify(configUpdates[0])), ["w1", { layer: "background", showOnOverlay: false }]);

    assert.equal(context.setLayer("w1", "overlay"), "DESKTOP_WIDGET_LAYER_SET: w1 -> overlay");
    assert.deepEqual(JSON.parse(JSON.stringify(configUpdates[1])), ["w1", { layer: "overlay", showOnOverlay: true }]);

    assert.equal(context.setLayer("w1", "bottom"), "DESKTOP_WIDGET_LAYER_SET: w1 -> bottom");
    assert.deepEqual(JSON.parse(JSON.stringify(configUpdates[2])), ["w1", { layer: "bottom", showOnOverlay: false }]);
});

test("toggleOverlay and setOverlay maintain backward compatibility with layer", () => {
    const { context, configUpdates } = createIpcContext([
        { id: "w1", widgetType: "desktopClock", enabled: true, config: { layer: "bottom" } },
        { id: "w2", widgetType: "desktopClock", enabled: true, config: { showOnOverlay: true } }
    ]);

    // toggleOverlay flips bottom -> overlay
    assert.equal(context.toggleOverlay("w1"), "DESKTOP_WIDGET_OVERLAY_ENABLED: w1");
    assert.deepEqual(JSON.parse(JSON.stringify(configUpdates[0])), ["w1", { layer: "overlay", showOnOverlay: true, layerBeforeOverlay: "bottom" }]);

    // toggleOverlay flips overlay -> bottom
    assert.equal(context.toggleOverlay("w2"), "DESKTOP_WIDGET_OVERLAY_DISABLED: w2");
    assert.deepEqual(JSON.parse(JSON.stringify(configUpdates[1])), ["w2", { layer: "bottom", showOnOverlay: false }]);

    // setOverlay explicit false restores bottom
    assert.equal(context.setOverlay("w1", "false"), "DESKTOP_WIDGET_OVERLAY_DISABLED: w1");
    assert.deepEqual(JSON.parse(JSON.stringify(configUpdates[2])), ["w1", { layer: "bottom", showOnOverlay: false }]);
});

test("toggleOverlay and setOverlay restore background layer", () => {
    const { context, instances, configUpdates } = createIpcContext([
        { id: "bg", widgetType: "desktopClock", enabled: true, config: { layer: "background" } }
    ]);

    assert.equal(context.toggleOverlay("bg"), "DESKTOP_WIDGET_OVERLAY_ENABLED: bg");
    assert.equal(instances[0].config.layer, "overlay");
    assert.equal(instances[0].config.layerBeforeOverlay, "background");

    assert.equal(context.toggleOverlay("bg"), "DESKTOP_WIDGET_OVERLAY_DISABLED: bg");
    assert.deepEqual(JSON.parse(JSON.stringify(configUpdates[1])), ["bg", { layer: "background", showOnOverlay: false }]);

    // Repeated setOverlay(true) preserves layerBeforeOverlay, and setOverlay(false) restores background
    assert.equal(context.setOverlay("bg", "true"), "DESKTOP_WIDGET_OVERLAY_ENABLED: bg");
    assert.equal(context.setOverlay("bg", "true"), "DESKTOP_WIDGET_OVERLAY_ENABLED: bg");
    assert.equal(instances[0].config.layerBeforeOverlay, "background");
    assert.equal(context.setOverlay("bg", "false"), "DESKTOP_WIDGET_OVERLAY_DISABLED: bg");
    assert.equal(instances[0].config.layer, "background");
    assert.equal(instances[0].config.layerBeforeOverlay, undefined);

    // Calling setOverlay(false) when already on background keeps background
    assert.equal(context.setOverlay("bg", "false"), "DESKTOP_WIDGET_OVERLAY_DISABLED: bg");
    assert.equal(instances[0].config.layer, "background");
});

test("setLayer clears saved layerBeforeOverlay", () => {
    const { context, instances } = createIpcContext([
        { id: "bg", widgetType: "desktopClock", enabled: true, config: { layer: "background" } }
    ]);

    context.toggleOverlay("bg");
    assert.equal(instances[0].config.layerBeforeOverlay, "background");

    context.setLayer("bg", "overlay");
    assert.equal(instances[0].config.layerBeforeOverlay, undefined);

    context.toggleOverlay("bg");
    assert.equal(instances[0].config.layer, "bottom");
});

test("status includes layer and overlay state", () => {
    const { context } = createIpcContext([
        { id: "w1", widgetType: "desktopClock", enabled: true, config: { layer: "background" } },
        { id: "w2", widgetType: "desktopClock", enabled: true, config: { layer: "background", showOnOverlay: true } }
    ]);

    const status = context.status("w1");
    assert.match(status, /layer: background/);
    assert.match(status, /overlay: false/);

    const statusConflict = context.status("w2");
    assert.match(statusConflict, /layer: background/);
    assert.match(statusConflict, /overlay: false/);
});
