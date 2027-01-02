import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));

const defaults = loadScript(new URL("../Common/settings/BarWidgetDefaults.js", import.meta.url));

const plain = (value) => JSON.parse(JSON.stringify(value));
const migrate = (settings) => plain(store.migrateToVersion(Object.assign({ configVersion: 49 }, settings), 50));
const bar = (position, widgets, extra = {}) => Object.assign({ id: "default", position, leftWidgets: [], centerWidgets: [], rightWidgets: widgets }, extra);

test("a saved theme color becomes low and charging, level and a missing key stay", () => {
    const result = migrate({ barConfigs: [bar(0, [], { batteryColorMode: "theme" }), bar(0, [], { batteryColorMode: "level" }), bar(0, [])] });
    assert.equal(result.barConfigs[0].batteryColorMode, "lowcharging");
    assert.equal(result.barConfigs[1].batteryColorMode, "level");
    assert.equal("batteryColorMode" in result.barConfigs[2], false);
    assert.equal(result.configVersion, 50);
});

test("old styles fold into solid, circle and duo and keep the meter orientation of the bar", () => {
    const styles = ["solid", "outline", "ring", "duo", "icon", "circle", "future"].map(batteryStyle => ({ id: "battery", batteryStyle }));
    const horizontal = migrate({ barConfigs: [bar(1, styles)] }).barConfigs[0].rightWidgets;
    assert.deepEqual(horizontal.map(w => w.batteryStyle), ["solid", "solid", "circle", "duo", "icon", "circle", "future"]);
    assert.deepEqual(horizontal.map(w => w.batteryDirection), ["horizontal", "horizontal", "horizontal", "horizontal", "vertical", undefined, undefined]);
    for (const position of [2, 3]) {
        const vertical = migrate({ barConfigs: [bar(position, styles)] }).barConfigs[0].rightWidgets;
        assert.deepEqual(vertical.map(w => w.batteryDirection).slice(0, 4), ["vertical", "vertical", "vertical", "vertical"]);
    }
});

test("entries that relied on the old defaults keep their upright look", () => {
    const widgets = () => [{ id: "battery", batteryStyle: "icon", batteryDirection: "horizontal" }, { id: "battery" }, "battery"];
    const horizontal = migrate({ barConfigs: [bar(0, widgets())] }).barConfigs[0].rightWidgets;
    assert.deepEqual(horizontal, [{ id: "battery", batteryStyle: "icon", batteryDirection: "horizontal" }, { id: "battery" }, "battery"]);
    const vertical = migrate({ barConfigs: [bar(2, widgets())] }).barConfigs[0].rightWidgets;
    assert.deepEqual(vertical, [{ id: "battery", batteryStyle: "icon", batteryDirection: "horizontal" }, { id: "battery", batteryDirection: "vertical" }, { id: "battery", enabled: true, batteryDirection: "vertical" }]);
});

test("dock widgets follow the dock position", () => {
    const dock = (position) => ({ position, widgets: [{ id: "x1", widgetId: "battery", batteryStyle: "outline" }, { id: "x2", widgetId: "clock", batteryStyle: "outline" }] });
    const result = migrate({ dockConfigs: [dock(1), dock(2)] }).dockConfigs;
    assert.equal(result[0].widgets[0].batteryStyle, "solid");
    assert.equal(result[0].widgets[0].batteryDirection, "horizontal");
    assert.equal(result[1].widgets[0].batteryDirection, "vertical");
    assert.deepEqual(result[0].widgets[1], { id: "x2", widgetId: "clock", batteryStyle: "outline" });
});

test("partial or foreign shapes do not throw", () => {
    for (const settings of [{}, { barConfigs: {} }, { barConfigs: [null, 3, { rightWidgets: "x" }, { rightWidgets: [null, 1] }] }, { dockConfigs: [null, { widgets: 5 }] }])
        assert.doesNotThrow(() => migrate(settings));
});

test("theme colored bars end up on theme again, from 2.1 and from 2.2", () => {
    const upgrade = (configVersion, batteryColorMode) => plain(store.migrateToVersion({ configVersion, barConfigs: [bar(0, [], { batteryColorMode })] }, 55)).barConfigs[0].batteryColorMode;
    assert.equal(upgrade(49, "theme"), "theme");
    assert.equal(upgrade(54, "lowcharging"), "theme");
    assert.equal(upgrade(54, "primary"), "primary");
    assert.equal(upgrade(54, "level"), "level");
});

test("the icon stands upright on any bar, a meter follows the bar", () => {
    assert.equal(defaults.batteryDirection(defaults.option("battery", null, "batteryStyle"), false), "vertical");
    assert.equal(defaults.batteryDirection("solid", false), "horizontal");
    assert.equal(defaults.batteryDirection("solid", true), "vertical");
});
