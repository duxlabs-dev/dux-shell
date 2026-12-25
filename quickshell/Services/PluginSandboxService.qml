pragma Singleton
pragma ComponentBehavior: Bound

import QtCore
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/PluginGrants.js" as PluginGrants
import "../Common/PluginApi.js" as PluginApi
import "../Common/PluginPermissions.js" as PluginPermissions
import "../Common/PluginCommands.js" as PluginCommands
import "../Common/PluginShared.js" as PluginShared
import "../PluginRuntime/Common/ThemeTokens.js" as ThemeTokens

// The worker processes plugins run in, outside of the shell. Plugins with the same access
// share one where that gives none of them anything; see PluginPermissions.workerKey.
// Costs nothing until a plugin is enabled.
Singleton {
    id: root

    readonly property var log: Log.scoped("PluginSandbox")

    // Plugin id -> SandboxSession.
    property var sessions: ({})
    // Worker key -> SandboxWorker.
    property var workers: ({})
    readonly property bool active: Object.values(workers).some(worker => worker.running)

    readonly property string runtimeDir: Quickshell.shellDir + "/PluginRuntime"
    readonly property string home: Paths.strip(Paths.home)

    property var _probe: undefined

    function _probeObject() {
        if (_probe !== undefined)
            return _probe;
        const component = Qt.createComponent(Qt.resolvedUrl("../Modules/Plugins/Sandbox/SandboxProbe.qml"), Component.PreferSynchronous);
        _probe = component.status === Component.Ready ? component.createObject(root) : null;
        if (!_probe)
            log.warn("no sandbox support in this runtime:", component.errorString());
        return _probe;
    }

    // Empty if a sandboxed plugin can run here, otherwise why not.
    function unavailableReason() {
        const probe = _probeObject();
        if (!probe)
            return I18n.tr("This version of the runtime cannot sandbox plugins", "sandboxed plugin error");
        return probe.available ? "" : probe.unavailableReason;
    }

    // Paths no plugin is ever given, in whole or in part.
    function protectedPaths() {
        return [Paths.strip(Paths.config), Paths.strip(Paths.state), Paths.strip(Paths.cache), Paths.strip(Paths.data), PluginService.pluginDirectory, PluginService.systemPluginDirectory, Quickshell.shellDir, home + "/.ssh", home + "/.gnupg", home + "/.local/share/keyrings", home + "/.config/systemd", home + "/.config/autostart", home + "/.config/environment.d"];
    }

    function dataDir(pluginId) {
        return Paths.strip(Paths.data) + "/plugin-data/" + pluginId;
    }

    function session(pluginId) {
        return sessions[pluginId] ?? null;
    }

    function _color(value) {
        return "#" + [value.a, value.r, value.g, value.b].map(part => Math.round(part * 255).toString(16).padStart(2, "0")).join("");
    }

    // Every token as plain data. Reading them all makes a binding on this follow all of them.
    function themeSnapshot() {
        const out = {};
        for (const name of ThemeTokens.NAMES) {
            const value = Theme[name];
            if (value === undefined || value === null)
                continue;
            out[name] = typeof value === "object" && value.r !== undefined && value.hsvHue !== undefined ? _color(value) : value;
        }
        return out;
    }

    // The named values of a singleton as plain data, colors as text.
    function plainSnapshot(source, names) {
        const out = {};
        for (const name of names) {
            const value = source[name];
            if (value === undefined || value === null)
                continue;
            out[name] = typeof value === "object" && value.r !== undefined && value.hsvHue !== undefined ? _color(value) : value;
        }
        return out;
    }

    // What a plugin is shown of the shell's settings. A plugin that reaches everything sees
    // them all, as it does inside the shell; any other sees how things look and are written.
    function shellSnapshot(open) {
        return {
            isRtl: I18n.isRtl,
            catalogs: I18n.catalogs(),
            menuRoom: PluginShared.MENU_ROOM,
            settings: PluginShared.pick(SettingsData, open ? PluginApi.SETTINGS : PluginShared.SETTINGS),
            session: PluginShared.pick(SessionData, open ? PluginApi.SESSION : PluginShared.SESSION),
            screens: Quickshell.screens.map(screen => ({
                        name: screen.name,
                        width: screen.width,
                        height: screen.height
                    }))
        };
    }

    function settingsFor(pluginId) {
        const settings = PluginService.pluginSettings(pluginId);
        for (const key of PluginService.reservedSettings)
            delete settings[key];
        return settings;
    }

    // Whether the plugin has something to toggle, which is done if it has.
    function toggle(pluginId) {
        const session = sessions[pluginId];
        if (!session?.toggles)
            return false;
        session.send("toggle", null);
        return true;
    }

    // The manifest as the plugin's own code may read it back, without what the shell added.
    function _manifest(plugin) {
        const out = {};
        for (const key of ["id", "name", "description", "version", "author", "icon", "type", "capabilities", "permissions", "trigger", "viewMode", "viewModeEnforced", "requires_dms"]) {
            if (plugin[key] !== undefined && plugin[key] !== null)
                out[key] = plugin[key];
        }
        return out;
    }

    // What the shell's settings keep under the plugin's id. The notepad keeps there what is
    // open in it, which the plugin of that id is shown if the user allowed it that.
    function _builtIn(session) {
        const pluginId = session.pluginId;
        if (pluginId === PluginPermissions.NOTEPAD_PLUGIN && !session.open && PluginService.effectivePermissions(pluginId).indexOf("notepad") === -1)
            return {};
        return SettingsData.builtInPluginSettings[pluginId] ?? {};
    }

    function _translations(session) {
        return session.translated ? I18n.pluginTranslations[session.pluginId] ?? {} : {};
    }

    // What a worker is told of one of its plugins.
    function _entry(session) {
        const pluginId = session.pluginId;
        const plugin = PluginService.availablePlugins[pluginId] ?? {};
        // By where its files are: a link to them may lead through what a worker is not shown.
        const dir = plugin.pluginDirectory ?? "";
        const seen = path => PluginGrants.isBeneath(path, dir) ? session.codeDir + path.substring(dir.length) : path;
        const components = Object.assign({}, plugin.componentPaths, plugin.settingsPath ? {
            settings: plugin.settingsPath
        } : {}, plugin.startupCheckPath ? {
            startupCheck: plugin.startupCheckPath
        } : {});
        for (const surface in components)
            components[surface] = seen(components[surface]);
        const state = {};
        for (const key of PluginService.pluginStateKeys(pluginId))
            state[key] = PluginService.loadPluginState(pluginId, key, null);
        return {
            plugin: {
                id: pluginId,
                name: plugin.name ?? pluginId,
                version: plugin.version ?? "",
                dir: seen(dir),
                dataDir: dataDir(pluginId),
                components: components,
                manifest: _manifest(plugin)
            },
            builtIn: _builtIn(session),
            settings: settingsFor(pluginId),
            translations: _translations(session),
            state: state,
            instances: session.instances
        };
    }

    // What a starting worker is told, or what a running one is told of a plugin that joins.
    function _context(worker, session) {
        if (session)
            return _entry(session);
        const plugins = {};
        for (const pluginId in worker.members)
            plugins[pluginId] = _entry(worker.members[pluginId]);
        return {
            plugins: plugins,
            // By the names they have in the shell. For plugins that do not reach everything
            // these are in the worker's own home directory.
            paths: {
                data: Paths.strip(Paths.data),
                state: Paths.strip(Paths.state),
                config: Paths.strip(Paths.config),
                cache: Paths.strip(Paths.cache)
            },
            theme: themeSnapshot(),
            shell: shellSnapshot(worker.open),
            shared: worker.sharedSnapshot()
        };
    }

    // The plugins that run outside of the shell. Those that share a worker have one process
    // id, which is 0 while the worker is not running. A worker starts once it is needed.
    function sandboxed() {
        return Object.keys(sessions).sort().map(pluginId => {
            const session = sessions[pluginId];
            const running = session.worker.running;
            const failed = (session.failure || session.worker.failure) !== "";
            return {
                id: pluginId,
                state: failed ? "failed" : !running ? "idle" : session.ready ? "running" : "starting",
                processId: running ? session.sandbox.processId ?? 0 : 0
            };
        });
    }

    // If its worker is doing something the user was asked about and allowed.
    function isBusy(pluginId) {
        return (sessions[pluginId]?.worker.asked ?? 0) > 0;
    }

    function sharesWorker(pluginId) {
        return sessions[pluginId]?.worker.launch.shared === true;
    }

    // The home directory of a worker whose plugins do not reach the user's: what they write
    // there stays there. One for each set of plugins that share a worker: what plugins with
    // one access write is not there for plugins with another.
    function homeDir(key) {
        return Paths.strip(Paths.data) + "/plugin-homes/" + PluginPermissions.homeName(key);
    }

    // The user's document folders, which the two file permissions are about.
    function _folders() {
        const out = [];
        for (const location of [StandardPaths.DocumentsLocation, StandardPaths.DownloadLocation, StandardPaths.PicturesLocation, StandardPaths.MusicLocation, StandardPaths.MoviesLocation, StandardPaths.DesktopLocation]) {
            const path = Paths.strip(StandardPaths.standardLocations(location)[0] ?? "");
            if (path && path !== home && path.startsWith(home + "/") && out.indexOf(path) === -1)
                out.push(path);
        }
        return out;
    }

    // What a worker's file system is made of. The runtime's own code is the shell's, shown at
    // /app; the plugins' is where it is installed.
    //
    // Plugins that reach everything get the user's files and the network, as inside the
    // shell. Any other get a home directory of the worker's own, the network through the
    // shell if they may use it, and the folders their grants name.
    function _launch(key, plugin, grants, realDir, pluginDirs, permissions, derived) {
        const shared = PluginPermissions.isShared(key);
        const launch = {
            mounts: PluginShared.runtimeMounts(Quickshell.shellDir, runtimeDir),
            softwareRenderer: plugin.renderer === "software",
            shared: shared,
            pluginDir: shared ? "" : realDir,
            windows: permissions.indexOf("windows") !== -1,
            // The programs the shell runs for plugins held to their permissions; what else
            // they run stays in the sandbox. None: every command comes to the shell, which
            // runs it for plugins that may run commands and checks it against a manifest's
            // own list.
            hostPrograms: grants && derived ? PluginCommands.hostPrograms() : []
        };
        // Every installed plugin's code for a worker that plugins join and leave, and only
        // its own for a plugin's own worker.
        const code = (shared ? [PluginService.pluginDirectory, PluginService.systemPluginDirectory] : []).concat(pluginDirs);
        if (!grants)
            return Object.assign(launch, {
                home: "",
                network: true,
                networkHosts: [],
                readPaths: code.concat(PluginShared.OPEN_READ),
                writePaths: [home, "/tmp"],
                pathRoots: ["/"]
            });
        const fs = PluginGrants.resolveFs(grants, home, protectedPaths());
        if (fs.errors.length > 0)
            return {
                error: fs.errors.join("; ")
            };
        const data = shared ? [] : [dataDir(plugin.id)];
        // With the local network a worker is on the host's network; otherwise what it
        // reaches of the network it reaches through the shell.
        const local = permissions.indexOf("local_network") !== -1;
        return Object.assign(launch, {
            home: homeDir(key),
            network: local,
            networkHosts: local ? [] : PluginGrants.networkHosts(grants),
            // What the machine is, for the programs that read it out of /sys.
            readPaths: code.concat(fs.read, derived ? ["/sys", "/etc/os-release"] : []),
            writePaths: data.concat(fs.write),
            pathRoots: shared ? [] : pluginDirs.concat(data, fs.read, fs.write),
            // Where the pictures of its launcher items may be, beside those.
            pictureRoots: fs.read.concat(fs.write)
        });
    }

    // Makes the directories a worker for `key` needs, and says where the plugin's code
    // really is, a stamp that changes when its files do, and which of the user's folders
    // exist: done(realDir, stamp, translated, folders), or done("", "", false, []) if it could
    // not. `translated` is false for translations that are links: the shell reads them as
    // itself, and a link can lead to any file of the user's.
    function _prepare(pluginId, key, plugin, done) {
        const backing = homeDir(key);
        const dirs = [backing];
        for (const path of [Paths.strip(Paths.data), Paths.strip(Paths.state) + "/plugins", Paths.strip(Paths.config), Paths.strip(Paths.cache) + "/imagecache"]) {
            if (path.startsWith(home + "/"))
                dirs.push(backing + path.substring(home.length));
        }
        if (!PluginPermissions.isShared(key))
            dirs.push(dataDir(pluginId));
        const script = 'real=$(realpath -- "$1") || exit 1; shift; echo "$real"; find "$real" \\( -type f -o -type l \\) -printf "%T@ %s %p\\n" 2>/dev/null | sort | cksum; if [ -L "$real/translations" ] || [ -n "$(find "$real/translations" -type l 2>/dev/null | head -n 1)" ]; then echo linked; else echo plain; fi; while [ "$1" != "--" ]; do mkdir -p -- "$1" || exit 1; shift; done; shift; for d in "$@"; do [ -d "$d" ] && echo "$d"; done; exit 0';
        Proc.runCommand("plugin-sandbox-prepare-" + pluginId, ["sh", "-c", script, "plugin-prepare", plugin.pluginDirectory].concat(dirs, ["--"], _folders()), (output, exitCode) => {
            const lines = String(output ?? "").split("\n").filter(line => line.length > 0);
            if (exitCode !== 0 || lines.length < 3)
                done("", "", false, []);
            else
                done(lines[0], lines[1], lines[2] === "plain", lines.slice(3));
        }, 0);
    }

    property var _starting: ({})

    // Starts the plugin in the worker its access puts it in, which is started if it is not
    // running. access: { permissions, grants, alone }, where `grants` is the manifest's own
    // list or null. onResult(error): empty when the plugin has a worker.
    function start(pluginId, access, uses, onResult) {
        const plugin = PluginService.availablePlugins[pluginId];
        if (!plugin || sessions[pluginId]) {
            onResult(plugin ? "" : "plugin not found");
            return;
        }
        const reason = unavailableReason();
        if (reason) {
            onResult(reason);
            return;
        }
        const software = plugin.renderer === "software";
        const key = PluginPermissions.workerKey(pluginId, access.permissions, {
            ownGrants: access.grants !== null,
            alone: access.alone,
            software: software
        });
        const token = {};
        _starting[pluginId] = token;
        _prepare(pluginId, key, plugin, (realDir, stamp, translated, folders) => {
            if (_starting[pluginId] !== token)
                return;
            delete _starting[pluginId];
            if (!realDir) {
                onResult("could not prepare the plugin's directories");
                return;
            }
            // Where the code is if that is not within what a shared worker shows anyway.
            const roots = PluginPermissions.isShared(key) ? [PluginService.pluginDirectory, PluginService.systemPluginDirectory] : [];
            const dirs = roots.some(root => PluginGrants.isBeneath(realDir, root)) ? [] : [realDir];
            let worker = workers[key] ?? null;
            if (!worker) {
                const grants = access.grants ?? PluginPermissions.grants(access.permissions, folders);
                const launch = _launch(key, plugin, grants, realDir, dirs, access.permissions, access.grants === null);
                if (launch.error) {
                    onResult(launch.error);
                    return;
                }
                worker = _make("SandboxWorker.qml", {
                    key: key,
                    grants: grants,
                    derived: access.grants === null,
                    launch: launch,
                    contextProvider: root._context
                });
                if (!worker) {
                    onResult("the worker could not be made");
                    return;
                }
                workers = Object.assign({}, workers, {
                    [key]: worker
                });
            } else if (dirs.some(dir => worker.launch.readPaths.indexOf(dir) === -1)) {
                // Code from somewhere the running worker does not see: it starts again with it.
                worker.launch = Object.assign({}, worker.launch, {
                    readPaths: worker.launch.readPaths.concat(dirs)
                });
                worker.restartSoon();
            }
            const created = _make("SandboxSession.qml", {
                pluginId: pluginId,
                pluginName: plugin.name ?? pluginId,
                uses: uses,
                stamp: stamp,
                codeDir: realDir,
                translated: translated,
                standing: !!(plugin.componentPaths?.daemon || plugin.startupCheckPath),
                worker: worker
            });
            if (!created) {
                _release(worker);
                onResult("the plugin could not be started");
                return;
            }
            created.started.connect(() => PluginService.sandboxStarted(pluginId));
            created.failed.connect(reason => PluginService.sandboxFailed(pluginId, reason));
            created.startupFailed.connect(result => PluginService.sandboxStartupFailed(pluginId, result));
            created.settingRequested.connect((key, value) => PluginService.savePluginData(pluginId, key, value));
            created.stateRequested.connect((key, value, remove) => remove ? PluginService.removePluginStateKey(pluginId, key) : PluginService.savePluginState(pluginId, key, value));
            sessions = Object.assign({}, sessions, {
                [pluginId]: created
            });
            worker.add(created);
            onResult("");
            // One that nothing is asked of yet has no worker to wait for.
            if (!created.standing)
                PluginService.sandboxStarted(pluginId);
        });
    }

    function _make(file, properties) {
        const component = Qt.createComponent(Qt.resolvedUrl("../Modules/Plugins/Sandbox/" + file), Component.PreferSynchronous);
        const made = component.status === Component.Ready ? component.createObject(root, properties) : null;
        if (!made)
            log.error("could not make", file, component.errorString());
        return made;
    }

    // Stops a worker that no plugin is left in.
    function _release(worker) {
        if (worker.memberIds.length > 0)
            return;
        const next = Object.assign({}, workers);
        delete next[worker.key];
        workers = next;
        worker.stop();
        worker.destroy();
    }

    function stop(pluginId) {
        delete _starting[pluginId];
        const existing = sessions[pluginId];
        if (!existing)
            return;
        const next = Object.assign({}, sessions);
        delete next[pluginId];
        sessions = next;
        const worker = existing.worker;
        worker.remove(pluginId);
        existing.destroy();
        _release(worker);
    }

    function _broadcast(name, data) {
        for (const key in workers)
            workers[key].send(name, data);
    }

    // What a worker draws with and reads follows the shell's, at most ten times a second.
    Loader {
        active: root.active
        sourceComponent: Item {
            id: mirror

            readonly property var theme: root.themeSnapshot()
            readonly property var shell: root.shellSnapshot(false)
            readonly property var openShell: root.shellSnapshot(true)
            property bool initialized: false
            property bool themeChanged: false
            property bool shellChanged: false

            onThemeChanged: {
                themeChanged = initialized;
                if (initialized)
                    throttle.start();
            }
            onOpenShellChanged: {
                shellChanged = initialized;
                if (initialized)
                    throttle.start();
            }
            Component.onCompleted: initialized = true

            Timer {
                id: throttle
                interval: 100
                onTriggered: {
                    if (mirror.themeChanged)
                        root._broadcast("theme", mirror.theme);
                    if (mirror.shellChanged) {
                        for (const key in root.workers)
                            root.workers[key].send("shell", root.workers[key].open ? mirror.openShell : mirror.shell);
                    }
                    mirror.themeChanged = false;
                    mirror.shellChanged = false;
                }
            }
        }
    }

    Connections {
        target: PluginService
        enabled: root.active

        function onPluginDataChanged(pluginId) {
            root.sessions[pluginId]?.send("settings", root.settingsFor(pluginId));
        }
    }

    Connections {
        target: SettingsData
        enabled: root.active

        function onBuiltInPluginSettingsChanged() {
            for (const pluginId in root.sessions) {
                if (SettingsData.builtInPluginSettings[pluginId] !== undefined)
                    root.sessions[pluginId].sendBuiltIn(root._builtIn(root.sessions[pluginId]));
            }
        }
    }

    Connections {
        target: Theme
        enabled: root.active

        function onMatugenCompleted(mode, result) {
            root._broadcast("theme.matugenCompleted", {
                mode: String(mode),
                result: String(result)
            });
        }
    }

    Connections {
        target: I18n
        enabled: root.active

        function onPluginTranslationsChanged() {
            for (const pluginId in root.sessions)
                root.sessions[pluginId].send("translations", root._translations(root.sessions[pluginId]));
        }
    }
}
