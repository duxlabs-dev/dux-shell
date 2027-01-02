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

const migrateIslandOptions = barConfigs => JSON.parse(JSON.stringify(store.migrateToVersion({ configVersion: 55, barConfigs }, 57))).barConfigs;

test("an island takes over the options of the first switcher and tray it finds", () => {
    const bar = {
        id: "a",
        island: true,
        leftWidgets: [{ id: "workspaceSwitcher", enabled: false, reverseScrolling: true, workspacePaddingCount: 6, showWorkspaceApps: true }],
        centerWidgets: [{ widgetId: "systemTray", trayMaxVisibleItems: 2, trayIconSpacing: 4 }],
        rightWidgets: [
            null,
            { id: "workspaceSwitcher", reverseScrolling: false, workspaceFollowFocus: true },
            { id: "systemTray", trayMaxVisibleItems: 9, trayAutoOverflow: false }
        ]
    };
    assert.deepEqual(migrateIslandOptions([bar])[0], {
        ...bar,
        islandWidgetOptions: {
            workspaceSwitcher: { reverseScrolling: true, workspacePaddingCount: 6 },
            systemTray: { trayMaxVisibleItems: 2 }
        }
    });
});

test("hosted and waiting islands are carried over, a plain bar and a former island are not", () => {
    const tray = { id: "systemTray", trayAutoOverflow: false };
    const options = { systemTray: { trayAutoOverflow: false } };
    const layout = [{ id: "tray", enabled: true }];
    const bars = [
        null,
        { id: "plain", rightWidgets: [tray] },
        { id: "hosted", leftWidgets: ["clock", "island"], rightWidgets: [tray] },
        { id: "off", centerWidgets: [{ id: "island", enabled: false, islandOuterGap: 6 }, tray] },
        { id: "former", islandHomeLayout: layout, rightWidgets: [tray] },
        { id: "waiting", island: true, rightWidgets: [tray], islandWidgetStash: { entry: "island", sectionId: "left", index: 0 } },
        { id: "nothing set", island: true, leftWidgets: ["systemTray"], islandWidgetStash: { entry: "island", sectionId: "left", index: 0 } }
    ];
    assert.deepEqual(migrateIslandOptions(bars), [
        null,
        bars[1],
        { ...bars[2], leftWidgets: ["clock", { id: "island", enabled: true, islandWidgetOptions: options }] },
        { ...bars[3], centerWidgets: [{ id: "island", enabled: false, islandOuterGap: 6, islandWidgetOptions: options }, tray] },
        bars[4],
        { ...bars[5], islandWidgetOptions: options, islandWidgetStash: { entry: { id: "island", enabled: true, islandWidgetOptions: options }, sectionId: "left", index: 0 } },
        bars[6]
    ]);
});

test("a second run keeps what the user set on the island", () => {
    const options = { workspaceSwitcher: { reverseScrolling: false } };
    const bars = [
        { id: "a", island: true, islandWidgetOptions: options, leftWidgets: [{ id: "workspaceSwitcher", reverseScrolling: true }, { id: "systemTray", trayAutoOverflow: false }] },
        { id: "b", leftWidgets: [{ id: "workspaceSwitcher", reverseScrolling: true }, { id: "island", islandWidgetOptions: {} }] }
    ];
    assert.deepEqual(migrateIslandOptions(bars), bars);
});
