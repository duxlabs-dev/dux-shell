import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import { posix } from "node:path";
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
// permission list, `earlier` means enabled before permissions were recorded.
function service({ sources = { "Widget.qml": "import qs.Common\nItem {\n    width: Theme.spacingM\n}\n" }, unavailable = "", runInShell = false, policy = false, granted, earlier = true, answer, ownWorker = false, grantedTo = "/plugins/p", inUse = true } = {}) {
    const calls = { components: [], started: [], errors: {}, scans: 0, asked: [], asks: [], toasts: [], errorToasts: [], disabled: [] };
    const settings = Object.assign({ runInShell, ownWorker }, inUse ? { enabled: true } : {}, granted === undefined ? {} : { grantedPermissions: granted, grantedTo });
    const context = vm.createContext({
        Object,
        PluginCompat,
        PluginPermissions,
        PluginGrants,
        PluginApi,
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
            sharesWorker: () => true,
            isBusy: () => calls.busy === true
        },
        Proc: {
            runCommand: (id, command, callback) => {
                calls.scans++;
                const dir = command[4];
                callback(Object.entries(sources).flatMap(([file, text]) => PluginCompat.tokens(text).map(token => {
                    const [kind, ...rest] = token.split(" ");
                    const text = rest.join(" ");
                    const command = kind === "cmd" ? JSON.parse(text) : null;
                    const raw = { import: "import " + text, file: "\"" + text + "\"", type: text + " {", name: text, member: text, env: " Quickshell.env(\"" + text + "\"", path: "\"" + text + "\"", net: /^(http|ws)/.test(text) ? "\"" + text : text === "imageUrl" ? " imageUrl:" : text, cmd: command && (command.call ? " Quickshell.execDetached(" : " command: ") + (command.args.length === 0 && command.open ? "made" : "[" + command.args.map(arg => JSON.stringify(arg)).join(", ") + (command.open ? ", made" : "]")) }[kind];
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
        "allowedCommands", "refusedCommands", "_commandLines", "_refusedNow", "forgetCommand", "_decide", "_dropAsks", "_move",
        "_declared", "_wantedUnasked", "_refreshWanted", "_missingPermissions", "accessDescription", "_startQuestion",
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
    assert.deepEqual(runtime("    property var events: CalendarService").blockers, ["CalendarService"]);
    // Said, not used.
    assert.equal(runtime("    // Not in what the launcher (AppSearchService) finds.").sandboxed, true);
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
const RUNS = widget("    Process {\n        command: [\"sh\", \"-c\", \"true\"]\n    }");
const FETCHES = widget("    function get() {\n        const request = new XMLHttpRequest();\n        request.open(\"GET\", \"https://api.somewhere.net/\");\n    }");

test("wanted permissions come from the manifest and the code", () => {
    const wants = (sources, manifest) => load({ sources }, manifest).runtime.wanted;
    assert.deepEqual(wants(undefined, { permissions: ["settings_read", "network", "made_up", "in_shell"] }), ["network"]);
    // Few manifests declare what their code does.
    assert.deepEqual(wants(RUNS), ["process"]);
    assert.deepEqual(wants(FETCHES), ["network"]);
    assert.deepEqual(wants(widget("    property string picture: \"https://cdn.somewhere.net/a.png\"")), ["network"]);
    assert.deepEqual(wants(widget("    function f() {\n        DMSService.dbusCall(\"session\");\n    }")), ["dbus"]);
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

test("known commands do not need the process permission", () => {
    const wants = lines => load({ sources: widget(lines.join("\n")) }).runtime.wanted;
    const command = text => "    Process {\n        command: " + text + "\n    }";
    for (const text of [
        "[\"notify-send\", \"Done\", root.message]", "[\"hyprctl\", \"clients\", \"-j\"]",
        "[\"dms\", \"ipc\", \"call\", \"spotlight\", \"toggle\"]", "[\"niri\", \"msg\", \"--json\", \"windows\"]",
        "[\"mkdir\", \"-p\", root.dir]", "[\"jq\", \".a\", root.file]", "[\"/usr/bin/notify-send\", \"x\"]"
    ])
        assert.deepEqual(wants([command(text)]), [], text);
    assert.deepEqual(wants(["    function f() {\n        Quickshell.execDetached([\"wl-copy\", root.text]);\n    }"]), []);
    assert.deepEqual(wants([command("[\"curl\", \"-s\", root.url]")]), ["network"]);
    assert.deepEqual(wants([command("[\"xdg-open\", root.url]")]), ["network"]);
    assert.deepEqual(wants([command("[\"wl-paste\"]")]), ["clipboard_read"]);
    for (const text of [
        "[\"sh\", \"-c\", \"notify-send hi\"]", "[\"kitty\"]", "root.commandLine", "[root.program, \"x\"]", "[]",
        "[\"dms\", \"run\", root.x]", "[\"/home/u/bin/notify-send\", \"x\"]", "[\"python3\", \"helper.py\"]"
    ])
        assert.deepEqual(wants([command(text)]), ["process"], text);
    assert.deepEqual(wants(["    Process {\n        id: proc\n    }"]), ["process"]);
    assert.deepEqual(wants(["    property var run: Quickshell.execDetached"]), ["process"]);
    assert.deepEqual(wants(["    property var item: ({\n        command: root.anything\n    })"]), []);
});

test("paths in the user's home need file permissions", () => {
    const wants = line => load({ sources: widget("    property string at: " + line) }).runtime.wanted;
    // A worker has its own home, so reads from the user's would fail without a word.
    for (const line of [
        "Quickshell.env(\"HOME\") + \"/notes.txt\"", "\"~/.config/niri/config.kdl\"",
        "root.home + \"/.local/share/recently-used.xbel\"", "Quickshell.env(\"XDG_RUNTIME_DIR\") + \"/app.sock\"",
        "Paths.state + \"/log.json\"", "Paths.expandTilde(root.given)",
        "StandardPaths.standardLocations(StandardPaths.HomeLocation)[0]", "\"/run/secrets/token\""
    ])
        assert.deepEqual(wants(line), ["filesystem_all"], line);
    assert.equal(PluginPermissions.isFull(["filesystem_all"]), true);
    assert.deepEqual(wants("\"~/Pictures/Screenshots\""), ["filesystem_write"]);
    assert.deepEqual(wants("StandardPaths.writableLocation(StandardPaths.PicturesLocation)"), ["filesystem_read"]);
    // The same inside a worker.
    for (const line of [
        "Quickshell.env(\"XDG_CURRENT_DESKTOP\")", "\"/etc/os-release\"", "\"/sys/class/power_supply/BAT0/capacity\"",
        "\"/proc/uptime\"", "Paths.toFileUrl(root.own)", "Qt.resolvedUrl(\"./data.json\")"
    ])
        assert.deepEqual(wants(line), [], line);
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
        "df -h /run/media/u/USB",
        "ip -j addr show",
        "pacman -Qu",
        "hostname",
        "/usr/bin/sensors -j"
    ])
        assert.equal(allowed(command), true, String(command));
    assert.equal(PluginCommands.hostPrograms().some(program => PluginCommands.LOCAL.includes(program)), false);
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
        "dms cl history",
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
    assert.equal(PluginCommands.needs([{ args: words("pactl set-source-mute @DEFAULT_SOURCE@ toggle"), open: false }]).microphone, true);
    assert.equal(PluginCommands.needs([{ args: words("pactl set-sink-mute @DEFAULT_SINK@ toggle"), open: false }]).microphone, false);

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
        assert.equal(PluginCommands.needs([{ args: words(command), open: false }]).compositor, true, String(command));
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
        assert.equal(PluginCommands.missing(words(command), {}), "command", String(command));
    }
    assert.deepEqual(load({ sources: widget("    function f() {\n        NiriService.switchToWorkspace(2);\n    }") }).runtime.wanted, ["compositor"]);
    // In code whose arguments are only known at run time.
    for (const [command, controls] of [
        ["swaymsg", true], ["swaymsg workspace", true], ["swaymsg -t command workspace", true],
        ["swaymsg [con_id=1] focus", true], ["swaymsg -t get_tree", false], ["swaymsg -t", false],
        ["swaymsg --type=get_outputs", false]
    ])
        assert.equal(PluginCommands.needs([{ args: words(command), open: true }]).compositor, controls, command);
    assert.equal(PluginPermissions.isFull(["compositor"]), false);
});

test("refused commands name the missing permission", () => {
    const missing = (command, access) => PluginCommands.missing(command, access ?? {});
    assert.equal(missing(["wl-paste"]), "clipboard_read");
    assert.equal(missing(["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "1"]), "microphone");
    assert.equal(missing(["xdg-open", "https://somewhere.net/"]), "network");
    assert.equal(missing(["xdg-open", "http://192.168.1.1/"]), "local_network");
    assert.equal(missing(["systemctl", "--user", "restart", "syncthing"]), "command");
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
    assert.deepEqual(load({ sources: widget("    Process {\n        command: [\"systemctl\", \"--user\", \"restart\", \"syncthing\"]\n    }") }).runtime.wanted, []);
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
    made.context._move(Date.now() + 5000);
    assert.equal(made.calls.reloaded, undefined);
    made.context._move(Date.now() + 60000);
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
    const inside = load({ sources: { "Widget.qml": "import Quickshell.Hyprland\nItem {\n}\n" }, earlier: false }, {}, true);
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
    const sources = { "Widget.qml": "import Quickshell.Hyprland\nItem {\n}\n" };
    assert.equal(load({ sources, granted: ["in_shell"] }).context.hasFullAccess("p"), true);

    const later = load({ sources, earlier: false });
    assert.deepEqual([later.runtime.wanted, later.settings.grantedPermissions, later.calls.toasts.length], [["in_shell"], [], 1]);
    assert.equal(later.result, false);
    assert.deepEqual(later.calls.components, []);
    assert.match(String(later.calls.errors.p.title), /needs access/);
    assert.match(String(later.calls.errors.p.details), /Quickshell\.Hyprland/);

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
        ["import Quickshell.Hyprland\nItem {\n}\n", ["Quickshell.Hyprland"]],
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
        "preview/shell.qml": "import Quickshell\nimport Quickshell.Hyprland\nShellRoot {\n}\n"
    };
    assert.equal(load({ sources }).runtime.sandboxed, true);
    for (const file of ["parts/Row.qml", "Extra.qml"])
        assert.deepEqual(load({ sources: Object.assign({}, sources, { [file]: "import Quickshell.Hyprland\nItem {\n}\n" }) }).runtime.blockers, ["Quickshell.Hyprland"], file);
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
    const sources = { "Widget.qml": "import Quickshell.Hyprland\nItem {\n}\n" };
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
        home
    });
    for (const name of ["_launch", "dataDir", "homeDir", "protectedPaths"])
        vm.runInContext(functionSource("../Services/PluginSandboxService.qml", name), context);
    const launch = (permissions, list) => {
        const key = PluginPermissions.workerKey("p", permissions, { ownGrants: list !== undefined });
        const grants = list ? PluginGrants.normalize({ grants: list }).grants : PluginPermissions.grants(permissions, [home + "/Pictures"]);
        const made = plain(context._launch(key, { id: "p", pluginDirectory: "/code/p" }, grants, "/code/p", ["/code/p"], permissions, list === undefined));
        if (made.error)
            return made.error;
        const { network, networkHosts: hosts, readPaths: read, writePaths: write, windows } = made;
        return { ownHome: made.home.startsWith(data + "/plugin-homes/"), network, hosts, read, write, windows };
    };
    const system = ["/sys", "/etc/os-release"];
    const nothing = { ownHome: true, network: false, hosts: [], read: [...installed, "/code/p", ...system], write: [], windows: false };
    assert.deepEqual(launch([]), nothing);
    assert.deepEqual(launch(["windows"]), { ...nothing, windows: true });
    assert.deepEqual(launch(["filesystem_read"]), { ...nothing, read: [...installed, "/code/p", home + "/Pictures", ...system] });
    assert.deepEqual(launch(["filesystem_write"]), { ...nothing, write: [home + "/Pictures"] });

    const alone = { ...nothing, read: ["/code/p", ...system], write: [data + "/plugin-data/p"] };
    assert.deepEqual(launch(["network"]), { ...alone, hosts: ["*"] });
    assert.deepEqual(launch(["network", "local_network"]), { ...alone, network: true });

    const listed = { ...alone, read: ["/code/p"] };
    assert.deepEqual(launch([], []), listed);
    assert.deepEqual(launch([], [{ kind: "network", hosts: ["api.example.com"] }]), { ...listed, hosts: ["api.example.com"] });
    assert.match(launch([], [{ kind: "fs", path: "~/.ssh", mode: "read" }]), /ssh/);

    const full = launch(["process"]);
    assert.deepEqual([full.ownHome, full.network, full.write], [false, true, [home, "/tmp"]]);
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
    const inside = { "Widget.qml": "import Quickshell.Hyprland\nItem {\n}\n" };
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
        { sources: { "Widget.qml": "import Quickshell.Hyprland\nItem {\n}\n" } }
    ]) {
        const refused = load(options, { grants: [exec] });
        assert.equal(refused.result, false, JSON.stringify(options));
        assert.deepEqual(refused.calls.components, []);
        assert.deepEqual(refused.calls.started, []);
    }
    for (const grants of [[exec], []]) {
        const checked = load({ sources: { "Widget.qml": "import Quickshell.Hyprland\nItem {\n}\n", "Check.qml": "import QtQuick\nQtObject {\n}\n" }, granted: grants.length ? ["grants:" + PluginGrants.identity(PluginGrants.normalize({ grants }).grants)] : [] }, { grants, startupCheck: "Check.qml" });
        assert.deepEqual([checked.result, checked.calls.checks, checked.calls.components], [false, undefined, []], JSON.stringify(grants));
    }
    assert.equal(load({ runInShell: true }, { grants: [exec] }).runtime.sandboxed, true);
    // An unknown grant fails the plugin instead of being dropped.
    const broken = load({}, { grants: [{ kind: "telepathy" }] });
    assert.equal(broken.result, false);
    assert.deepEqual(broken.calls.started, []);
});

test("policy blocks plugins that need the shell", () => {
    const inside = { sources: { "Widget.qml": "import Quickshell.Hyprland\nItem {\n}\n" }, policy: true, granted: ["in_shell"] };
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
        assert.ok(mount.target.startsWith("/app/"), mount.target);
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
