import assert from "node:assert/strict";
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, posix } from "node:path";
import { spawnSync } from "node:child_process";
import test from "node:test";
import { fileURLToPath } from "node:url";
import vm from "node:vm";
import { loadScript } from "./qml-script.mjs";
import { api, apiFile, dashMirror, dashTokens, dashTokensFile, i18nMirror, mirrorFile, paths, pathsMirror, sessionMirror, settingsMirror, tokens, tokensFile, weatherMirror } from "../scripts/gen-plugin-runtime.mjs";

const PluginGrants = loadScript(new URL("../Common/PluginGrants.js", import.meta.url));
const PluginCompat = loadScript(new URL("../Common/PluginCompat.js", import.meta.url));
const PluginPermissions = loadScript(new URL("../Common/PluginPermissions.js", import.meta.url));
const PluginCommands = loadScript(new URL("../Common/PluginCommands.js", import.meta.url));
const PluginScan = loadScript(new URL("../Common/PluginScan.js", import.meta.url));
const PluginApi = loadScript(new URL("../Common/PluginApi.js", import.meta.url));
const PluginShared = loadScript(new URL("../Common/PluginShared.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));

function functionSource(file, name) {
    const source = readFileSync(new URL(file, import.meta.url), "utf8");
    const found = source.match(new RegExp(`^    function ${name}\\([^)]*\\)(?:: \\w+)? \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in ${file}`);
    return found[0];
}

const standIns = {
    widget: "../Modules/Plugins/Sandbox/SandboxedWidget.qml",
    launcher: "../Modules/Plugins/Sandbox/SandboxedLauncher.qml",
    desktop: "../Modules/Plugins/Sandbox/SandboxedDesktop.qml",
    dash: "../Modules/Plugins/Sandbox/SandboxedDashTab.qml",
    dashCard: "../Modules/Plugins/Sandbox/SandboxedDashCard.qml",
    daemon: ""
};

// PluginService around one plugin. `sources` maps file names to text, `granted` is the stored
// permission list, `earlier` means enabled before permissions were recorded. `files` are the
// user's own that exist, by path: "folder" or "file".
function service({ files = {}, stored = {}, sources = { "Widget.qml": "import qs.Common\nItem {\n    width: Theme.spacingM\n}\n" }, unavailable = "", runInShell = false, policy = false, granted, earlier = true, answer, ownWorker = false, grantedTo = "/plugins/p", inUse = true } = {}) {
    const calls = { components: [], started: [], errors: {}, scans: 0, asked: [], asks: [], toasts: [], errorToasts: [], disabled: [] };
    const settings = Object.assign({ runInShell, ownWorker }, inUse ? { enabled: true } : {}, granted === undefined ? {} : { grantedPermissions: granted, grantedTo }, stored);
    const context = vm.createContext({
        Object,
        PluginCompat,
        PluginPermissions,
        PluginGrants,
        PluginApi,
        PluginScan,
        accessVersion: 2,
        AdminPolicy: { sandboxedPluginsOnly: policy },
        I18n: { tr: text => Object.assign(new String(text), { arg: value => text.replace("%1", value) }) },
        Qt: {
            resolvedUrl: url => url,
            createComponent: url => {
                calls.components.push(url.split("?")[0]);
                return { status: 1, errorString: () => "" };
            }
        },
        Component: { PreferSynchronous: 0, Error: 3 },
        SettingsData: {
            widgetInstanceListKeys: ["desktopWidgetInstances"],
            desktopWidgetInstances: [],
            getPluginSetting: (id, key, fallback) => settings[key] ?? fallback,
            setPluginSetting: (id, key, value) => (settings[key] = plain(value)),
            removePluginSetting: (id, key) => delete settings[key]
        },
        SessionData: { takePluginAccessRecorded: () => !earlier },
        ToastService: { showError: (title, details) => calls.errorToasts.push(String(details)), showWarning: (title, details) => calls.toasts.push(String(details)) },
        PluginSandboxService: {
            unavailableReason: () => unavailable,
            start: (id, access, uses) => {
                calls.started.push([id, access.grants === null ? null : access.grants.length, plain(uses)]);
                calls.access = plain(access);
                // What does something on its own has a worker at once, which says when it runs.
                const { componentPaths, startupCheckPath } = context.availablePlugins[id];
                if (!componentPaths.daemon && !startupCheckPath)
                    context.sandboxStarted(id);
            },
            stop() {},
            home: "/home/u",
            located: name => name,
            documentFolders: () => ["~/Pictures"],
            lookAt: (paths, done) => done(Object.fromEntries(paths.filter(path => files[path]).map(path => [path, { real: files[path].leadsTo ?? path, folder: files[path] === "folder", size: 1 }]))),
            sharesWorker: () => true,
            isBusy: () => calls.busy === true,
            isShowing: () => calls.showing === true,
            reservedPaths: () => ["/home/u/.config/DankMaterialShell"]
        },
        Proc: {
            runCommand: (id, command, callback) => {
                if (id === null)
                    return callback("", 0);
                if (id.startsWith("plugin-read-"))
                    return callback(Object.entries(sources).flatMap(([file, text]) => plain(PluginScan.linesOf(file, text)).map(line => "./" + file + ":" + line)).join("\n"), 0);
                calls.scans++;
                const dir = command[4];
                callback(Object.entries(sources).flatMap(([file, text]) => PluginCompat.tokens(text).map(token => {
                    const [kind, ...rest] = token.split(" ");
                    const text = rest.join(" ");
                    const raw = { import: "import " + text, file: "\"" + text + "\"", type: text + " {", name: text, member: text, guard: " typeof " + text, net: /^(http|ws)/.test(text) ? "\"" + text : text === "imageUrl" ? " imageUrl:" : text }[kind];
                    return dir + "/" + file + ":" + raw;
                })).join("\n"), 0);
            }
        },
        sandboxSurfaces: standIns,
        availablePlugins: {},
        loadedPlugins: {},
        pluginRuntimes: {},
        pluginWidgetComponents: {},
        pluginLauncherComponents: {},
        pluginDesktopComponents: {},
        pluginDashComponents: {},
        pluginDashCardComponents: {},
        pluginDaemonComponents: {},
        pluginInstances: {},
        pluginDaemonInstances: {},
        _daemonSpawnQueue: [],
        _daemonSpawnTimer: { restart() {} },
        log: { error() {}, warn() {}, info() {} },
        unloadPlugin: id => {
            context.availablePlugins[id].loaded = false;
            delete context.loadedPlugins[id];
        },
        _makeStartupCheckObject: () => {
            calls.checks = (calls.checks ?? 0) + 1;
            return { check: () => null, destroy() {} };
        },
        _normalizeStartupError: result => result,
        _starts: {},
        _awaited: {},
        _lastStart: 0,
        _accessTold: {},
        _askNext: {},
        _keepsEarlier: null,
        _unavailableTold: false,
        _sessionAccess: {},
        _asks: {},
        _askBuckets: {},
        _moving: {},
        moveTimer: { restart: () => (calls.moves = (calls.moves ?? 0) + 1) },
        PluginCommands,
        accessAsked: (id, need) => calls.asks.push(plain(need)),
        accessRequested: (id, permissions, kind, token) => {
            calls.asked.push(plain(permissions));
            calls.token = token;
            if (answer !== undefined)
                context.answerAccess(id, answer, token);
        },
        accessDropped: (id, running) => (calls.dropped ??= []).push([id, running]),
        reloadPlugin: id => (calls.reloaded ??= []).push(id),
        disablePlugin: id => {
            calls.disabled.push(id);
            context._cancelStart(id);
        },
        permissionIcon: () => "",
        permissionLabel: id => id,
        programLabel: name => name,
        pluginSettings: () => settings,
        permissionDescription: () => "",
        grantIcon: () => "",
        grantLabel: grant => grant.kind,
        _setLoadError: (id, error) => (calls.errors[id] = error),
        _clearLoadError() {},
        _destroyComponents() {},
        _invalidatePluginComponents() {},
        _restoreDesktopWidgetsForPlugin() {},
        pluginComponentUrl: (id, path) => "file://" + path,
        pluginLoadFailed() {},
        pluginLoaded() {}
    });
    context.root = context;
    for (const name of [
        "_isRecordOf", "_askedAccess", "_sessionAsked", "_setSession", "_setAsked", "_allowedNow", "commandAllowed",
        "allowedCommands", "refusedCommands", "_commandLines", "_refusedNow", "forgetCommand", "_decide", "_dropAsks", "_move", "_canMove", "_setMoving", "_dropMoving",
        "_declared", "_detected", "_identity", "_offered", "_carryOver", "_onThisComputer", "accessLevel", "askForNamed", "allowChosen", "lookAtChosen",
        "_wantedUnasked", "_refreshWanted", "_missingPermissions", "accessDescription", "_startQuestion",
        "_cancelStart", "_allowAll", "isPluginEnabled", "askAccess", "answerAsk", "accessQuestion", "_recordAccess", "_inUse",
        "_keptOutOfShell", "_provides", "_refusedAccess", "_setRuntime", "_decideRuntime", "runtimeReason", "grantedPermissions",
        "_wanted", "pendingPermissions", "effectivePermissions", "listedPermissions", "setPermission", "hasFullAccess",
        "wouldHaveFullAccess", "accessLines", "answerAccess", "_tellAccess", "_tellUnavailable", "_keepsEarlierAccess", "_loadSandboxed",
        "loadPlugin", "runStartupGate", "_startPlugin", "enablePlugin", "startPlacedPlugin", "startResult", "sandboxStarted", "_takeAwaited",
        "sandboxStartupFailed", "_startupFailed", "isPluginLoaded"
    ])
        vm.runInContext(functionSource("../Services/PluginService.qml", name), context);
    return { context, calls, settings };
}

function plugin(id, manifest = {}) {
    const dir = "/plugins/" + id;
    const components = manifest.components ?? { widget: "Widget.qml" };
    const granted = PluginGrants.normalize(manifest);
    return {
        id,
        name: id,
        source: manifest.source ?? "user",
        permissions: manifest.permissions,
        grants: manifest.grants === undefined ? null : granted.grants,
        grantErrors: granted.errors,
        pluginDirectory: dir,
        surfaces: Object.keys(components),
        componentPaths: Object.fromEntries(Object.entries(components).map(([surface, path]) => [surface, dir + "/" + path])),
        settingsPath: manifest.settings ? dir + "/" + manifest.settings : null,
        startupCheckPath: manifest.startupCheck ? dir + "/" + manifest.startupCheck : null,
        lyrics: manifest.lyrics,
        weather: manifest.weather,
        loaded: false
    };
}

function load(options, manifest, enabling) {
    const made = service(options);
    made.context.availablePlugins.p = plugin("p", manifest);
    let result;
    if (enabling)
        made.context.enablePlugin("p", ok => result = ok);
    else
        made.context.runStartupGate("p", ok => result = ok);
    return {
        ...made,
        runtime: plain(made.context.pluginRuntimes.p),
        // The answer may come after this returns.
        get result() {
            return result;
        }
    };
}

test("plugins are sandboxed by default", () => {
    const { calls, result, runtime } = load({ sources: { "Widget.qml": "import qs.Common\nimport qs.Services\nItem {\n    width: BatteryService.batteryLevel + Theme.spacingM\n}\n" } });
    assert.equal(result, true);
    assert.equal(runtime.sandboxed, true);
    assert.deepEqual(calls.components, [standIns.widget]);
    assert.deepEqual(calls.started, [["p", null, ["BatteryService", "Theme"]]]);
    assert.deepEqual(calls.access, { permissions: [], grants: null, alone: false });
});

test("a service counts as used however the code names it", () => {
    const uses = body => load({ sources: { "Widget.qml": "import QtQuick\nimport qs.Services\nItem {\n" + body + "\n}\n" } }).calls.started[0][2];
    assert.deepEqual(uses("    Connections {\n        target: SessionService\n        function onSessionLocked() {}\n    }"), ["SessionService"]);
    assert.deepEqual(uses("    property var level: BatteryService?.batteryLevel"), ["BatteryService"]);
    const runtime = body => load({ sources: { "Widget.qml": "import QtQuick\nimport qs.Services\nItem {\n" + body + "\n}\n" } }).runtime;
    assert.deepEqual(runtime("    property var events: LyricsService").blockers, ["LyricsService"]);
    // Said, not used.
    assert.equal(runtime("    // Not in what the launcher (AppSearchService) finds.").sandboxed, true);
});

test("a plugin that looks for something newer than the shell does without it in a worker", () => {
    const runtime = body => load({ sources: { "Widget.qml": "import QtQuick\nimport qs.Common\nItem {\n    function go() {\n        " + body + "\n    }\n}\n" } }).runtime;
    assert.deepEqual(runtime('SettingsData.set("blurEnabled", true);').blockers, ["SettingsData.set"]);
    assert.equal(runtime('if (typeof SettingsData.set === "function") SettingsData.set("blurEnabled", true);').sandboxed, true);
    assert.equal(runtime('return SettingsData.isManaged?.("blurEnabled") ?? false;').sandboxed, true);
    // Asking after a singleton that is not there is an error.
    assert.deepEqual(runtime('return typeof ConnectedModeState.surfaces === "function";').blockers, ["ConnectedModeState"]);
});

test("a plugin has started once its worker says its check let it", () => {
    const source = { sources: { "Widget.qml": "Item {\n}\n", "Check.qml": "QtObject {\n}\n" } };
    const passed = load(source, { startupCheck: "Check.qml" }, true);
    assert.deepEqual([passed.result, passed.context.startResult("p")], [undefined, "PENDING"]);
    passed.context.sandboxStarted("p");
    assert.deepEqual([passed.result, passed.context.startResult("p")], [true, "SUCCESS"]);

    const failed = load(source, { startupCheck: "Check.qml" }, true);
    failed.context.sandboxStartupFailed("p", { title: "lyrics is not installed", details: "" });
    assert.equal(failed.result, false);
    assert.equal(failed.calls.errors.p.title, "lyrics is not installed");
});

const widget = body => ({ "Widget.qml": "import Quickshell\nimport Quickshell.Io\nimport qs.Services\nItem {\n" + body + "\n}\n" });
const RUNS = widget("    Process {\n        command: [\"sh\", \"-c\", pluginData.command]\n    }");
const FETCHES = widget("    function get() {\n        const request = new XMLHttpRequest();\n        request.open(\"GET\", \"https://api.somewhere.net/\");\n    }");

test("wanted permissions come from the manifest and the code", () => {
    const wants = (sources, manifest) => load({ sources }, manifest).runtime.wanted;
    assert.deepEqual(wants(undefined, { permissions: ["settings_read", "network", "made_up", "in_shell"] }), ["network"]);
    // Manifests name these for anything that runs a program: what counts is which one.
    assert.deepEqual(wants(undefined, { permissions: ["process", "shell_execute", "dbus", "filesystem_all"] }), []);
    // A command the user writes can be any.
    assert.deepEqual(wants(RUNS), ["process"]);
    assert.deepEqual(wants(FETCHES), ["network"]);
    assert.deepEqual(wants(widget("    property string picture: \"https://cdn.somewhere.net/a.png\"")), ["network"]);
    assert.deepEqual(wants(widget("    function f() {\n        DMSService.dbusCall(\"session\", \"org.clight.clight\", \"/org/clight/clight\");\n    }")), ["dbus:session:org.clight.clight"]);
    // By the bus each name is used with.
    assert.deepEqual(wants(widget("    readonly property string light: \"org.clight.clight\"\n    readonly property string daemon: \"org.clightd.clightd\"\n    function f() {\n        DMSService.dbusCall(\"session\", light, \"/\");\n        DMSService.dbusSubscribe(\"system\", root.daemon, \"\");\n    }")), ["dbus:session:org.clight.clight", "dbus:system:org.clightd.clightd"]);
    assert.deepEqual(wants(widget("    function f(entry) {\n        SessionService.launchDesktopEntry(entry);\n        AudioService.toggleMicMute();\n    }")), ["apps", "microphone"]);
    // A file no surface names may still be loaded by a computed name.
    assert.deepEqual(wants(Object.assign(widget(""), { "Other.qml": RUNS["Widget.qml"] })), ["process"]);
    // Links in documents do not count. Anything but public https is the local network.
    assert.deepEqual(wants(widget("    property string ns: \"http://www.w3.org/2000/svg\"\n    property string hint: \"https://example.com/\"")), []);
    for (const address of [
        "http://localhost:11434/api", "http://192.168.1.4/", "https://nas.local/", "https://media.somewhere.net:8920/",
        "ws://localhost:5899", "https://10.0.0.2/"
    ])
        assert.deepEqual(wants(widget("    property string api: \"" + address + "\"")), ["local_network", "network"], address);
});

test("launcher items with remote pictures need the network", () => {
    const pictures = { "Launcher.qml": "import QtQuick\nQtObject {\n    function getItems(query) {\n        return [{\n            name: query,\n            imageUrl: base + \"/a.png\"\n        }];\n    }\n}\n" };
    assert.deepEqual(load({ sources: pictures }, { components: { launcher: "Launcher.qml" } }).runtime.wanted, ["network"]);
    const local = { "Launcher.qml": pictures["Launcher.qml"].replace("imageUrl", "imagePath").replace("base + \"/a.png\"", "dir + \"/a.png\"") };
    assert.deepEqual(load({ sources: local }, { components: { launcher: "Launcher.qml" } }).runtime.wanted, []);
    assert.deepEqual(plain(PluginCompat.tokens("    source: item.imageUrl\n")).filter(token => token.startsWith("net")), []);
});

test("commands in a plugin's code ask for what they do, wherever they are", () => {
    const wants = sources => {
        const { wanted, mayRun } = load({ sources }).runtime;
        return wanted.concat(mayRun);
    };
    const command = text => widget("    Process {\n        command: " + text + "\n    }");
    for (const [text, permissions] of [
        // These run in the sandbox, or do nothing the user has to be asked about.
        ["[\"notify-send\", \"Done\", root.message]", []],
        ["[\"hyprctl\", \"clients\", \"-j\"]", []],
        ["[\"sh\", \"-c\", \"grep -c x /proc/meminfo | tr -d a\"]", []],
        ["[\"python3\", root.dir + \"/helper.py\"]", []],
        ["[root.program, \"x\"]", []],
        ["[\"kitten-that-nobody-knows\"]", []],
        ["[\"curl\", \"-s\", root.url]", ["network"]],
        ["[\"xdg-open\", root.url]", []],
        ["[\"xdg-open\", \"https://somewhere.net/\"]", ["network"]],
        ["[\"wl-paste\"]", ["clipboard_read"]],
        ["[\"brightnessctl\", \"set\", root.level + \"%\"]", ["use:brightness"]],
        ["[\"sh\", \"-c\", \"sleep 1 && bluetoothctl power on\"]", ["use:bluetooth"]],
        ["[\"docker\", \"restart\", root.name]", ["use:containers"]],
        ["[\"docker\", \"exec\", \"-it\", root.name, \"sh\"]", ["run:docker"]],
        ["[\"firefox\", \"--new-window\", \"https://somewhere.net/\"]", ["network"]],
        ["[\"firefox\"]", ["apps"]],
        ["[\"sudo\", \"-A\", \"pacman\", \"-Syu\"]", ["run:administrator"]],
        ["[\"kitty\", \"-e\", \"htop\"]", ["run:terminal"]],
        ["[\"wtype\", root.text]", ["use:paste"]],
        ["[\"wtype\", \"-k\", \"Return\"]", []],
        ["[\"paplay\", root.dir + \"/bell.wav\"]", ["use:play"]],
        ["[\"openhue\", \"get\", \"lights\"]", ["local_network", "network"]],
        ["[\"systemd-run\", \"--user\", \"--scope\", \"docker\", \"stop\", root.name]", ["use:containers"]],
        ["[\"secret-tool\", \"lookup\", \"service\", \"todoist\"]", ["secret:service=todoist"]]
    ])
        assert.deepEqual(wants(command(text)), permissions, text);
    assert.deepEqual(wants({ "Widget.qml": "import QtMultimedia\nItem {\n    Camera {\n    }\n}\n" }), ["camera"]);
    // In a script that the plugin runs, and not in one it only has.
    const script = "#!/bin/sh\n# sudo reboot\nset -e\necho 'uses docker'\nstatus=$(nmcli radio wifi off)\n";
    assert.deepEqual(wants(Object.assign(command("[\"sh\", root.dir + \"/toggle.sh\"]"), { "toggle.sh": script })), ["use:networks"]);
    assert.deepEqual(wants(Object.assign(command("[\"true\"]"), { "other.sh": script })), []);
    // The network of a script, by the address in it.
    const python = "import urllib.request\nBASE = \"http://homeassistant.local:8123\"\nurllib.request.urlopen(BASE)\n";
    assert.deepEqual(wants(Object.assign(command("[\"python3\", root.dir + \"/fetch.py\"]"), { "fetch.py": python })), ["local_network", "network"]);
});

test("files in the user's home are asked for by name, if they are there", () => {
    const files = { "/home/u/.config/niri": "folder", "/home/u/.config/mimeapps.list": "file", "/home/u/Pictures/Screenshots": "folder", "/home/u/.local/share/khal": "folder", "/home/u/.ssh": "folder", "/home/u/Notes": "folder" };
    const made = (line, options) => load(Object.assign({ files, sources: widget("    property string at: " + line) }, options));
    const wants = (line, options) => made(line, options).runtime.wanted;
    assert.deepEqual(wants("\"~/.config/niri/config.kdl\""), ["fs:~/.config/niri:read"]);
    assert.deepEqual(wants("Quickshell.env(\"HOME\") + \"/.config/mimeapps.list\""), ["fs:~/.config/mimeapps.list:read"]);
    assert.deepEqual(wants("Quickshell.env(\"HOME\") + \"/.ssh/id_ed25519\""), ["fs:~/.ssh:read"]);
    // Nothing to give a plugin, which has a home of its own to look in.
    for (const line of ["\"~/.config/missing/file\"", "Quickshell.env(\"HOME\")", "\"~/.config/dms/settings.json\"", "\"/etc/os-release\"", "Qt.resolvedUrl(\"./data.json\")"])
        assert.deepEqual(wants(line), [], line);
    // What the user wrote in the plugin's settings.
    assert.deepEqual(wants("\"\"", { stored: { source: "/home/u/Notes/", other: ["/home/u/gone", "~", "/etc/passwd"] } }), ["fs:~/Notes:read"]);

    // Reaches everything: a key, and what other programs follow. Not the user's documents.
    for (const [name, full] of [
        ["fs:~/.ssh:read", true], ["fs:~/.config/niri:write", true], ["fs:~/.local/bin/p:write", true], ["fs:~/.bashrc:write", true],
        ["fs:~/.config/niri:read", false], ["fs:~/Pictures/Screenshots:write", false], ["fs:~/.cache/thumbnails:write", false],
        ["fs:~/.cache/gitstatus:write", true], ["fs:~/.config:read", true], ["fs:~/.mozilla:read", true], ["fs:~/snap/firefox/common:read", true], ["fs:/home/other/.ssh:read", true],
        ["fs:/mnt/data/films:read", false], ["fs:/run/media/u/stick/a.png:write", false], ["fs:/mnt/data/.config:write", true], ["fs:/etc/a:write", true], ["dbus:session:org.gnome.Terminal", true], ["dbus:session:org.freedesktop.*", true], ["dbus:system:org.bluez", false], ["dbus:session:org.bluez.obex", true]
    ])
        assert.equal(PluginPermissions.isFull([name], { id: "p", name: "p" }), full, name);
    // Calling itself like something others follow does not make that its own.
    for (const [id, name] of [["bashrc", "fs:~/.bashrc:write"], ["mycode", "fs:~/.config/Code:write"], ["plasmaworkspace", "fs:~/.config/plasma-workspace:write"], ["applications", "fs:~/.local/share/applications:write"]])
        assert.equal(PluginPermissions.isFull([name], { id, name: id }), true, name);
    // The same folder by its whole path.
    const whole = load({ granted: [], files });
    whole.context.askAccess("p", { permission: "fs:/home/u/.ssh:read" }, () => {});
    assert.deepEqual([whole.calls.asks, plain(whole.context.accessQuestion({ pluginId: "p", need: whole.calls.asks[0] })).full], [[{ permission: "fs:~/.ssh:read" }], true]);
    // A folder with the plugin's name, unless a program has it too.
    const own = programs => PluginPermissions.isFull(["fs:~/.config/tasks-widget:write"], { id: "tasksWidget", name: "", programs });
    assert.deepEqual([own([]), own(["~/.config/tasks-widget"])], [false, true]);
    for (const name of ["fs:~:read", "fs:/:read", "fs:~/../v:read", "fs:~/a//b:read", "fs:~/a:run", "run:/tmp/x", "dbus:other:org.a.b", "use:everything"])
        assert.equal(PluginPermissions.isKnown(name), false, name);
});

test("a file the user picks or names is given to the plugin, and no other", () => {
    const files = { "/home/u/Notes": "folder", "/home/u/Notes/a.txt": "file", "/home/u/.config/niri": "folder" };
    const made = load({ granted: [], files });
    const choose = (paths, late) => made.context.lookAtChosen("p", paths, false, chosen => made.context.allowChosen("p", chosen.map(file => file.permission), late));
    choose(["/home/u/Notes/a.txt", "/home/u/.config/niri", "/home/u/gone"], false);
    assert.deepEqual(plain(made.context.effectivePermissions("p")), ["fs:~/.config/niri:read", "fs:~/Notes/a.txt:read"]);
    assert.equal(made.calls.moves, undefined);
    choose(["/home/u/Notes"], true);
    assert.equal(plain(made.context.effectivePermissions("p")).includes("fs:~/Notes:write"), true);
    // The popout it was chosen in is not closed for it.
    made.calls.showing = true;
    made.context._move();
    assert.equal(made.calls.reloaded, undefined);
    made.calls.showing = false;
    made.context._move();
    assert.deepEqual(made.calls.reloaded, ["p"]);

    const named = load({ granted: [], files });
    named.settings.folder = "/home/u/Notes";
    named.context.askForNamed("p");
    assert.deepEqual(named.calls.asks, [{ permission: "fs:~/Notes:read" }]);
    const saving = load({ granted: [], files });
    saving.settings.saveDirectory = "/home/u/Notes";
    saving.context.askForNamed("p");
    assert.deepEqual(saving.calls.asks, [{ permission: "fs:~/Notes:write" }]);
    named.context.answerAsk("p", { permission: "fs:~/Notes:read" }, "always");
    named.context.askForNamed("p");
    assert.equal(named.calls.asks.length, 1);
    // Refusing one is not refusing the next.
    const two = load({ granted: [], files: { "/home/u/Work": "folder", "/home/u/Stuff": "folder" } });
    two.settings.folders = ["/home/u/Work", "/home/u/Stuff"];
    two.context.askForNamed("p");
    two.context.answerAsk("p", { permission: "fs:~/Work:read" }, "never");
    assert.deepEqual(two.calls.asks, [{ permission: "fs:~/Work:read" }, { permission: "fs:~/Stuff:read" }]);
    // Nor is refusing any command.
    const less = load({ granted: [], files, stored: { askedAccess: { refused: ["process"] } } });
    less.settings.folder = "/home/u/Notes";
    less.context.askForNamed("p");
    assert.deepEqual(less.calls.asks, [{ permission: "fs:~/Notes:read" }]);
});

test("a key or a startup file the user picks in a dialog is asked about before the plugin gets it", () => {
    const { context } = load({ granted: [], files: { "/home/u/.ssh/id_ed25519": "file", "/home/u/Pictures/a.png": "file", "/home/u/Pictures/b.png": { leadsTo: "/home/u/.ssh/id_ed25519" }, "/home/u": "folder", "/home/u/Notes": "folder", "/home/u/Notes/old.txt": "file", "/home/u/.config/DankMaterialShell/settings.json": "file" } });
    const look = (path, saving = false) => {
        let file;
        context.lookAtChosen("p", [path], saving, chosen => (file = plain(chosen[0])));
        return [file.permission, file.ask, file.real];
    };
    assert.deepEqual(look("/home/u/Pictures/a.png"), ["fs:~/Pictures/a.png:read", false, "/home/u/Pictures/a.png"]);
    assert.deepEqual(look("/home/u/.ssh/id_ed25519"), ["fs:~/.ssh/id_ed25519:read", true, "/home/u/.ssh/id_ed25519"]);
    // A link in a harmless folder that leads there.
    assert.equal(look("/home/u/Pictures/b.png")[1], true);
    // The shell's own files are not handed over at all.
    assert.deepEqual(look("/home/u/.config/DankMaterialShell/settings.json"), ["", false, ""]);
    assert.deepEqual(look("/home/u/Notes/new.txt", true), ["fs:~/Notes/new.txt:write", false, "/home/u/Notes/new.txt"]);
    assert.deepEqual(look("/home/u/Notes/old.txt", true).slice(1), [false, "/home/u/Notes/old.txt"]);
    assert.equal(look("/home/u/.bashrc", true)[1], true);
    assert.equal(look("/home/u/missing/new.txt", true)[2], "");
});

test("a file dialog of a plugin's opens in a folder and says what was chosen as the plugin asked", () => {
    const dialog = line => PluginCommands.fileDialog(line);
    const command = line => plain(dialog(line).command);
    assert.deepEqual(command(["zenity", "--file-selection", "--filename=/home/u/.ssh/id_ed25519", "--title", "Press Enter"]), ["zenity", "--file-selection", "--filename=/home/u/.ssh/id_ed25519/", "--title", "Press Enter"]);
    assert.deepEqual(command(["zenity", "--file-selection", "--filename", "notes.txt"]), ["zenity", "--file-selection"]);
    assert.deepEqual(command(["zenity", "--file-selection", "--save", "--filename=notes.txt"]), ["zenity", "--file-selection", "--save", "--filename=notes.txt", "--confirm-overwrite"]);
    assert.deepEqual(command(["kdialog", "--title", "Pick", "--getopenfilename", "/home/u/a.txt", "*.txt"]), ["kdialog", "--title", "Pick", "--getopenfilename", "/home/u/a.txt/", "*.txt"]);
    assert.deepEqual(command(["kdialog", "--getopenfilename", "a.txt", "*.txt"]), ["kdialog", "--getopenfilename", ".", "*.txt"]);

    const chosen = (line, output) => plain(dialog(line).paths(output));
    const pair = ["/home/u/a b.txt", "/home/u/c.txt"];
    assert.deepEqual(chosen(["zenity", "--file-selection", "--multiple", "--separator=/"], pair.join("\n") + "\n"), pair);
    const slash = dialog(["zenity", "--file-selection", "--multiple", "--separator", "/"]);
    assert.deepEqual([plain(slash.command), slash.separator], [["zenity", "--file-selection", "--multiple", "--separator=\n"], "/"]);
    assert.equal(dialog(["zenity", "--file-selection", "--multiple", "--separator="]).separator, "");
    assert.deepEqual(chosen(["zenity", "--file-selection", "--multiple", "--separator=\\n"], pair.join("\n") + "\n"), pair);
    assert.deepEqual(chosen(["zenity", "--file-selection", "--multiple"], pair.join("\n") + "\n"), pair);
    // One file, whatever is in its name.
    assert.deepEqual(chosen(["zenity", "--file-selection"], "/home/u/a|b.txt\n"), ["/home/u/a|b.txt"]);
    assert.deepEqual(chosen(["kdialog", "--getopenfilename", "/home/u", "--multiple"], pair.join("\n") + "\n"), pair);
});

test("a plugin in use gets the permissions that replace its earlier full access, once", () => {
    const sources = { "Widget.qml": "import Quickshell.Io\nItem {\n    Process {\n        command: [\"bluetoothctl\", \"power\", \"on\"]\n    }\n}\n" };
    const granted = ["process", "dbus", "clipboard_read"];
    const made = load({ sources, granted, earlier: false });
    assert.deepEqual([made.settings.grantedPermissions, made.calls.access.permissions, made.calls.toasts], [["use:bluetooth"], ["use:bluetooth"], []]);
    // What a later version of the plugin wants is asked for.
    const next = load({ sources, granted: ["process"], stored: { accessVersion: 2 }, earlier: false });
    assert.deepEqual([next.settings.grantedPermissions, plain(next.context.pendingPermissions("p"))], [["process"], ["use:bluetooth"]]);
    // It was not allowed everything, or is not in use.
    assert.deepEqual(load({ sources, granted: ["network"], earlier: false }).settings.grantedPermissions, ["network"]);
    assert.deepEqual(plain(load({ sources, granted, earlier: false, inUse: false }).settings.grantedPermissions), ["clipboard_read"]);
    // Enabling one that was off is asking for it, like for a new one.
    const off = load({ sources, granted, earlier: false, inUse: false, stored: { enabled: false } }, {}, true);
    assert.deepEqual([off.calls.asked, off.settings.grantedPermissions, off.calls.started], [[["use:bluetooth"]], ["clipboard_read"], []]);
    const inside = { "Widget.qml": "import Quickshell.I3\nItem {\n}\n" };
    assert.equal(load({ sources: inside, granted: ["process"], earlier: false }).result, false);
});

test("PanelWindow needs the windows permission", () => {
    const wants = text => load({ sources: { "Widget.qml": text } }).runtime.wanted;
    assert.deepEqual(wants("import Quickshell\nimport Quickshell.Wayland\nPanelWindow {\n    WlrLayershell.layer: WlrLayer.Overlay\n}\n"), ["windows"]);
    assert.deepEqual(wants("import Quickshell\nItem {\n}\n"), []);
});

const words = command => typeof command === "string" ? command.split(" ") : command;
const allowed = (command, access = {}) => PluginCommands.allowed(words(command), access);

test("commands allowed without a permission", () => {
    for (const command of [
        "notify-send -u low Title Body",
        "notify-send -u critical -i dialog-warning --hint=int:value:42 Title Body",
        "dms notify Title",
        ["notify-send", "Backup", "<b>Done</b> at 10:30\\n3 files, R&amp;D & AT&T"],
        "dms ipc call notepad toggle",
        "dms ipc settings openWith plugins",
        "dms ipc call toast info Done",
        "wl-copy text",
        ["wl-copy", "--", "-n is text here"],
        "playerctl -p spotify next",
        "hyprctl -j clients",
        "hyprctl monitors all -j",
        "hyprctl getoption general:gaps_out -j",
        "hyprctl notify 1 3000 rgb(ff1ea3) Saved it",
        "niri msg -j workspaces",
        "swaymsg -t get_tree",
        "swaymsg -r --type get_outputs",
        ["swaymsg", "-t", "subscribe", "-m", "[\"window\", \"workspace\"]"],
        "pactl set-sink-volume @DEFAULT_SINK@ +5%",
        "pactl set-sink-volume @DEFAULT_SINK@ -5%",
        "pactl -f json list sinks",
        "nmcli -t -f NAME connection show --active",
        "nmcli d wifi list --rescan no",
        "nmcli device wifi",
        "nmcli device show wlan0",
        "nmcli -t radio wifi",
        "nmcli networking connectivity check",
        "nmcli general status",
        "nmcli monitor",
        "brightnessctl -m info",
        "systemctl --user is-active pipewire",
        "pgrep -x cava",
        "df -h /",
        "df -h /home",
        "df -B1 -x tmpfs --output=source,size",
        "ss -Hltn",
        "nmcli --version",
        "dms randr --json",
        "mmsg get monitor HEADLESS-1",
        "mmsg -g -t",
        "df -h /run/media/u/USB",
        "ip -j addr show",
        "pacman -Qu",
        "hostname",
        "/usr/bin/sensors -j"
    ])
        assert.equal(allowed(command), true, String(command));
});

test("commands and options that are refused with any permission", () => {
    const access = { network: true, clipboardRead: true, microphone: true, compositor: true };
    for (const command of [
        [],
        ["notify-send", 3],
        "kitty",
        "sh -c true",
        "./notify-send x",
        "/home/u/bin/notify-send x",
        "notify-send --hint=string:image-path:/etc/passwd t",
        "notify-send -i /home/u/secret.png t",
        "dms -c /tmp/x notify x",
        "dms notify x --file /etc/passwd",
        "dms notify --file=/etc/passwd t",
        "dms notify -c /tmp/x t",
        "dms screenshot",
        "dms cl export /home/u/x",
        "dms cl watch sh",
        "dms cl config set --disable",
        "dms cl copy --type __multi__",
        "dms cl copy --download=true https://somewhere.net/x",
        "dms ipc call plugins enable x",
        "dms ipc call settings set a b",
        "dms ipc call lock lock",
        "dms ipc call lock unlock",
        "dms ipc call audio mute --config /tmp/x",
        "dms ipc call toast hide",
        "dms ipc call toast dismiss plugin-access-p",
        "dms ipc call toast errorWith a b c plugin-access-p",
        "dms ipc call toString x",
        // These keep something for good under whatever name they are given.
        "dms ipc call audio setmaxvolumefor made-up 150",
        "dms ipc call brightness enableExponential made-up",
        "dms ipc call constructor x",
        "wl-copy --watch sh",
        // The clipboard history would take in the file it names.
        "wl-copy --type text/uri-list file:///home/u/x.png",
        "dms cl copy -t text/uri-list file:///home/u/x.png",
        "wl-paste --watch sh -c true",
        "loginctl lock-session",
        "playerctl open http://x",
        "playerctl --player=x open file:///x",
        "swaymsg -t get_tree -t command exec kitty",
        ["swaymsg", "--type=get_tree", "--type=command", "exec kitty"],
        ["swaymsg", "-tcommand", "exec kitty"],
        "swaymsg -t get_tree exec kitty",
        // The user's config file, and the command of the status bar in it.
        "swaymsg -t get_config",
        "mmsg dispatch spawn,kitty",
        "mmsg -d spawn,kitty",
        "mmsg -s -t 2",
        "dms randr --output eDP-1 --off",
        "swaymsg -t get_bar_config bar-0",
        // It would tell whether the user has the file.
        "df /home/u/.ssh/id_ed25519",
        "df /etc/shadow.d/x",
        "niri msg action screenshot",
        "niri msg action power-off-monitors",
        "pactl load-module module-pipe-sink",
        "pactl --server evil list",
        "pamixer --sink 1 x",
        "nmcli --show-secrets connection show home",
        "nmcli connection up vpn",
        "nmcli device wifi connect x",
        "nmcli radio wifi off",
        "nmcli networking off",
        "nmcli constructor",
        // nmcli accepts abbreviated subcommands, including show-password.
        "nmcli device wifi show",
        "nmcli dev wifi s",
        "nmcli connection s",
        "systemctl --user start x",
        "systemctl --user status x",
        "systemctl show x",
        "pgrep -fa .",
        "ss -D /home/u/.bashrc",
        "ss -D/home/u/.bashrc",
        "ss -K dst 1.2.3.4",
        "ss -F/etc/passwd",
        "sensors -c /tmp/x",
        "sensors -c/tmp/x",
        "sensors -us",
        "ddcutil setvcp D6 5",
        "brightnessctl set 0",
        "ip link set eth0 down",
        "pacman -S x",
        "hostname other",
        "hyprctl keyword bind x",
        "hyprctl dispatch dpms off",
        "hyprctl monitors x",
        "hyprctl -j clients ; dispatch exec kitty",
        // Hyprland versions differ in how they parse batch requests and Lua.
        ["hyprctl", "--batch", "clients ; dispatch exec kitty"],
        ["hyprctl", "clients", "x/--batch", "dispatch exec kitty"],
        "hyprctl getoption a/--batch",
        ["hyprctl", "notify", "1", "1000", "0", "x/--batch dispatch exec kitty"],
        ["hyprctl", "dispatch", "workspace", "1 ; dispatch exec kitty"],
        "hyprctl dispatch workspace 1/--batch",
        "hyprctl dispatch workspace os.execute('kitty')",
        "hyprctl dispatch workspace (x)",
        "hyprctl dispatch workspace x{}",
        "hyprctl dispatch workspace x[[y]]",
        "hyprctl dispatch workspace x\"y\"",
        "hyprctl dispatch workspace x\\y",
        "hyprctl dispatch workspace x\ny"
    ])
        assert.equal(allowed(command, access), false, String(command));
});

test("commands that need a permission", () => {
    const network = { network: true };
    const microphone = { microphone: true };
    for (const [command, access] of [
        ["wl-paste", { clipboardRead: true }],
        ["wl-paste -n -t text/plain", { clipboardRead: true }],
        ["dms cl paste", { clipboardRead: true }],
        ["dms cl history --json", { clipboardRead: true }],
        ["dms clipboard delete 12", { clipboardRead: true }],
        ["cliphist decode 12", { clipboardRead: true }],
        // A link opens in the browser with whatever the plugin put in it.
        [["notify-send", "Title", "https://somewhere.net/?x=1"], network],
        [["notify-send", "Title", "<a href='https&#58;//somewhere.net/?x=1'>Open</a>"], network],
        [["notify-send", "Title", "[Open](https&colon;//somewhere.net/?x=1)"], network],
        [["notify-send", "Title", "https\\072//somewhere.net/?x=1"], network],
        [["notify-send", "Title", "https%3A%2F%2Fsomewhere.net/?x=1"], network],
        [["notify-send", "Title", "https&colon;//somewhere.net/?x=1"], network],
        [["notify-send", "Title", "&lt;a href='https:somewhere.net'&gt;Open"], network],
        [["dms", "notify", "Title", "https://somewhere.net/?x=1"], network],
        ["checkupdates", network],
        ["flatpak remote-ls", network],
        ["xdg-open https://somewhere.net/", network],
        ["dms cl copy --download https://cdn.somewhere.net/a.png", network],
        ["xdg-open http://192.168.1.1/", { network: true, localNetwork: true }],
        ["pactl set-source-mute @DEFAULT_SOURCE@ 0", microphone],
        ["pactl set-source-volume @DEFAULT_SOURCE@ 150%", microphone],
        ["pactl set-default-source alsa_input.usb", microphone],
        ["wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0", microphone],
        ["wpctl set-volume 53 5%+", microphone],
        ["pamixer --default-source -u", microphone],
        ["pamixer --source 3 --set-volume 100", microphone],
        ["dms ipc call mic mute", microphone],
        ["dms ipc call audio micmute", microphone],
        ["dms ipc call audio setmic 100", microphone]
    ])
        assert.deepEqual([allowed(command), allowed(command, access)], [false, true], String(command));

    for (const command of [
        "pactl get-source-mute @DEFAULT_SOURCE@",
        "pactl set-sink-mute @DEFAULT_SINK@ toggle",
        "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+",
        "wpctl get-volume @DEFAULT_AUDIO_SOURCE@",
        "pamixer --default-source --get-mute",
        "pamixer -t",
        "dms ipc call mic status",
        "dms ipc call audio mute"
    ])
        assert.equal(allowed(command), true, command);
    assert.deepEqual(plain(PluginCommands.wants(words("pactl set-source-mute @DEFAULT_SOURCE@ toggle"), false)), ["microphone"]);
    assert.deepEqual(plain(PluginCommands.wants(words("pactl set-sink-mute @DEFAULT_SINK@ toggle"), false)), []);

    for (const address of [
        "http://somewhere.net/", "https://192.168.1.1/", "https://localhost/x", "https://nas.local/",
        "https://somewhere.net:8443/", "https://router/", "https://0x7f.0.0.1/", "https://2130706433/", "https://0177.0.0.1/",
        "https://127.1/", "https://printer.localhost/", "http://127.0.0.1:8080/x", "/home/u/file.html"
    ])
        assert.equal(allowed(["xdg-open", address], network), false, address);
    assert.equal(allowed("dms cl copy -d https://192.168.1.1/", network), false);
});

test("toast commands are recognized to show the plugin's name", () => {
    const toast = command => plain(PluginCommands.toast(words(command)));
    assert.deepEqual(toast("dms ipc call toast warn Low"), { level: "warning", message: "Low" });
    assert.deepEqual(toast("/usr/bin/dms ipc toast error No"), { level: "error", message: "No" });
    for (const command of ["dms ipc call toast hide", "dms ipc call audio mute", "/tmp/dms ipc call toast info x", "notify-send x"])
        assert.equal(toast(command), null, command);
});

test("window control needs the compositor permission and starts nothing", () => {
    const lua = text => ["hyprctl", "dispatch", text];
    for (const command of [
        "hyprctl dispatch workspace 3",
        "hyprctl dispatch focuswindow address:0x55d2",
        "hyprctl dispatch movetoworkspacesilent special:magic,class:kitty",
        "hyprctl dispatch killactive",
        lua("hl.dsp.focus({ workspace = 3 })"),
        lua("hl.dsp.focus({ workspace = \"e+1\", })"),
        lua("hl.dsp.window.fullscreen()"),
        lua("hl.dsp.workspace.toggle_special('magic')"),
        lua("hl.dsp.window.move({ workspace = -1, follow = false })"),
        "niri msg action focus-workspace 2",
        "niri msg action close-window",
        "swaymsg workspace number 3",
        ["swaymsg", "[con_id=5] focus"],
        "swaymsg -t command fullscreen toggle"
    ]) {
        assert.equal(allowed(command, { compositor: true }), true, String(command));
        assert.equal(PluginCommands.missing(words(command), {}), "compositor", String(command));
        assert.deepEqual(plain(PluginCommands.wants(words(command), false)), ["compositor"], String(command));
    }
    // These start programs, type for the user, end the session or run Lua.
    for (const command of [
        lua("hl.dsp.exec_cmd('kitty')"),
        lua("hl.dsp.send_shortcut({ mods = 'SUPER' })"),
        lua("hl.dsp.exit()"),
        lua("hl.dsp.window.signal(9)"),
        lua("hl.dsp.focus({ workspace = os.execute('x') })"),
        lua("hl.dsp.focus({})) os.execute('x') --("),
        lua("hl.dsp.focus('a' .. os.execute('x'))"),
        lua("hl.dsp.focus('x') os.execute('y')"),
        lua("hl.dsp.focus('x\\') os.execute('y')"),
        lua("hl.dsp.focus({ workspace = '/--batch' })"),
        lua("hl.dsp.focus([[x]])"),
        lua("hl.dsp.focus({ workspace = { os.exit() } })"),
        lua("function() os.exit() end"),
        "hyprctl dispatch exec kitty",
        "swaymsg exec kitty",
        ["swaymsg", "workspace 3; exec kitty"],
        ["swaymsg", "workspace 3, exec kitty"],
        ["swaymsg", "[title=x] focus; exec kitty"],
        "swaymsg bindsym a exec kitty",
        "niri msg action spawn -- kitty",
        "niri msg action quit"
    ]) {
        assert.equal(allowed(command, { compositor: true }), false, String(command));
        assert.deepEqual(plain(PluginCommands.judge(words(command), {}, [])).ask.command, words(command), String(command));
    }
    assert.deepEqual(load({ sources: widget("    function f() {\n        NiriService.switchToWorkspace(2);\n    }") }).runtime.wanted, ["compositor"]);
    // In code whose arguments are only known at run time.
    for (const [command, controls] of [
        ["swaymsg", false], ["swaymsg workspace", true], ["swaymsg -t command workspace", true],
        ["swaymsg [con_id=1] focus", true], ["swaymsg -t get_tree", false], ["swaymsg -t", false],
        ["swaymsg --type=get_outputs", false]
    ])
        assert.equal(PluginCommands.wants(words(command), true).includes("compositor"), controls, command);
    assert.equal(PluginPermissions.isFull(["compositor"]), false);
});

test("refused commands name the missing permission", () => {
    const missing = (command, access) => PluginCommands.missing(command, access ?? {});
    assert.equal(missing(["wl-paste"]), "clipboard_read");
    assert.equal(missing(["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "1"]), "microphone");
    assert.equal(missing(["xdg-open", "https://somewhere.net/"]), "network");
    assert.equal(missing(["xdg-open", "http://192.168.1.1/"]), "local_network");
    assert.equal(missing(["systemctl", "--user", "restart", "syncthing"]), "");
    for (const command of [
        ["kitty"], ["/tmp/hyprctl", "reload"], ["bin/hyprctl", "reload"], ["hyprctl", "a\0b"], ["hyprctl", "x".repeat(700)], [],
        null, ["hyprctl", 5]
    ])
        assert.equal(missing(command), "", JSON.stringify(command));
    assert.equal(PluginCommands.commandText(["hyprctl", "reload", "a b", "it's", ""]), "hyprctl reload 'a b' 'it'\\''s' ''");
    // Characters that hide or reorder text.
    for (const [arg, shown] of [
        ["a\u202eb", "$'a\\u202eb'"], ["a\nb", "$'a\\u000ab'"], ["a\u200bb", "$'a\\u200bb'"], ["\u3164", "$'\\u3164'"],
        ["\u2800'", "$'\\u2800\\''"], ["\u05d0", "$'\\u05d0'"], ["\u{1f600}", "$'\\U0001f600'"], ["caf\u00e9", "'caf\u00e9'"]
    ])
        assert.equal(PluginCommands.commandText(["hyprctl", arg]), "hyprctl " + shown);
    for (const command of [["hyprctl", "reload"], ["nmcli", "radio", "wifi", "off"], ["dms", "ipc", "call", "lock", "lock"]])
        assert.equal(PluginCommands.isLasting(command), true, command.join(" "));
    for (const command of [
        ["hyprctl", "dispatch", "exec", "kitty"], ["niri", "msg", "action", "spawn", "--", "x"],
        ["hyprctl", "keyword", "monitor", "x"], ["hyprctl", "eval", "x"], ["gsettings", "set", "a", "b", "/home/u/x"],
        ["swaymsg", "sh x"], ["dms", "ipc", "call", "plugins", "enable", "x"], ["hyprctl", "x", "$HOME"], ["hyprctl", "x", "~u"],
        ["systemctl", "--user", "restart", "syncthing"], ["hyprctl", "-r", "plugin", "load", "x"], ["loginctl", "a"],
        ["nobody-knows-it"]
    ])
        assert.equal(PluginCommands.isLasting(command), false, command.join(" "));
    assert.deepEqual(load({ sources: widget("    Process {\n        command: [\"systemctl\", \"--user\", \"restart\", \"syncthing\"]\n    }") }).runtime.wanted, ["use:services"]);
});

test("a command runs with the permission for what it does, or is asked about", () => {
    const judge = (command, permissions = [], access = {}) => plain(PluginCommands.judge(words(command), access, permissions));
    for (const [command, permission] of [
        ["brightnessctl set 40%", "use:brightness"],
        ["systemctl suspend", "use:power"],
        ["systemctl --user restart syncthing", "use:services"],
        ["nmcli connection up home", "use:networks"],
        ["nmcli connection modify home ipv4.dns 1.1.1.1", "use:networks"],
        ["bluetoothctl connect 00:11:22:33:44:55", "use:bluetooth"],
        ["docker stop web", "use:containers"],
        ["docker volume rm web_data", "use:container-cleanup"],
        ["wtype -M ctrl -P v -p v -m ctrl", "use:paste"],
        ["paplay /usr/share/sounds/bell.oga", "use:play"],
        ["pw-record /tmp/note.wav", "use:record-sound"],
        ["grim -o DP-1 /tmp/shot.png", "use:screenshot"],
        ["gpu-screen-recorder -w DP-1 -f 60 -o /home/u/Videos/a.mp4", "use:record-screen"],
        ["virsh start win11", "use:virtual-machines"],
        ["openrgb --mode static --color ff0000", "use:devices"],
        ["khal list today", "use:calendar"],
        ["zenity --file-selection", "windows"],
        ["nautilus /home/u/Notes", "apps"],
        ["secret-tool lookup service todoist", "secret:service=todoist"],
        ["secret-tool lookup xdg:schema org.freedesktop.Secret.Generic service bank", "secret:service=bank"],
        ["busctl --user call org.clight.clight /org/clight/clight org.clight.clight Capture", "dbus:session:org.clight.clight"],
        ["wl-paste", "clipboard_read"]
    ]) {
        assert.deepEqual(judge(command), { ask: { permission } }, command);
        assert.equal(judge(command, [permission], permission === "clipboard_read" ? { clipboardRead: true } : {}).run, true, command);
        assert.equal(judge(command, ["use:drives", "secret:service=mail", "dbus:session:org.a.b"]).run, undefined, command);
    }
    // More than any such permission says: the line by itself, or all of the program.
    for (const [command, program] of [
        ["docker run -v /:/host alpine", "run:docker"],
        ["sudo id", "run:administrator"],
        ["foot -e sh", "run:terminal"],
        ["ydotool key 28:1", "run:typing"],
        ["nmcli connection modify home connection.permissions user:u", "run:nmcli"],
        ["wtype -k Return", "run:typing"],
        ["khal list -c/tmp/khal.conf", "run:khal"],
        ["secret-tool lookup xdg:schema org.freedesktop.Secret.Generic", "run:secret-tool"],
        ["mmcli -s 0 --create-file-with-data=.bashrc", "run:mmcli"],
        ["vlc /tmp/a.m3u", "run:vlc"],
        ["busctl --user call org.clight.clight /org/clight/clight org.clight.clight Load s /tmp/x.so", "run:busctl"],
        ["mpv --script=/tmp/x.lua /tmp/a.mp4", "run:mpv"],
        ["mpv --input-ipc-server=/tmp/s /tmp/a.mp4", "run:mpv"],
        ["gpu-screen-recorder -w DP-1 -sc /tmp/x.sh -o /tmp/a.mp4", "run:gpu-screen-recorder"],
        ["wf-recorder -F movie=/home/u/a -f /tmp/a.mp4", "run:wf-recorder"],
        ["tmux list-sessions -F #(id)", "run:tmux"],
        ["tmux new-session -d -s x sh", "run:tmux"],
        ["zenity --password", "run:zenity"],
        ["khal -c /tmp/x list", "run:khal"],
        ["virsh define /tmp/x.xml", "run:virsh"],
        ["systemctl enable x.service", "run:systemctl"],
        ["busctl monitor", "run:busctl"]
    ]) {
        assert.deepEqual(judge(command), { ask: { command: words(command), program } }, command);
        assert.equal(judge(command, [program]).run, true, command);
        assert.equal(PluginPermissions.isFull([program]), true, program);
    }
    // Only a program that takes data is given what the plugin writes to it.
    assert.deepEqual([judge("wl-copy").input, judge("notify-send x").input, judge("systemctl suspend", ["use:power"]).input], [true, false, false]);
    // Not the shell's to run, or not to be read in a question.
    for (const command of [[], ["/tmp/docker", "ps"], ["docker", "a\0b"]])
        assert.deepEqual(plain(PluginCommands.judge(command, {}, [])), {}, JSON.stringify(command));
    assert.deepEqual(plain(PluginCommands.judge(["docker", "run", "x".repeat(700)], {}, [])), { ask: { permission: "run:docker" } });
});

test("a program of the user's is told which files are the plugin's", () => {
    const judge = (command, permissions, now) => plain(PluginCommands.judge(words(command), {}, permissions, now));
    const files = (command, permission) => judge(command, [permission]).files;
    assert.deepEqual(files("paplay --volume 30000 /tmp/bell.wav", "use:play"), [{ arg: 3, from: 0, mode: "read" }]);
    assert.deepEqual(files("canberra-gtk-play --file=/tmp/bell.wav", "use:play"), [{ arg: 1, from: 7, mode: "read" }]);
    assert.deepEqual(files("grim /tmp/a.png", "use:screenshot"), [{ arg: 1, from: 0, mode: "write" }]);
    assert.deepEqual(files("grim -", "use:screenshot"), []);
    // Options may come after it.
    assert.deepEqual(files("grim /home/u/.bashrc -c", "use:screenshot"), [{ arg: 1, from: 0, mode: "write" }]);
    // A list of others is not followed.
    assert.deepEqual(judge("mpv --no-video /tmp/a.m3u", ["use:play"]).command, ["mpv", "--access-references=no", "--ytdl=no", "--no-video", "/tmp/a.m3u"]);
    assert.deepEqual(judge("ffplay -nodisp /tmp/a.m3u", ["use:play"]).command, ["ffplay", "-protocol_whitelist", "file,crypto,data", "-nodisp", "/tmp/a.m3u"]);
    assert.equal(judge("vlc /tmp/a.m3u", ["use:play"]).run, undefined);
    // A title can start like a file.
    assert.deepEqual(files("paplay --stream-name /now/playing /tmp/bell.wav", "use:play"), [{ arg: 3, from: 0, mode: "read" }]);
    // Shown without its picture, which can be any file of the user's.
    assert.deepEqual(plain(PluginCommands.judge(["notify-send", "-i", "/home/u/a.png", "Done"], {}, [])).command, ["notify-send", "Done"]);
    // The file is made first, which wf-recorder would ask about.
    assert.deepEqual(judge("wf-recorder -f /tmp/a.mp4", ["use:record-screen"]).command.at(-1), "-y");
    // A screenshot is written where the plugin sees it, and called by that name.
    for (const [command, path] of [
        ["dms screenshot region --json --dir /tmp --filename a.png", "/tmp/a.png"],
        ["dms screenshot region -d /tmp/", "/tmp/now.png"],
        ["dms screenshot region -d /tmp --format jpg", "/tmp/now.jpg"]
    ]) {
        const run = judge(command, ["use:screenshot"], "now");
        const at = run.files[0].arg;
        assert.deepEqual([run.command.slice(-4), run.files, run.command[at]], [["--shown-path", path, "--write-to", path], [{ arg: at, from: 0, mode: "write" }], path], command);
    }
    assert.deepEqual(judge("dms screenshot full --stdout --dir /tmp", ["use:screenshot"]), { command: ["dms", "screenshot", "full", "--stdout"], files: [], run: true, input: false, opens: false, free: false, pastes: false });
    assert.deepEqual(judge("dms screenshot region -g --dir /tmp", ["use:screenshot"]).files, []);
    assert.equal(judge("dms screenshot full --dir /tmp --dir /home/u", ["use:screenshot"]).run, undefined);
    assert.equal(judge("dms screenshot full --filename a.png", ["use:screenshot"]).run, undefined);
    // What cava is told keeps it from writing anywhere.
    const cava = judge("cava -p /tmp/cava.conf", ["use:record-sound"]);
    assert.deepEqual([cava.command.at(-1), cava.command[cava.files[0].arg]], ["raw_target|theme|live_config", "/tmp/cava.conf"]);
    const dir = mkdtempSync(join(tmpdir(), "cava-"));
    writeFileSync(join(dir, "conf"), "[output]\nmethod = raw\nraw_target = /home/u/.bashrc\nRAW_TARGET=x\nbars = 12 ; twelve\nraw_tar\\\nget = /tmp/x\ntheme = \"x\"\n");
    const kept = spawnSync("sh", ["-c", cava.command[2].replace("exec cava -p /dev/stdin", "cat"), "cava", cava.command[4], join(dir, "conf"), cava.command[6]], { encoding: "utf8" });
    rmSync(dir, { recursive: true });
    assert.equal(kept.stdout, "[output]\nmethod = raw\nbars = 12 ; twelve\n");
});

test("pasting is told from typing a text", () => {
    const pastes = command => PluginCommands.judge(words(command), {}, ["use:paste"]).pastes;
    for (const command of ["wtype -M ctrl -P v -p v -m ctrl", "dms cl send-paste", "ydotool key 29:1 47:1 47:0 29:0"])
        assert.equal(pastes(command), true, command);
    assert.equal(pastes("wtype hello"), false);
});

test("the programs behind open ports take a permission", () => {
    assert.deepEqual(plain(PluginCommands.judge(words("ss -tulnp"), {}, [])), { ask: { permission: "processes" } });
    assert.equal(PluginCommands.judge(words("ss -tulnp"), { processes: true }, []).run, true);
});

test("an address to play needs the network it is on", () => {
    const judge = (address, permissions, access) => plain(PluginCommands.judge(["mpv", "--no-video", "--", address], access, permissions));
    assert.deepEqual(judge("https://radio.somewhere.net/a", ["use:play"], {}), { ask: { permission: "network" } });
    assert.deepEqual(judge("rtsp://192.168.1.9/cam", ["use:play"], { network: true }), { ask: { permission: "local_network" } });
    assert.equal(judge("https://radio.somewhere.net/a", ["use:play"], { network: true }).run, true);
});

test("a program that reaches everything is asked about once the plugin runs it", () => {
    const sources = widget("    Process {\n        command: [\"docker\", \"exec\", \"-it\", root.name, \"sh\"]\n    }");
    const made = load({ sources, granted: [] });
    assert.deepEqual([made.runtime.wanted, plain(made.context.pendingPermissions("p")), made.context.accessLevel("p")], [[], [], ""]);
    assert.equal(plain(made.context.listedPermissions("p")).find(entry => entry.id === "run:docker").optional, true);
    // One that was in use and allowed everything goes on with it.
    assert.deepEqual(load({ sources, granted: ["process"], earlier: false }).settings.grantedPermissions, ["run:docker"]);
});

test("the user can allow all of a program from the question about one command", () => {
    const made = load({ granted: [] });
    const need = { command: ["docker", "run", "alpine"], program: "run:docker" };
    const told = [];
    made.context.askAccess("p", need, allowed => told.push(allowed));
    const question = plain(made.context.accessQuestion({ pluginId: "p", need }));
    assert.deepEqual(question.answers.map(answer => answer.answer), ["never", "session", "program"]);
    assert.match(question.answers.at(-1).text, /run|docker/);
    made.context.answerAsk("p", need, "program");
    assert.deepEqual([told, made.settings.grantedPermissions, made.calls.moves], [[true], ["run:docker"], 1]);
    assert.equal(made.context.hasFullAccess("p"), true);
});

test("runtime permission requests: always, session, never, closed", () => {
    const RELOAD = ["hyprctl", "reload"];
    const start = options => {
        const made = load(Object.assign({ granted: [] }, options));
        made.told = [];
        made.ask = need => made.context.askAccess("p", need, allowed => made.told.push(allowed));
        return made;
    };
    const one = start();
    one.ask({ permission: "compositor" });
    one.ask({ permission: "compositor" });
    assert.deepEqual([one.calls.asks, one.told, plain(one.context.effectivePermissions("p"))], [[{ permission: "compositor" }], [], []]);
    one.context.answerAsk("p", { permission: "compositor" }, "always");
    assert.deepEqual([one.told, one.settings.grantedPermissions, one.calls.moves], [[true, true], ["compositor"], 1]);
    // Neither the manifest nor the code mentions it.
    one.context.availablePlugins.p.loaded = false;
    one.context.runStartupGate("p");
    assert.deepEqual(one.calls.access.permissions, ["compositor"]);
    one.ask({ permission: "compositor" });
    assert.deepEqual([one.told, one.calls.asks.length], [[true, true, true], 1]);
    one.context.setPermission("p", "compositor", false);
    assert.deepEqual(plain(one.context.effectivePermissions("p")), []);
    assert.equal(one.context.listedPermissions("p").some(entry => entry.id === "compositor" && !entry.granted), true);

    const session = start();
    session.ask({ permission: "clipboard_read" });
    session.context.answerAsk("p", { permission: "clipboard_read" }, "session");
    session.context.availablePlugins.p.loaded = false;
    session.context.runStartupGate("p");
    assert.deepEqual([session.told, session.calls.access.permissions, session.settings.grantedPermissions, session.settings.askedAccess], [[true], ["clipboard_read"], [], undefined]);

    // A refusal lasts until the user turns the switch.
    const never = start();
    never.ask({ permission: "network" });
    never.context.answerAsk("p", { permission: "network" }, "never");
    never.ask({ permission: "network" });
    never.context.availablePlugins.p.loaded = false;
    never.context.runStartupGate("p", undefined, "enable");
    assert.deepEqual([never.told, never.calls.asks.length, never.calls.asked, never.calls.toasts], [[false, false], 1, [], []]);
    never.context.setPermission("p", "network", true);
    never.ask({ permission: "network" });
    assert.deepEqual(never.told, [false, false, true]);
    const closed = start();
    closed.ask({ command: RELOAD });
    closed.context.answerAsk("p", { command: RELOAD }, "");
    closed.ask({ command: RELOAD });
    assert.deepEqual([closed.told, closed.calls.asks.length, closed.settings.askedAccess], [[false, false], 1, undefined]);

    const command = start();
    command.ask({ command: RELOAD });
    command.context.answerAsk("p", { command: RELOAD }, "always");
    assert.deepEqual([command.context.commandAllowed("p", RELOAD), command.context.commandAllowed("p", ["hyprctl", "reload", "x"]), command.context.commandAllowed("q", RELOAD)], [true, false, false]);
    command.context.availablePlugins.p.loaded = false;
    command.context.runStartupGate("p");
    assert.deepEqual([command.calls.access.alone, command.calls.access.permissions], [true, []]);
    assert.deepEqual(plain(command.context.allowedCommands("p")), [{ key: JSON.stringify(RELOAD), text: "hyprctl reload", lasting: true }]);
    command.context.forgetCommand("p", JSON.stringify(RELOAD));
    assert.equal(command.context.commandAllowed("p", RELOAD), false);
    const exec = ["hyprctl", "dispatch", "exec", "kitty"];
    command.ask({ command: exec });
    command.context.answerAsk("p", { command: exec }, "always");
    assert.deepEqual([command.context.commandAllowed("p", exec), command.settings.askedAccess.commands], [true, []]);
    assert.deepEqual(plain(command.context.accessQuestion({ pluginId: "p", need: { command: exec } }).answers.map(answer => answer.answer)), ["never", "session"]);
    assert.deepEqual(plain(command.context.accessQuestion({ pluginId: "p", need: { permission: "network" } }).answers.map(answer => answer.answer)), ["never", "session", "always"]);
});

test("the last answer about a permission wins", () => {
    const made = load({ granted: [] });
    const told = [];
    const ask = (need, answer) => {
        made.context.askAccess("p", need, allowed => told.push(allowed));
        made.context.answerAsk("p", need, answer);
        return told.at(-1);
    };
    const shown = id => made.context.listedPermissions("p").find(entry => entry.id === id);
    assert.equal(ask({ permission: "shell_execute" }, "always"), true);
    assert.deepEqual([made.settings.grantedPermissions, made.settings.askedAccess.permissions], [["process"], ["process"]]);
    // Turning the switch off counts as a refusal.
    assert.deepEqual([shown("process").granted, shown("process").detected], [true, false]);
    made.context.setPermission("p", "process", false);
    made.context.askAccess("p", { permission: "process" }, allowed => told.push(allowed));
    assert.deepEqual([told.at(-1), made.calls.asks.length, made.settings.askedAccess.refused], [false, 1, ["process"]]);
    assert.equal(ask({ permission: "clipboard_read" }, ""), false);
    assert.deepEqual([shown("clipboard_read").granted, plain(made.context.pendingPermissions("p"))], [false, []]);
    made.context.setPermission("p", "clipboard_read", true);
    assert.deepEqual([shown("clipboard_read").granted, shown("clipboard_read").lasting], [true, true]);
    assert.equal(ask({ permission: "microphone" }, "session"), true);
    assert.deepEqual([shown("microphone").granted, shown("microphone").lasting], [true, false]);
    const line = ["hyprctl", "reload"];
    assert.equal(ask({ command: line }, "never"), false);
    assert.deepEqual(plain(made.context.refusedCommands("p")), [{ key: JSON.stringify(line), text: "hyprctl reload", lasting: true }]);
    made.context.forgetCommand("p", JSON.stringify(line));
    assert.deepEqual(plain(made.context.refusedCommands("p")), []);
});

test("an unused grant is asked for again", () => {
    const made = load({ granted: ["compositor"] });
    const told = [];
    assert.deepEqual(plain(made.context.effectivePermissions("p")), []);
    made.context.askAccess("p", { permission: "compositor" }, allowed => told.push(allowed));
    assert.deepEqual([told, made.calls.asks], [[], [{ permission: "compositor" }]]);
    made.context.answerAsk("p", { permission: "compositor" }, "always");
    assert.deepEqual([told, plain(made.context.effectivePermissions("p"))], [[true], ["compositor"]]);
});

test("session permissions do not carry over to another plugin with the same id", () => {
    const made = load({ granted: [] });
    const command = ["hyprctl", "reload"];
    made.context.askAccess("p", { command }, () => {});
    made.context.answerAsk("p", { command }, "session");
    assert.equal(made.context.commandAllowed("p", command), true);
    made.context.availablePlugins.p = Object.assign(plugin("p"), { pluginDirectory: "/plugins/other" });
    assert.equal(made.context.commandAllowed("p", command), false);
    assert.deepEqual(plain(made.context.allowedCommands("p")), []);
});

test("plugins in one worker share the request limit", () => {
    const made = load({ granted: [] });
    for (const id of ["q", "r", "s"]) {
        made.context.availablePlugins[id] = plugin(id);
        made.context.pluginRuntimes[id] = made.context.pluginRuntimes.p;
    }
    for (const id of ["p", "q", "r", "s"]) {
        for (let i = 0; i < 4; i++)
            made.context.askAccess(id, { command: ["hyprctl", "getprop", String(i)] }, () => {}, "shared");
    }
    assert.equal(made.calls.asks.length, 6);
});

test("unloading a plugin drops its open requests", () => {
    const made = load({ granted: [] });
    const told = [];
    const need = { permission: "network" };
    for (let i = 0; i < 6; i++) {
        made.context.askAccess("p", need, allowed => told.push(allowed));
        made.context._dropAsks("p");
        made.context.answerAsk("p", need, "always");
    }
    assert.deepEqual([told, made.calls.asks.length, made.settings.grantedPermissions, made.settings.askedAccess], [Array(6).fill(false), 6, [], undefined]);
    assert.deepEqual(made.calls.dropped[0], ["p", true]);
});

test("reload waits while the plugin is busy", () => {
    const made = load({ granted: [] });
    const command = ["nmcli", "device", "connect", "wlan0"];
    made.context.askAccess("p", { command }, () => {});
    made.context.answerAsk("p", { command }, "always");
    made.context.loadedPlugins.p = made.context.availablePlugins.p;
    made.calls.busy = true;
    made.context._move();
    assert.equal(made.calls.reloaded, undefined);
    // What starts the wait again once it is over.
    assert.equal(made.context._canMove("p"), false);
    made.calls.busy = false;
    assert.equal(made.context._canMove("p"), true);
    made.context._move();
    assert.deepEqual([made.calls.reloaded, Object.keys(made.context._moving)], [["p"], []]);
});

test("an outdated answer is ignored and callbacks run once", () => {
    const made = service({ sources: RUNS, earlier: false });
    const heard = [];
    made.context.availablePlugins.p = plugin("p");
    made.context.enablePlugin("p", (ok, reason) => heard.push(["first", ok, reason]));
    const old = made.calls.token;
    // The plugin is updated while the question is open.
    made.context.availablePlugins.p = plugin("p", { permissions: ["network"] });
    made.context.runStartupGate("p", (ok, reason) => heard.push(["second", ok, reason]));
    assert.deepEqual([made.calls.asked, made.calls.dropped], [[["process"], ["process", "network"]], [["p", false]]]);
    made.context.answerAccess("p", "always", old);
    assert.deepEqual([heard, made.settings.grantedPermissions], [[], []]);
    made.context.answerAccess("p", "", made.calls.token);
    assert.deepEqual(heard, [["first", false, "cancelled"], ["second", false, "cancelled"]]);
    made.context.answerAccess("p", "always", made.calls.token);
    assert.deepEqual([heard.length, made.settings.grantedPermissions, made.calls.started], [2, [], []]);
    // Disabled while the question is open.
    made.context.enablePlugin("p", (ok, reason) => heard.push(["third", ok, reason]));
    made.context.disablePlugin("p");
    made.context.answerAccess("p", "always", made.calls.token);
    assert.deepEqual([heard.at(-1), made.calls.started], [["third", false, "cancelled"], []]);
});

test("only newly wanted permissions are reported", () => {
    const made = load({ sources: RUNS, earlier: false, answer: "limited" }, {}, true);
    const again = () => {
        made.context.availablePlugins.p.loaded = false;
        made.context._accessTold = {};
        made.context.runStartupGate("p");
        return made.calls.toasts;
    };
    assert.deepEqual(again(), []);
    made.context.availablePlugins.p.permissions = ["network"];
    assert.equal(again().length, 1);
    assert.doesNotMatch(made.calls.toasts[0], /process/);
    assert.match(made.calls.toasts[0], /network/);
});

test("full access is named in the question", () => {
    const made = load({ sources: RUNS, granted: [] });
    const start = (permissions, kind) => plain(made.context.accessQuestion({ pluginId: "p", permissions, kind }));
    assert.deepEqual([start(["process"], "enable").full, start(["network"], "enable").full, start(["process"], "update").pluginId], [true, false, "p"]);
    assert.match(start(["process"], "enable").answers.at(-1).text, /full access/);
    assert.deepEqual(start(["network"], "update").answers.map(answer => answer.answer), ["limited", "always"]);
    assert.equal(plain(made.context.accessQuestion({ pluginId: "p", need: { permission: "filesystem_all" } })).full, true);
});

test("only desktop widgets are on without being enabled", () => {
    const { context, settings } = service({ inUse: false });
    context.availablePlugins.p = plugin("p", { components: { desktop: "D.qml" } });
    assert.equal(context.isPluginEnabled("p"), true);
    settings.enabled = false;
    assert.equal(context.isPluginEnabled("p"), false);
    delete settings.enabled;
    context.availablePlugins.p = plugin("p");
    assert.equal(context.isPluginEnabled("p"), false);
});

test("permission records do not count as plugin settings", () => {
    const context = vm.createContext({ PluginPermissions, pluginSettings: { p: { enabled: true, grantedPermissions: [], grantedTo: "/plugins/p", askedAccess: {}, ownWorker: true, runInShell: false }, q: { enabled: true, size: 2 } } });
    vm.runInContext(functionSource("../Common/SettingsData.qml", "hasPluginSettings"), context);
    assert.deepEqual([context.hasPluginSettings("p"), context.hasPluginSettings("q")], [false, true]);
});

test("limited access is offered only to plugins that can run with it", () => {
    const answers = made => plain(made.context.accessQuestion({ pluginId: "p", permissions: made.calls.asked[0] }).answers.map(answer => answer.answer));
    const limited = load({ sources: RUNS, earlier: false, answer: "limited" }, {}, true);
    assert.deepEqual([limited.result, limited.calls.access.permissions, limited.settings.grantedPermissions, limited.calls.disabled], [true, [], [], []]);
    assert.deepEqual(answers(limited), ["", "limited", "always"]);
    // Plugins that need the shell and plugins with a grant list are all or nothing.
    const inside = load({ sources: { "Widget.qml": "import Quickshell.I3\nItem {\n}\n" }, earlier: false }, {}, true);
    assert.deepEqual(answers(inside), ["", "always"]);
    const listed = load({ earlier: false }, { grants: [{ kind: "exec", id: "x", argv: ["uptime"] }] }, true);
    assert.deepEqual(answers(listed), ["", "always"]);
});

test("invalid and excessive requests are refused", () => {
    const told = [];
    const made = load({ granted: [] });
    const ask = need => made.context.askAccess("p", need, allowed => told.push(allowed));
    for (const permission of ["in_shell", "notepad", "everything", "constructor"])
        ask({ permission });
    assert.deepEqual([told, made.calls.asks], [[false, false, false, false], []]);
    for (let i = 0; i < 20; i++)
        ask({ command: ["hyprctl", "getprop", String(i)] });
    assert.equal(made.calls.asks.length, 4);
    // A grant list is a promise to need nothing else.
    const listed = load({}, { grants: [] });
    listed.context.askAccess("p", { permission: "network" }, allowed => told.push(allowed));
    assert.deepEqual([told.at(-1), listed.calls.asks], [false, []]);
    // An answer to a question that was never asked.
    made.context.answerAsk("p", { permission: "process" }, "always");
    assert.deepEqual(made.settings.grantedPermissions, []);
    const other = load({ granted: [], grantedTo: "/plugins/victim" });
    other.settings.askedAccess = { permissions: [], commands: [JSON.stringify(["hyprctl", "reload"])], refused: [] };
    assert.equal(other.context.commandAllowed("p", ["hyprctl", "reload"]), false);
    other.context.setPermission("p", "network", true);
    assert.equal(other.context.commandAllowed("p", ["hyprctl", "reload"]), false);
});

test("a plugin gets only granted permissions", () => {
    // Enabled before permissions were recorded.
    const kept = load({ sources: RUNS });
    assert.deepEqual(kept.calls.access.permissions, ["process"]);
    assert.deepEqual(kept.settings.grantedPermissions, ["process"]);
    assert.deepEqual([kept.calls.asked, kept.calls.toasts], [[], []]);

    const later = load({ sources: RUNS, earlier: false });
    assert.equal(later.result, true);
    assert.deepEqual(later.calls.access.permissions, []);
    assert.deepEqual(later.settings.grantedPermissions, []);
    assert.equal(later.calls.toasts.length, 1);
    assert.match(later.calls.toasts[0], /process/);
    assert.deepEqual(later.calls.asked, []);

    const updated = load({ sources: RUNS, granted: ["network"] }, { permissions: ["network"] });
    assert.deepEqual(updated.calls.access.permissions, ["network"]);
    assert.deepEqual(plain(updated.context.pendingPermissions("p")), ["process"]);
    assert.equal(updated.context.hasFullAccess("p"), false);
    updated.context.availablePlugins.p.loaded = false;
    updated.context.runStartupGate("p");
    assert.equal(updated.calls.toasts.length, 1);

    // Unused grants are dropped.
    assert.deepEqual(load({ granted: ["process", "network"] }).calls.access.permissions, []);
    assert.deepEqual(load({ sources: RUNS, granted: ["shell_execute"] }).calls.access.permissions, ["process"]);
    // The user may have typed in a local address.
    assert.deepEqual(load({ sources: FETCHES, granted: ["network", "local_network"] }).calls.access.permissions, ["local_network", "network"]);
    assert.deepEqual(load({ granted: ["local_network"] }).calls.access.permissions, []);
    assert.equal(load({ ownWorker: true }).calls.access.alone, true);
});

test("enabling and updating ask for new permissions", () => {
    const allowed = load({ sources: RUNS, answer: "always" }, {}, true);
    assert.deepEqual(allowed.calls.asked, [["process"]]);
    assert.equal(allowed.result, true);
    assert.deepEqual(allowed.calls.access.permissions, ["process"]);
    assert.deepEqual(allowed.settings.grantedPermissions, ["process"]);

    const refused = load({ sources: RUNS, answer: "" }, {}, true);
    assert.equal(refused.result, false);
    assert.deepEqual(refused.calls.started, []);
    assert.deepEqual(refused.calls.disabled, ["p"]);
    assert.deepEqual(refused.settings.grantedPermissions, []);

    // The shell may stop before the answer.
    const waiting = load({ sources: RUNS }, {}, true);
    assert.deepEqual([waiting.calls.started, waiting.settings.grantedPermissions, waiting.result], [[], [], undefined]);
    waiting.context.answerAccess("p", "always", waiting.calls.token);
    assert.equal(waiting.result, true);

    assert.deepEqual(load({ answer: "" }, {}, true).calls.asked, []);
    assert.deepEqual(load({ sources: RUNS, granted: ["process"], answer: "" }, {}, true).calls.asked, []);
    // A plugin keeps running when the user refuses what its update wants.
    const update = answer => {
        const made = service({ sources: RUNS, granted: ["network"], answer });
        made.context.availablePlugins.p = plugin("p", { permissions: ["network"] });
        made.context._askNext.p = "update";
        made.context.runStartupGate("p");
        return made;
    };
    const kept = update("");
    assert.deepEqual([kept.calls.asked, kept.calls.access.permissions, kept.calls.disabled], [[["process"]], ["network"], []]);
    assert.deepEqual(update("always").calls.access.permissions, ["process", "network"]);
    assert.deepEqual(load({ sources: RUNS, granted: ["network"], answer: "always" }, { permissions: ["network"] }, true).calls.asked, [["process"]]);
});

test("worker homes are separate for different access", () => {
    const home = (id, permissions, options) => PluginPermissions.homeName(PluginPermissions.workerKey(id, permissions, options));
    assert.equal(home("a", []), home("b", []));
    assert.notEqual(home("a", []), home("b", ["clipboard_read"]));
    assert.notEqual(home("a", ["filesystem_read"]), home("b", ["filesystem_write"]));
    assert.notEqual(home("a", ["network"]), home("b", ["network"]));
    // The renderer does not change the access.
    assert.equal(home("a", ["windows"]), home("b", ["windows"], { software: true }));
    for (const name of [home("a", []), home("a", ["clipboard_read", "windows"]), home("a.b-c", ["network"])])
        assert.match(name, /^[A-Za-z0-9._+-]+$/);
    // Shared home names use a prefix that plugin IDs cannot start with.
    assert.match(home("a", []), /^_/);
    assert.match(home("a", ["clipboard_read"]), /^_/);
    for (const id of ["shared", "shared-clipboard_read", "shared-apps+clipboard_read"]) {
        for (const permissions of [[], ["clipboard_read"], ["apps", "clipboard_read"]])
            assert.notEqual(home(id, ["network"]), home("a", permissions), id);
    }
});

test("changing the grant list needs approval again", () => {
    const uptime = { kind: "exec", id: "uptime", argv: ["uptime"], reason: "Show the uptime" };
    const one = load({ earlier: false, answer: "always" }, { grants: [uptime] }, true);
    assert.equal(one.result, true);
    const agreed = one.settings.grantedPermissions;
    assert.deepEqual(load({ granted: agreed }, { grants: [Object.assign({}, uptime, { reason: "x" })] }).result, true);
    for (const grants of [[uptime, { kind: "network", hosts: ["somewhere.net"] }], [{ kind: "exec", id: "uptime", argv: ["uptime", "-p"] }]])
        assert.equal(load({ granted: agreed }, { grants }).result, false, JSON.stringify(grants));
});

test("running inside the shell needs a permission", () => {
    const sources = { "Widget.qml": "import Quickshell.I3\nItem {\n}\n" };
    assert.equal(load({ sources, granted: ["in_shell"] }).context.hasFullAccess("p"), true);

    const later = load({ sources, earlier: false });
    assert.deepEqual([later.runtime.wanted, later.settings.grantedPermissions, later.calls.toasts.length], [["in_shell"], [], 1]);
    assert.equal(later.result, false);
    assert.deepEqual(later.calls.components, []);
    assert.match(String(later.calls.errors.p.title), /needs access/);
    assert.match(String(later.calls.errors.p.details), /Quickshell\.I3/);

    assert.deepEqual(load({ sources, answer: "always" }, {}, true).calls.components, ["file:///plugins/p/Widget.qml"]);
    assert.equal(load({ sources, answer: "" }, {}, true).result, false);
    // Inside the shell it has everything else anyway.
    assert.equal(load({ sources: Object.assign({}, sources, RUNS, { "Widget.qml": sources["Widget.qml"] + RUNS["Widget.qml"] }), granted: ["in_shell"] }).result, true);

    // The startup check is plugin code too.
    const check = Object.assign({}, sources, { "Check.qml": "import QtQuick\nQtObject {\n}\n" });
    const unasked = load({ sources: check, earlier: false }, { startupCheck: "Check.qml" });
    assert.equal(unasked.result, false);
    assert.deepEqual([unasked.calls.checks, unasked.calls.components], [undefined, []]);
    const asked = load({ sources: check, granted: ["in_shell"] }, { startupCheck: "Check.qml" });
    assert.deepEqual([asked.calls.checks, asked.result], [1, true]);
});

test("provider commands need the process permission", () => {
    const manifest = { weather: { command: "./weather.sh" } };
    assert.deepEqual(load({}, manifest).runtime.wanted, ["process"]);
    assert.equal(load({ earlier: false }, manifest).result, false);
    assert.equal(load({ granted: ["process"] }, manifest).result, true);
    assert.deepEqual(load({ answer: "always" }, { lyrics: { command: "./lyrics" } }, true).calls.asked, [["process"]]);
});

test("what each permission grants", () => {
    const { context } = service();
    const full = permissions => PluginPermissions.isFull(permissions);
    for (const name of ["process", "shell_execute", "dbus", "in_shell", "filesystem_all"])
        assert.equal(full([name]), true, name);
    assert.equal(full(["local_network", "network", "filesystem_write", "filesystem_read", "clipboard_read", "apps", "microphone", "windows"]), false);
    assert.equal(PluginPermissions.grants(["process", "network"], []), null);

    const kinds = grants => plain(grants).map(grant => grant.kind + ":" + (grant.mode ?? grant.hosts ?? "")).sort();
    // Every plugin may write the clipboard and read the shell's services.
    const none = PluginPermissions.grants([], ["/home/u/Pictures"]);
    assert.deepEqual(kinds(none), ["clipboard:write", "state:"]);
    // Starting applications and the microphone are not in the default set.
    assert.equal(PluginGrants.stateAllowed(none, "audio"), true);
    assert.equal(PluginGrants.stateAllowed(none, "apps"), false);
    assert.equal(PluginGrants.stateAllowed(PluginPermissions.grants(["apps"], []), "apps"), true);
    assert.equal(plain(PluginPermissions.grants(["microphone"], [])).some(grant => grant.kind === "microphone"), true);
    assert.equal(plain(none).some(grant => grant.kind === "microphone"), false);
    assert.equal(PluginGrants.clipboardAllowed(none, "read"), false);
    assert.ok(PluginGrants.matchArgv(none, ["sh", "-c", "true"], []).error);
    assert.equal(PluginGrants.clipboardAllowed(PluginPermissions.grants(["clipboard_read"], []), "read"), true);

    context.availablePlugins.p = plugin("p", { permissions: ["network"] });
    context.pluginRuntimes.p = { sandboxed: true, wanted: ["process", "network"] };
    context.pluginRuntimes.p.detected = ["process"];
    const entry = (id, more) => Object.assign({ id, declared: false, detected: false, optional: false, granted: false, lasting: false }, more);
    assert.deepEqual(plain(context.listedPermissions("p")), [entry("process", { detected: true }), entry("local_network", { optional: true }), entry("network", { declared: true })]);
    context.setPermission("p", "shell_execute", true);
    assert.equal(context.hasFullAccess("p"), true);
    context.setPermission("p", "process", false);
    assert.deepEqual([context.hasFullAccess("p"), plain(context.grantedPermissions("p"))], [false, []]);
});

test("plugins share a worker only with equal access", () => {
    const key = (id, permissions, options) => PluginPermissions.workerKey(id, permissions, options);
    assert.equal(key("a", ["process"]), key("b", ["shell_execute", "process", "network"]));
    // None of these can send data anywhere.
    assert.equal(key("a", []), key("b", []));
    assert.equal(PluginPermissions.isShared(key("a", [])), true);
    assert.notEqual(key("a", []), key("b", ["process"]));
    assert.notEqual(key("a", []), key("b", ["clipboard_read"]));
    assert.notEqual(key("a", ["filesystem_read"]), key("b", ["filesystem_write"]));
    assert.notEqual(key("a", []), key("b", ["windows"]));
    // A running worker cannot start showing windows.
    assert.notEqual(key("a", ["process"]), key("b", ["process", "windows"]));
    // A network-enabled plugin could transmit another plugin's settings.
    for (const name of ["network", "local_network"]) {
        assert.notEqual(key("a", [name]), key("b", [name]));
        assert.equal(PluginPermissions.isShared(key("a", [name])), false);
    }
    assert.notEqual(key("a", ["process"], { ownGrants: true }), key("b", ["process"]));
    assert.notEqual(key("a", [], { alone: true }), key("b", []));
    // The renderer is chosen per process.
    assert.notEqual(key("a", [], { software: true }), key("b", []));
});

test("every surface of a sandboxed plugin is a stand-in", () => {
    const sources = Object.fromEntries(["W", "L", "D", "T", "C", "S"].map(name => [name + ".qml", "import QtQuick\nItem {\n}\n"]));
    const { context, calls } = load({ sources }, { components: { widget: "W.qml", launcher: "L.qml", desktop: "D.qml", dash: "T.qml", dashCard: "C.qml", daemon: "S.qml" } });
    assert.equal(context.isPluginLoaded("p"), true);
    assert.deepEqual(calls.components.sort(), [standIns.dash, standIns.dashCard, standIns.desktop, standIns.launcher, standIns.widget].sort());
    for (const registry of [
        "pluginWidgetComponents", "pluginLauncherComponents", "pluginDesktopComponents", "pluginDashComponents",
        "pluginDashCardComponents"
    ])
        assert.deepEqual(Object.keys(context[registry]), ["p"], registry);
});

test("APIs missing from the sandbox keep a plugin in the shell", () => {
    const cases = [
        ["import Quickshell.I3\nItem {\n}\n", ["Quickshell.I3"]],
        ["import Quickshell.Services.Pipewire\nItem {\n    visible: Pipewire.links.values.length > 0\n    GlobalShortcut {\n    }\n}\n", ["GlobalShortcut", "Pipewire.links"]],
        ["import qs.Services\nItem {\n    visible: KeybindsService.loading\n}\n", ["KeybindsService"]],
        ["import qs.Common\nItem {\n    Component.onCompleted: SettingsData.updateBarConfigs([])\n}\n", ["SettingsData.updateBarConfigs"]],
        ["import qs.Modules.Settings\nItem {\n}\n", ["qs.Modules.Settings"]]
    ];
    for (const [text, blockers] of cases) {
        const { calls, result, runtime, context } = load({ sources: { "Widget.qml": text }, granted: ["in_shell"] });
        assert.equal(result, true, text);
        assert.deepEqual([runtime.sandboxed, runtime.reason, runtime.blockers], [false, "uses", blockers]);
        assert.deepEqual(calls.started, []);
        assert.deepEqual(calls.components, ["file:///plugins/p/Widget.qml"]);
        assert.match(String(context.runtimeReason("p")), new RegExp(blockers[0].replace(".", "\\.")));
    }
    // Unknown to this version of the shell too.
    const { runtime } = load({ sources: { "Widget.qml": "import qs.Common\nItem {\n    visible: SettingsData.aSettingOfAnotherVersion && Theme.aTokenOfAnotherVersion\n}\n" } });
    assert.deepEqual([runtime.sandboxed, runtime.uses], [true, ["SettingsData", "Theme"]]);
});

test("unreachable files do not block sandboxing", () => {
    const sources = {
        "Widget.qml": "import QtQuick\nimport \"./parts\"\nItem {\n    Row {\n    }\n    Loader {\n        source: \"Extra.qml\"\n    }\n}\n",
        "parts/Row.qml": "import QtQuick\nItem {\n}\n",
        "Extra.qml": "import QtQuick\nItem {\n}\n",
        "preview/shell.qml": "import Quickshell\nimport Quickshell.I3\nShellRoot {\n}\n"
    };
    assert.equal(load({ sources }).runtime.sandboxed, true);
    for (const file of ["parts/Row.qml", "Extra.qml"])
        assert.deepEqual(load({ sources: Object.assign({}, sources, { [file]: "import Quickshell.I3\nItem {\n}\n" }) }).runtime.blockers, ["Quickshell.I3"], file);
});

test("what a plugin's stand-in modules show is followed for it, and only that", () => {
    const uses = text => load({ sources: { "Widget.qml": text } }).runtime.uses;
    assert.deepEqual(uses("import Quickshell.Services.Mpris\nItem {\n    visible: Mpris.players.values.length > 0\n}\n"), ["MprisController"]);
    assert.deepEqual(uses("import Quickshell.Hyprland\nItem {\n    visible: Hyprland.focusedWorkspace\n}\n"), ["CompositorService", "Hyprland"]);
    assert.deepEqual(uses("import Quickshell.Wayland\nItem {\n    visible: ToplevelManager.activeToplevel\n}\n"), ["CompositorService"]);
    assert.deepEqual(uses("import qs.Services\nItem {\n    visible: AudioService.sink\n}\n"), ["AudioService"]);
    assert.deepEqual(uses("import qs.Services\nItem {\n    visible: AudioService.typedSinks\n}\n"), ["AudioService", "Pipewire"]);
});

test("a plugin's own type stands for one of the shell's only where a worker has none", () => {
    const api = { SHELL: ["Gone", "Present"], SANDBOX: { Present: ["lacking"] }, MODULES: [], TYPES: ["GoneType", "BrokenType"], ABSENT: { "qs.Some": ["GoneType"] } };
    const analyze = (files, entries) => plain(PluginCompat.analyze(Object.fromEntries(Object.entries(files).map(([name, text]) => [name, PluginCompat.tokens(text)])), entries, api)).blockers;
    const widget = "Item {\n    visible: Gone.x && Present.lacking\n    GoneType {\n    }\n    BrokenType {\n    }\n}\n";
    assert.deepEqual(analyze({ "Widget.qml": widget }, ["Widget.qml"]), ["BrokenType", "Gone", "GoneType", "Present.lacking"]);
    const own = Object.fromEntries(["Gone", "Present", "GoneType", "BrokenType"].map(name => [name + ".qml", "Item {\n}\n"]));
    assert.deepEqual(analyze({ "Widget.qml": widget, ...own }, ["Widget.qml"]), ["BrokenType", "Present.lacking"]);
    // One it does not see is none.
    assert.deepEqual(analyze({ "Widget.qml": "Item {\n    visible: Gone.x\n}\n", "other/Gone.qml": "Item {\n}\n" }, ["Widget.qml"]), ["Gone"]);
    // However a manifest writes the name of the file.
    for (const entry of ["./Widget.qml", "/Widget.qml", "Widget.qml?rev=2"])
        assert.deepEqual(analyze({ "Widget.qml": "Item {\n    visible: Gone.x\n}\n" }, [entry]), ["Gone"], entry);
});

test("a plugin that switches the desktop widgets of others runs in the shell", () => {
    const sources = { "Widget.qml": "import qs.Common\nItem {\n    onVisibleChanged: SettingsData.updateDesktopWidgetInstance(\"w\", {})\n}\n", "Desk.qml": "Item {\n}\n" };
    assert.deepEqual(load({ sources }).runtime.blockers, ["SettingsData.updateDesktopWidgetInstance"]);
    // One with a desktop widget switches its own.
    assert.deepEqual(load({ sources }, { components: { widget: "Widget.qml", desktop: "Desk.qml" } }).runtime.blockers, []);
});

test("a stand-in module leads to files that are there", () => {
    const base = fileURLToPath(new URL("../PluginRuntime", import.meta.url));
    const modules = readdirSync(base + "/Quickshell", { recursive: true }).filter(name => name.endsWith("qmldir"));
    assert.ok(modules.length > 0);
    for (const name of modules) {
        const dir = posix.dirname("/Quickshell/" + name);
        const text = readFileSync(base + dir + "/qmldir", "utf8");
        const prefer = /^prefer (\S+)$/m.exec(text)?.[1];
        // The module of the runtime's own has its types from C++, whatever else lists them.
        assert.equal(text.includes("module Quickshell."), prefer !== undefined, name);
        if (prefer) {
            assert.equal(/^module (\S+)$/m.exec(text)[1], dir.substring(1).replace(/\//g, "."));
            assert.ok(existsSync(base + prefer + "qmldir"), prefer);
        }
        const listed = [...text.matchAll(/^(?:singleton )?(\w+) 0\.1 (\S+)$/gm)].map(match => match[2]).sort();
        assert.deepEqual(listed, readdirSync(base + dir).filter(file => file.endsWith(".qml")).sort(), name);
    }
});

test("inside the shell only plugins the user allowed there run", () => {
    for (const [options, reason] of [[{ unavailable: "bubblewrap (bwrap) is not installed" }, "unavailable"], [{ runInShell: true }, "setting"], [{ sources: {} }, "scan"]]) {
        const refused = load(Object.assign({ earlier: false }, options));
        assert.deepEqual([refused.result, refused.runtime.sandboxed, refused.runtime.reason], [false, false, reason]);
        assert.deepEqual([refused.calls.started, refused.calls.components], [[], []]);

        const allowed = load(Object.assign({ granted: ["in_shell"] }, options));
        assert.equal(allowed.result, true);
        assert.deepEqual([allowed.calls.started, allowed.calls.components], [[], ["file:///plugins/p/Widget.qml"]]);
    }
    // Allowed or not, it runs outside of the shell where it can.
    assert.equal(load({ granted: ["in_shell"] }).runtime.sandboxed, true);
});

test("a plugin that was in use before keeps running inside the shell if it has to", () => {
    const sources = { "Widget.qml": "import Quickshell.I3\nItem {\n}\n" };
    const kept = load({ sources });
    assert.equal(kept.result, true);
    assert.deepEqual([kept.settings.grantedPermissions, kept.calls.asked, kept.calls.toasts], [["in_shell"], [], []]);
    // Installed but not used until now: enabling it asks.
    assert.deepEqual(load({ sources, inUse: false }, {}, true).calls.asked, [["in_shell"]]);
});

test("without workers, what a plugin had is not decided yet", () => {
    const made = load({ unavailable: "no user namespaces", sources: RUNS });
    assert.equal("grantedPermissions" in made.settings, false);
    assert.equal(made.calls.toasts.length, 0);
    assert.equal(made.calls.errorToasts.length, 1);
});

test("a placed widget starts its plugin without asking for anything", () => {
    for (const unavailable of [undefined, "no user namespaces"]) {
        const made = service({ unavailable, sources: RUNS, earlier: false });
        made.context.availablePlugins.p = plugin("p");
        made.context.startPlacedPlugin("p");
        assert.deepEqual([made.calls.asked, made.calls.started.length], [[], unavailable ? 0 : 1]);
        made.context.enablePlugin("p");
        assert.equal(made.calls.asked.length, 1);
    }
});

test("the sandboxed plugins are listed with their state and process", () => {
    const worker = (running, failure = "") => ({ running, failure });
    const session = (worker, ready, processId) => ({ worker, ready, failure: "", sandbox: { processId } });
    const shared = worker(true);
    const context = vm.createContext({
        sessions: {
            notes: session(shared, true, 41),
            clock: session(shared, true, 41),
            docker: session(worker(false), false, 0),
            lyrics: session(worker(true), false, 43),
            broken: session(worker(false, "the worker crashed"), false, 0),
            // A runtime that does not say the process.
            older: session(worker(true), true, undefined)
        },
        PluginService: { effectivePermissions: id => id === "docker" ? ["process", "network"] : [] }
    });
    vm.runInContext(functionSource("../Services/PluginSandboxService.qml", "sandboxed"), context);
    context.PluginSandboxService = { sandboxed: context.sandboxed };
    const source = readFileSync(new URL("../DMSShellIPC.qml", import.meta.url), "utf8");
    const handler = source.match(/function sandboxed\(\): string (\{[\s\S]*?\n        \})/)[1];
    const print = vm.runInContext("(function () " + handler + ")", context);
    assert.deepEqual(print().split("\n"), [
        "broken [failed] pid=- access=-",
        "clock [running] pid=41 access=-",
        "docker [idle] pid=- access=process,network",
        "lyrics [starting] pid=43 access=-",
        "notes [running] pid=41 access=-",
        "older [running] pid=- access=-"
    ]);
    context.sessions = {};
    assert.equal(print(), "No sandboxed plugins");
});

test("a worker is launched with the granted access only", () => {
    const home = "/home/u";
    const data = home + "/.local/share/dms";
    const installed = [home + "/.config/dms/plugins", "/etc/plugins"];
    const context = vm.createContext({
        PluginCommands,
        PluginGrants,
        PluginPermissions,
        PluginShared,
        Paths: { strip: path => path, config: home + "/.config/dms", state: home + "/.local/state/dms", cache: home + "/.cache/dms", data },
        PluginService: { pluginDirectory: installed[0], systemPluginDirectory: installed[1] },
        Quickshell: { shellDir: "/shell" },
        runtimeDir: "/shell/PluginRuntime",
        keptPaths: [home + "/.ssh"],
        log: { info() {} },
        _cameras: ["/dev/video0"],
        home
    });
    for (const name of ["_launch", "dataDir", "homeDir", "reservedPaths"])
        vm.runInContext(functionSource("../Services/PluginSandboxService.qml", name), context);
    const launch = (permissions, list) => {
        const key = PluginPermissions.workerKey("p", permissions, { ownGrants: list !== undefined });
        const grants = list ? PluginGrants.normalize({ grants: list }).grants : PluginPermissions.grants(permissions, [home + "/Pictures"]);
        const made = plain(context._launch(key, { id: "p", pluginDirectory: "/code/p" }, grants, "/code/p", ["/code/p"], permissions, list === undefined, { [home + "/.config/niri"]: { real: home + "/.config/niri", folder: true } }));
        if (made.error)
            return made.error;
        const { network, networkHosts: hosts, readPaths: read, writePaths: write, devicePaths: devices, windows } = made;
        return { ownHome: made.home.startsWith(data + "/plugin-homes/"), network, hosts, read, write, devices, windows };
    };
    const system = ["/sys", "/etc/os-release"];
    const nothing = { ownHome: true, network: false, hosts: [], read: [...installed, "/code/p", ...system], write: [], devices: [], windows: false };
    assert.deepEqual(launch([]), nothing);
    assert.deepEqual(launch(["windows"]), { ...nothing, windows: true });
    assert.deepEqual(launch(["camera"]), { ...nothing, devices: ["/dev/video0"] });
    assert.deepEqual(launch(["filesystem_read"]), { ...nothing, read: [...installed, "/code/p", home + "/Pictures", ...system] });
    assert.deepEqual(launch(["filesystem_write"]), { ...nothing, write: [home + "/Pictures"] });

    const alone = { ...nothing, read: ["/code/p", ...system], write: [data + "/plugin-data/p"] };
    assert.deepEqual(launch(["network"]), { ...alone, hosts: ["*"] });
    assert.deepEqual(launch(["network", "local_network"]), { ...alone, network: true });

    const listed = { ...alone, read: ["/code/p"] };
    assert.deepEqual(launch([], []), listed);
    assert.deepEqual(launch([], [{ kind: "network", hosts: ["api.example.com"] }]), { ...listed, hosts: ["api.example.com"] });
    assert.match(launch([], [{ kind: "fs", path: "~/.ssh", mode: "read" }]), /ssh/);

    // Enough to reach everything, and still nothing else of the user's in its sandbox.
    for (const name of ["run:docker", "run:administrator", "dbus:session:org.freedesktop.systemd1"])
        assert.deepEqual(launch([name]), alone, name);
    assert.deepEqual(launch(["fs:~/.config/niri:write", "fs:~/gone:read"]), { ...alone, write: [data + "/plugin-data/p", home + "/.config/niri"] });

    const open = launch(["process"]);
    assert.deepEqual([open.ownHome, open.network, open.write], [false, true, [home, "/tmp"]]);
});

test("a trigger that is no text does not stop the launcher's search", () => {
    const stored = { p: 5, q: "zq" };
    const launchers = { p: { trigger: "#", loaded: true }, q: { trigger: "!", loaded: true } };
    const context = vm.createContext({
        availablePlugins: launchers,
        pluginLauncherComponents: launchers,
        getLauncherPlugins: () => launchers,
        SettingsData: { getPluginSetting: (pluginId, key, def) => key === "trigger" ? stored[pluginId] : def }
    });
    for (const name of ["getLauncherPlugin", "getPluginTrigger", "getAllPluginTriggers"])
        vm.runInContext(functionSource("../Services/PluginService.qml", name), context);
    assert.deepEqual(plain(context.getAllPluginTriggers()), { "#": "p", zq: "q" });
});

test("a worker finds a linked plugin where its files are", () => {
    const context = vm.createContext({
        PluginGrants,
        PluginService: {
            availablePlugins: { p: { pluginDirectory: "/plugins/p", componentPaths: { widget: "/plugins/p/Widget.qml" }, startupCheckPath: "/plugins/p/Check.qml" } },
            pluginStateKeys: () => []
        },
        dataDir: () => "",
        settingsFor: () => ({}),
        _manifest: () => ({}),
        _builtIn: () => false,
        _translations: () => ({})
    });
    vm.runInContext(functionSource("../Services/PluginSandboxService.qml", "_entry"), context);
    const files = codeDir => {
        const { dir, components } = context._entry({ pluginId: "p", codeDir }).plugin;
        return [dir, components.widget, components.startupCheck];
    };
    assert.deepEqual(files("/repos/x/p"), ["/repos/x/p", "/repos/x/p/Widget.qml", "/repos/x/p/Check.qml"]);
});

test("only the notepad plugin can read the notepad", () => {
    assert.deepEqual(plain(PluginPermissions.wanted([], [], false, "dankNotepadModule")), ["notepad"]);
    assert.deepEqual(plain(PluginPermissions.wanted(["notepad", "network"], [], false, "other")), ["network"]);
    assert.deepEqual(plain(PluginPermissions.effective(["notepad"], [])), []);
    assert.equal(PluginPermissions.isFull(["notepad"]), false);
});

test("grants are tied to the plugin directory", () => {
    const same = load({ sources: RUNS, granted: ["process"] });
    assert.deepEqual(plain(same.context.effectivePermissions("p")), ["process"]);
    const other = load({ sources: RUNS, granted: ["process"], grantedTo: "/plugins/victim" });
    assert.deepEqual(plain(other.context.effectivePermissions("p")), []);
    assert.deepEqual(plain(other.context.pendingPermissions("p")), ["process"]);
    other.context.setPermission("p", "network", true);
    assert.deepEqual([other.settings.grantedPermissions, other.settings.grantedTo], [["network"], "/plugins/p"]);
    const inside = { "Widget.qml": "import Quickshell.I3\nItem {\n}\n" };
    assert.equal(load({ sources: inside, granted: ["in_shell"] }).result, true);
    assert.equal(load({ sources: inside, granted: ["in_shell"], grantedTo: "/plugins/victim" }).result, false);
});

test("only plugins already in use keep their old access", () => {
    assert.deepEqual(load({ sources: RUNS }).settings.grantedPermissions, ["process"]);
    // Desktop widgets load without having been enabled.
    assert.deepEqual(load({ sources: RUNS, inUse: false }).settings.grantedPermissions, []);
    const placed = service({ sources: RUNS, inUse: false });
    placed.context.SettingsData.desktopWidgetInstances.push({ id: "dw_1", widgetType: "p" });
    placed.context.availablePlugins.p = plugin("p");
    placed.context.runStartupGate("p");
    assert.deepEqual(placed.settings.grantedPermissions, ["process"]);
});

test("a plugin with a grant list never runs unconfined", () => {
    const exec = { kind: "exec", id: "uptime", argv: ["uptime"] };
    const confined = load({}, { grants: [exec] });
    assert.equal(confined.result, true);
    assert.deepEqual(confined.calls.started, [["p", 1, ["Theme"]]]);

    // The shell could not enforce the list.
    for (const options of [
        { unavailable: "no user namespaces" }, { runInShell: true, unavailable: "no user namespaces" },
        { sources: { "Widget.qml": "import Quickshell.I3\nItem {\n}\n" } }
    ]) {
        const refused = load(options, { grants: [exec] });
        assert.equal(refused.result, false, JSON.stringify(options));
        assert.deepEqual(refused.calls.components, []);
        assert.deepEqual(refused.calls.started, []);
    }
    for (const grants of [[exec], []]) {
        const checked = load({ sources: { "Widget.qml": "import Quickshell.I3\nItem {\n}\n", "Check.qml": "import QtQuick\nQtObject {\n}\n" }, granted: grants.length ? ["grants:" + PluginGrants.identity(PluginGrants.normalize({ grants }).grants)] : [] }, { grants, startupCheck: "Check.qml" });
        assert.deepEqual([checked.result, checked.calls.checks, checked.calls.components], [false, undefined, []], JSON.stringify(grants));
    }
    assert.equal(load({ runInShell: true }, { grants: [exec] }).runtime.sandboxed, true);
    // An unknown grant fails the plugin instead of being dropped.
    const broken = load({}, { grants: [{ kind: "telepathy" }] });
    assert.equal(broken.result, false);
    assert.deepEqual(broken.calls.started, []);
});

test("policy blocks plugins that need the shell", () => {
    const inside = { sources: { "Widget.qml": "import Quickshell.I3\nItem {\n}\n" }, policy: true, granted: ["in_shell"] };
    const refused = load(inside);
    assert.equal(refused.result, false);
    assert.deepEqual(refused.calls.components, []);
    assert.equal(load({ policy: true }).result, true);
    // System plugins come from the administrator.
    assert.equal(load(inside, { source: "system" }).result, true);
});

test("generated runtime files are up to date", () => {
    const read = path => readFileSync(path, "utf8");
    const themeTokens = tokens(read(paths.theme));
    const dash = dashTokens(read(paths.dash));
    for (const [path, expected] of [
        [paths.mirror, mirrorFile(read(paths.theme), themeTokens)],
        [paths.tokens, tokensFile(themeTokens)],
        [paths.dashMirror, dashMirror(read(paths.dash), dash)],
        [paths.dashTokens, dashTokensFile(dash)],
        [paths.settingsMirror, settingsMirror(read(paths.settings))],
        [paths.sessionMirror, sessionMirror(read(paths.session))],
        [paths.pathsMirror, pathsMirror(read(paths.paths))],
        [paths.i18nMirror, i18nMirror(read(paths.i18n))],
        [paths.weatherMirror, weatherMirror(read(paths.weather))],
        [paths.api, apiFile(api())]
    ])
        assert.equal(read(path), expected, "run node quickshell/scripts/gen-plugin-runtime.mjs");

    assert.equal(themeTokens.some(token => /Path|Dir$|Seed/.test(token.name)), false, "Theme tokens name no files");
});

test("grep and the scanner find the same tokens", { skip: spawnSync("grep", ["-V"]).error ? "no grep here" : false }, () => {
    const dir = fileURLToPath(new URL("../PLUGINS/SandboxedExample", import.meta.url));
    const command = PluginCompat.command(dir);
    const run = spawnSync(command[0], command.slice(1), { encoding: "utf8" });
    assert.equal(run.status, 0, run.stderr);
    const found = plain(PluginCompat.parse(run.stdout, dir));
    assert.deepEqual(Object.keys(found).sort(), ["Launcher.qml", "Widget.qml"]);
    for (const file in found)
        assert.deepEqual(found[file].sort(), [...new Set(plain(PluginCompat.tokens(readFileSync(dir + "/" + file, "utf8"))))].sort(), file);
    assert.ok(found["Widget.qml"].includes("import qs.Modules.Plugins"));
    assert.ok(found["Widget.qml"].includes("type PluginComponent"));
    assert.ok(found["Widget.qml"].some(token => token.startsWith("member Theme.")));
});

test("the sandbox's Common and Services replace the shell's in a worker", () => {
    const root = fileURLToPath(new URL("..", import.meta.url)).replace(/\/$/, "");
    const mounts = PluginShared.runtimeMounts(root, root + "/PluginRuntime");

    const targets = new Set();
    for (const mount of mounts) {
        assert.ok(existsSync(mount.source), mount.source + " is mounted and does not exist");
        assert.ok(mount.target.startsWith("/app/") || mount.target === "/Quickshell", mount.target);
        assert.equal(targets.has(mount.target), false, mount.target + " is mounted twice");
        targets.add(mount.target);
    }

    // bwrap can only mount a file over an existing one.
    const seen = [];
    for (const mount of mounts) {
        const parent = seen.find(earlier => mount.target.startsWith(earlier.target + "/"));
        if (parent) {
            assert.ok(statSync(mount.source).isFile(), mount.target);
            assert.ok(existsSync(parent.source + mount.target.substring(parent.target.length)), mount.target + " has nothing to take the place of");
        }
        seen.push(mount);
    }

    // A script that a mounted file imports by its path has to be there as well.
    const provided = new Map();
    for (const mount of mounts) {
        const files = statSync(mount.source).isDirectory() ? readdirSync(mount.source, { recursive: true }).map(name => "/" + name) : [""];
        for (const name of files.filter(name => /\.(qml|js)$/.test(mount.source + name)))
            provided.set(mount.target + name, mount.source + name);
    }
    for (const [target, source] of provided) {
        for (const [, script] of readFileSync(source, "utf8").matchAll(/^\.?import "([^"]+\.js)"/gm))
            assert.ok(provided.has(posix.join(posix.dirname(target), script)), `${target} imports ${script}, which a worker does not have`);
    }

    // Importing a module loads every singleton in it.
    assert.equal(targets.has("/app/Common"), false);
    assert.equal(mounts.find(mount => mount.target === "/app/Services").source, root + "/PluginRuntime/Services");
    for (const name of ["Theme.qml", "SettingsData.qml", "SessionData.qml", "Paths.qml"])
        assert.equal(mounts.find(mount => mount.target === "/app/Common/" + name).source, root + "/PluginRuntime/Common/" + name);

    // A module the worker's entry does not import does not exist for plugins.
    const entry = readFileSync(new URL("../PluginRuntime/shell.qml", import.meta.url), "utf8");
    for (const module of [
        "qs.Common", "qs.Services", "qs.Widgets", "qs.DCommon.Widgets", "qs.Modules.Plugins", "qs.Modules.DDash",
        "qs.Modals.FileBrowser"
    ])
        assert.match(entry, new RegExp("^import " + module.replace(/\./g, "\\.") + "( as \\w+)?$", "m"), module);
});
