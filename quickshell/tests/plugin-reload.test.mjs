import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const source = readFileSync(new URL("../Services/PluginService.qml", import.meta.url), "utf8");
const PluginGrants = loadScript(new URL("../Common/PluginGrants.js", import.meta.url));
const ManifestSettings = loadScript(new URL("../Common/PluginManifestSettings.js", import.meta.url));
const PluginPermissions = loadScript(new URL("../Common/PluginPermissions.js", import.meta.url));

function service({ enabled = true, type = "widget" } = {}) {
    const compiled = new Map();
    const files = new Map();
    const requests = [];
    const pending = [];
    const failures = [];
    const destroyed = [];
    const manifest = { id: "fixture", name: "Fixture", type, component: "./Widget.qml", settings: "./Settings.qml" };
    // It runs inside the shell, where these tests can see what became of it.
    const stored = { enabled, grantedPermissions: ["in_shell"], grantedTo: "/plugins/fixture", accessVersion: 2 };
    const context = vm.createContext({
        Date, Object,
        PluginGrants, ManifestSettings, PluginPermissions,
        SessionData: { takePluginAccessRecorded: () => false },
        _starts: {}, _awaited: {}, _lastStart: 0, _accessTold: {}, _askNext: {}, _keepsEarlier: null, _unavailableTold: false, _sessionAccess: {}, _asks: {}, _askBuckets: {}, _moving: {}, accessVersion: 2,
        accessRequested: (id, permissions, kind, token) => context.answerAccess(id, "always", token),
        accessDropped() {},
        AdminPolicy: { sandboxedPluginsOnly: false },
        PluginSandboxService: { unavailableReason: () => "no workers here", stop() {} },
        pluginRuntimes: {},
        availablePlugins: {}, loadedPlugins: {}, knownManifests: {}, pathToPluginId: {},
        pluginWidgetComponents: {}, pluginDesktopComponents: {}, pluginDaemonComponents: {},
        pluginLauncherComponents: {}, pluginDashComponents: {}, pluginDashCardComponents: {},
        pluginInstances: {}, pluginDaemonInstances: {}, installingPlugins: {}, _componentRevisions: {},
        _daemonSpawnQueue: [], _daemonSpawnTimer: { restart() {} },
        pluginSurfaceKeys: ["widget", "desktop", "daemon", "launcher", "dash", "dashCard"],
        log: { error() {}, warn() {}, info() {} },
        Paths: { toFileUrl: path => path.startsWith("file://") ? path : "file://" + path },
        SettingsData: {
            widgetInstanceListKeys: ["desktopWidgetInstances"],
            desktopWidgetInstances: [{ id: "dw_1", widgetType: "fixture" }],
            getPluginSetting: (id, key, fallback) => stored[key] ?? fallback,
            setPluginSetting: (id, key, value) => (stored[key] = value),
            removePluginSetting: (id, key) => delete stored[key],
            pluginSettings: {}
        },
        AppSearchService: { builtInPlugins: { dms_settings: {} } },
        DesktopWidgetRegistry: { registeredWidgets: { desktopClock: { type: "builtin" } } },
        DMSService: { update: (id, callback) => requests.push(callback), installedPlugins: [] },
        ShellVersionService: { checkVersionRequirement: requirement => !requirement.startsWith(">=99"), getParsedShellVersion: () => ({}) },
        Component: { Error: 3, PreferSynchronous: 0 },
        I18n: { tr: text => Object.assign(new String(text), { arg: value => text.replace("%1", value) }) },
        ToastService: { showError() {}, showWarning() {} },
        IslandActivityService: { clearSource: id => destroyed.push("island:" + id) },
        NotificationInterceptorService: { clearSource: id => destroyed.push("notification-interceptors:" + id) },
        // Like Qt's type loader, a URL keeps whatever it first compiled to, errors included.
        Qt: { createComponent(url) {
            if (!compiled.has(url)) {
                const value = files.get(url.split("?")[0]);
                compiled.set(url, value instanceof Error
                    ? { status: 3, errorString: () => value.message, destroy() {} }
                    : { value, createObject() { return this.value; }, destroy() { destroyed.push(url); } });
            }
            return compiled.get(url);
        } },
        pluginLoaded() {}, pluginUnloaded() {}, pluginListUpdated() {},
        pluginLoadFailed: (id, error) => failures.push(error),
        _clearLoadError() {}, _setLoadError() {}, _updateAvailablePluginsList() {},
        _loadPluginTranslations() {}, _cleanupPluginStateWriter() {},
        isPluginLoaded: id => !!context.loadedPlugins[id],
        loadPluginManifestFile: (path, source, time, afterLoad) => pending.push(() => {
            context._onManifestParsed(path, manifest, source, time);
            afterLoad?.();
        })
    });
    context.root = context;
    for (const match of source.matchAll(/^    function (\w+)\([^\n]*\)(?:: \w+)? \{\n[\s\S]*?^    \}/gm)) {
        if (match[1] in context)
            continue;
        vm.runInContext(match[0], context);
    }
    files.set("file:///plugins/fixture/Widget.qml", 12);
    context._onManifestParsed("/plugins/fixture/plugin.json", manifest, "user", 1);
    return { context, files, requests, pending, failures, manifest, destroyed };
}

test("successful updates replace cached components and reread the manifest", () => {
    const { context, files, requests, pending, manifest } = service();
    assert.equal(context.pluginWidgetComponents.fixture.value, 12);
    files.set("file:///plugins/fixture/Widget.qml", 16);
    manifest.version = "2.0.0";
    let response;
    context.updatePlugin("fixture", value => response = value);
    const result = { result: { success: true } };
    requests.shift()(result);
    assert.equal(response, undefined);
    assert.equal(pending.length, 1);
    pending.shift()();
    assert.equal(response, result);
    assert.equal(context.pluginWidgetComponents.fixture.value, 16);
    assert.equal(context.availablePlugins.fixture.version, "2.0.0");
});

test("an update whose registry entry needs a newer shell is refused before the download", () => {
    const { context, requests, pending } = service();
    context.DMSService.installedPlugins = [{ id: "fixture", requires_dms: ">=99.0.0" }];
    let response;
    context.updatePlugin("fixture", value => response = value);
    assert.equal(requests.length, 0);
    assert.equal(pending.length, 0);
    assert.match(response.error, /99\.0\.0/);
    context.DMSService.installedPlugins = [{ id: "fixture", requires_dms: ">=1.0.0" }];
    context.updatePlugin("fixture");
    assert.equal(requests.length, 1);
});

test("failed updates preserve the running plugin and forward the error", () => {
    const { context, requests, pending } = service();
    const component = context.pluginWidgetComponents.fixture;
    let response;
    context.updatePlugin("fixture", value => response = value);
    requests.shift()({ error: "download failed" });
    assert.equal(response.error, "download failed");
    assert.equal(pending.length, 0);
    assert.equal(context.pluginWidgetComponents.fixture, component);
});

test("updating a disabled plugin keeps it disabled and its next load is fresh", () => {
    const { context, files, requests, pending } = service({ enabled: false });
    context.loadPlugin("fixture");
    context.unloadPlugin("fixture");
    files.set("file:///plugins/fixture/Widget.qml", 18);
    context.updatePlugin("fixture");
    requests.shift()({});
    pending.shift()();
    assert.equal(context.isPluginLoaded("fixture"), false);
    context.loadPlugin("fixture");
    assert.equal(context.pluginWidgetComponents.fixture.value, 18);
});

test("reload and rescan retain fresh components across disable and enable", () => {
    const { context, files, pending } = service();
    for (let value = 13; value <= 16; value++) {
        files.set("file:///plugins/fixture/Widget.qml", value);
        assert.equal(context.reloadPlugin("fixture"), true);
        assert.equal(context.pluginWidgetComponents.fixture.value, value);
        context.unloadPlugin("fixture");
        context.loadPlugin("fixture");
        assert.equal(context.pluginWidgetComponents.fixture.value, value);
    }
    files.set("file:///plugins/fixture/Widget.qml", 20);
    context.forceRescanPlugin("fixture");
    pending.shift()();
    assert.equal(context.pluginWidgetComponents.fixture.value, 20);
});

test("rescan picks up changed surfaces and preserves automatic desktop loading", () => {
    const { context, files, pending, manifest } = service({ enabled: null, type: "desktop" });
    assert.equal(context.pluginDesktopComponents.fixture.value, 12);
    manifest.component = "./Desktop.qml";
    files.set("file:///plugins/fixture/Desktop.qml", 24);
    context.forceRescanPlugin("fixture");
    pending.shift()();
    assert.equal(context.pluginDesktopComponents.fixture.value, 24);
});

test("rescan keeps a disabled desktop widget off", () => {
    const { context, pending } = service({ enabled: false, type: "desktop" });
    assert.equal(context.pluginDesktopComponents.fixture, undefined);
    context.forceRescanPlugin("fixture");
    pending.shift()();
    assert.equal(context.pluginDesktopComponents.fixture, undefined);
});

test("an update cannot take over another plugin's id", () => {
    const named = id => ({ id, name: "Victim", type: "widget", component: "./Widget.qml" });
    const path = "/plugins/fixture/plugin.json";
    const installed = service().context;
    installed._onManifestParsed("/plugins/victim/plugin.json", named("victim"), "system", 1);
    installed._onManifestParsed(path, named("victim"), "user", 2);
    assert.equal(installed.availablePlugins.victim.pluginDirectory, "/plugins/victim");
    const gone = service().context;
    gone.SettingsData.pluginSettings = { victim: { token: "x" } };
    gone._onManifestParsed(path, named("victim"), "user", 2);
    assert.equal(gone.availablePlugins.victim, undefined);
    const later = service().context;
    later.pathToPluginId = {};
    later.SettingsData.pluginSettings = { fixture: { grantedTo: "/plugins/fixture" }, victim: { token: "x" } };
    later._onManifestParsed(path, named("victim"), "user", 2);
    assert.equal(later.availablePlugins.victim, undefined);
    const renamed = service().context;
    renamed._onManifestParsed(path, named("renamed"), "user", 2);
    assert.equal(renamed.availablePlugins.renamed.pluginDirectory, "/plugins/fixture");
    const copy = service().context;
    copy._onManifestParsed("/system/victim/plugin.json", named("victim"), "system", 1);
    copy._onManifestParsed("/plugins/victim/plugin.json", named("victim"), "user", 1);
    assert.equal(copy.availablePlugins.victim.source, "user");
});

test("plugin names are cleaned and cut", () => {
    const { context } = service();
    const name = text => {
        context._onManifestParsed("/plugins/n/plugin.json", { id: "n", name: text, type: "widget", component: "./Widget.qml" }, "user", 2);
        const made = context.availablePlugins.n.name;
        delete context.availablePlugins.n;
        return made;
    };
    assert.equal(name("Weather"), "Weather");
    assert.equal(name("Shell\n\n\u202eprompt"), "Shell prompt");
    assert.equal(name("x".repeat(500)).length, 64);
    assert.equal(name("\n\t"), "n");
});

test("uninstalling clears the granted permissions", () => {
    const { context } = service();
    const kept = { p: { grantedPermissions: ["process"], grantedTo: "/plugins/p", runInShell: true, askedAccess: { commands: ["x"] }, city: "Oslo" } };
    Object.assign(context, { undoUninstallTimer: { stop() {}, restart() {} }, lastUninstalledPlugin: null });
    Object.assign(context.SettingsData, {
        getPluginSetting: (id, key, fallback) => kept[id]?.[key] ?? fallback,
        setPluginSetting: (id, key, value) => (kept[id][key] = value),
        removePluginSetting: (id, key) => delete kept[id][key]
    });
    context.noteUninstalled("p", "P", true, "https://example.com/p");
    // Without a record it would count as a plugin from before permissions.
    assert.deepEqual(JSON.parse(JSON.stringify(kept.p)), { grantedPermissions: [], city: "Oslo" });
});

test("single component dash plugins load onto their dash surface", () => {
    for (const [type, key] of [["dash", "pluginDashComponents"], ["dashCard", "pluginDashCardComponents"]]) {
        const { context } = service({ type });
        assert.deepEqual(context.availablePlugins.fixture.surfaces, [type]);
        assert.equal(context[key].fixture.value, 12);
        assert.equal(context.pluginWidgetComponents.fixture, undefined);
    }
});

test("unloading clears island activities and destroys the plugin's components", () => {
    const { context, destroyed } = service();
    assert.equal(context.unloadPlugin("fixture"), true);
    assert.deepEqual(destroyed, ["island:fixture", "notification-interceptors:fixture", "file:///plugins/fixture/Widget.qml"]);
    assert.equal(context.pluginWidgetComponents.fixture, undefined);
});

test("settings and startup checks use the current plugin revision", () => {
    const { context, files } = service();
    const path = "/plugins/fixture/Settings.qml";
    files.set("file://" + path, 12);
    const before = context.pluginComponentUrl("fixture", path);
    assert.equal(context.Qt.createComponent(before).value, 12);
    files.set("file://" + path, 18);
    context.reloadPlugin("fixture");
    const after = context.pluginComponentUrl("fixture", path);
    assert.equal(context.Qt.createComponent(after).value, 18);
    assert.equal(context.pluginComponentUrl("fixture", "file://" + path), after);
    assert.equal(context.pluginComponentUrl("fixture", null), "");
    assert.equal(context._makeStartupCheckObject("fixture", { startupCheckPath: path }), 18);
});

test("unload failures abort reload and rescan without discarding the manifest", () => {
    const { context, pending } = service();
    const plugin = context.availablePlugins.fixture;
    context.unloadPlugin = () => false;
    assert.equal(context.reloadPlugin("fixture"), false);
    context.forceRescanPlugin("fixture");
    assert.equal(context.availablePlugins.fixture, plugin);
    assert.equal(pending.length, 0);
});

test("updated startup checks still prevent activation on failure", () => {
    const { context, files, pending, manifest, failures } = service();
    manifest.startupCheck = "./Check.qml";
    files.set("file:///plugins/fixture/Check.qml", {
        check: () => "dependency unavailable",
        destroy() {}
    });
    context.forceRescanPlugin("fixture");
    pending.shift()();
    assert.equal(context.isPluginLoaded("fixture"), false);
    assert.equal(failures.at(-1), "dependency unavailable");
    files.set("file:///plugins/fixture/Check.qml", {
        check: () => null,
        destroy() {}
    });
    context.forceRescanPlugin("fixture");
    pending.shift()();
    assert.equal(context.isPluginLoaded("fixture"), true);
    files.set("file:///plugins/fixture/Check.qml", {
        check: () => "dependency removed",
        destroy() {}
    });
    context.reloadPlugin("fixture");
    assert.equal(context.isPluginLoaded("fixture"), false);
    assert.equal(failures.at(-1), "dependency removed");
});

test("startup checks that cannot run prevent activation", () => {
    const { context, files, pending, manifest, failures } = service();
    const createComponent = context.Qt.createComponent;
    context.Qt.createComponent = url => url.startsWith("file:///plugins/fixture/Broken.qml") ? { status: 3, errorString: () => "module missing" } : createComponent(url);
    const cases = [
        ["./Broken.qml", null, "module missing"],
        ["./Check.qml", { destroy() {} }, "startupCheck has no check function"],
        ["./Check.qml", { check() { throw new Error("sync throw"); }, destroy() {} }, "sync throw"],
        ["./Check.qml", { check(done) { throw new Error("async throw"); }, destroy() {} }, "async throw"]
    ];
    for (const [path, probe, error] of cases) {
        manifest.startupCheck = path;
        files.set("file:///plugins/fixture/Check.qml", probe);
        context.forceRescanPlugin("fixture");
        pending.shift()();
        assert.equal(context.isPluginLoaded("fixture"), false, error);
        assert.equal(failures.at(-1), error);
    }
});

test("composite updates refresh every surface without creating daemons synchronously", () => {
    const { context, files, pending, manifest } = service();
    delete manifest.component;
    manifest.components = Object.fromEntries(context.pluginSurfaceKeys.map(surface => [surface, "./" + surface + ".qml"]));
    for (const value of [12, 20]) {
        for (const surface of context.pluginSurfaceKeys)
            files.set("file:///plugins/fixture/" + surface + ".qml", value);
        context.forceRescanPlugin("fixture");
        pending.shift()();
        for (const key of ["pluginWidgetComponents", "pluginDesktopComponents", "pluginDaemonComponents", "pluginLauncherComponents", "pluginDashComponents", "pluginDashCardComponents"])
            assert.equal(context[key].fixture.value, value);
        assert.equal(context.pluginDaemonInstances.fixture, undefined);
    }
});

test("enabling again after a failed load compiles the fixed files", () => {
    const cases = [
        ["Widget.qml", {}, "pluginWidgetComponents"],
        ["Check.qml", { startupCheck: "./Check.qml" }, "pluginWidgetComponents"]
    ];
    for (const [file, extra, key] of cases) {
        const { context, files, pending, manifest, failures } = service({ enabled: false });
        Object.assign(manifest, extra);
        context.forceRescanPlugin("fixture");
        pending.shift()();
        files.set("file:///plugins/fixture/" + file, new Error("Script unavailable"));
        assert.equal(context.enablePlugin("fixture") && context.isPluginLoaded("fixture"), false, file);
        assert.match(failures.at(-1), /Script unavailable/, file);
        files.set("file:///plugins/fixture/Widget.qml", 30);
        files.set("file:///plugins/fixture/Check.qml", { check: () => null, destroy() {} });
        context.enablePlugin("fixture");
        assert.equal(context.isPluginLoaded("fixture"), true, file);
        assert.equal(context[key].fixture.value, 30, file);
    }
});

test("a stale directory listing explains that the shell needs a restart", () => {
    const cases = [
        ["Script file:///plugins/fixture/Helper.js unavailable\nfile:///plugins/fixture/Helper.js: File name case mismatch", /Restart DMS/],
        ["Widget.qml:3:1: Type Helper unavailable", /^$/]
    ];
    for (const [message, details] of cases) {
        const { context, files } = service({ enabled: false });
        const errors = [];
        context._setLoadError = (id, error) => errors.push(error);
        files.set("file:///plugins/fixture/Widget.qml", new Error(message));
        assert.equal(context.loadPlugin("fixture"), false);
        assert.equal(errors.at(-1).title, message);
        assert.match(String(errors.at(-1).details), details);
    }
});

test("manifests with unsafe or built-in ids are refused", () => {
    for (const id of ["../../.config/autostart", "a/b", "..", ".hidden", "a b", "", "x".repeat(65), 7, "dms_settings", "desktopClock"]) {
        const { context } = service();
        context._onManifestParsed("/plugins/other/plugin.json", { id, name: "Other", type: "widget", component: "./Widget.qml" }, "user", 2);
        assert.deepEqual(Object.keys(context.availablePlugins), ["fixture"], JSON.stringify(id));
    }
    const { context } = service();
    context._onManifestParsed("/plugins/other/plugin.json", { id: "other.plugin-2_x", name: "Other", type: "widget", component: "./Widget.qml" }, "user", 2);
    assert.equal("other.plugin-2_x" in context.availablePlugins, true);
});
