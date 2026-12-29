import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const store = loadScript(new URL("../Common/settings/SettingsStore.js", import.meta.url));
const dockConfig = loadScript(new URL("../Common/settings/DockConfig.js", import.meta.url));
const widgetDefaults = loadScript(new URL("../Common/settings/BarWidgetDefaults.js", import.meta.url));

test("launcher logo globals land on every launcher button instance and are dropped", () => {
    const migrated = JSON.parse(JSON.stringify(store.migrateToVersion({
        configVersion: 28,
        launcherLogoMode: "os",
        launcherLogoColorOverride: "#ff0000",
        launcherLogoColorInvertOnMode: true,
        barConfigs: [{ id: "a", leftWidgets: ["launcherButton"], rightWidgets: [{ id: "launcherButton", enabled: false, launcherLogoMode: "dank" }] }, { id: "b", centerWidgets: ["clock"] }]
    }, 29)));
    assert.equal(migrated.configVersion, 29);
    assert.deepEqual(migrated.barConfigs[0].leftWidgets, [{ id: "launcherButton", enabled: true, launcherLogoMode: "os", launcherLogoColorOverride: "#ff0000" }]);
    assert.deepEqual(migrated.barConfigs[0].rightWidgets, [{ id: "launcherButton", enabled: false, launcherLogoMode: "dank", launcherLogoColorOverride: "#ff0000" }]);
    assert.deepEqual(migrated.barConfigs[1].centerWidgets, ["clock"]);
    assert.deepEqual(Object.keys(migrated).filter(key => key.startsWith("launcherLogo")), []);
});

test("a launcher logo color saved as a color value reads back as a hex string", () => {
    const blue = { r: 23 / 255, g: 147 / 255, b: 209 / 255, a: 1, hsvHue: 0.56 };
    const dock = dockConfig.normalize([{ id: "dock", widgets: [], launcherLogoColorOverride: blue }])[0];
    assert.equal(dock.launcherLogoColorOverride, "#1793d1");
    for (const widgetType of ["launcherButton", "appsDock"])
        assert.equal(widgetDefaults.option(widgetType, { launcherLogoColorOverride: blue }, "launcherLogoColorOverride"), "#1793d1");
    assert.equal(widgetDefaults.option("launcherButton", { launcherLogoColorOverride: Object.assign({}, blue, { a: 0.5 }) }, "launcherLogoColorOverride"), "#801793d1");
    for (const value of ["", "primary", "surface", "#123456"])
        assert.equal(dockConfig.normalize([{ id: "dock", widgets: [], launcherLogoColorOverride: value }])[0].launcherLogoColorOverride, value);
});
