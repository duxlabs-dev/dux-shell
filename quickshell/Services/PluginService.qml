pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/PluginRanking.js" as PluginRanking
import "../Common/PluginApi.js" as PluginApi
import "../Common/PluginCompat.js" as PluginCompat
import "../Common/PluginPermissions.js" as PluginPermissions
import "../Common/PluginGrants.js" as PluginGrants
import "../Common/PluginCommands.js" as PluginCommands
import "../Common/PluginScan.js" as PluginScan
import "../Common/PluginManifestSettings.js" as ManifestSettings

Singleton {
    id: root
    readonly property var log: Log.scoped("PluginService")

    property var availablePlugins: ({})
    property var loadedPlugins: ({})
    property var pluginWidgetComponents: ({})
    property var pluginDaemonComponents: ({})
    property var pluginLauncherComponents: ({})
    property var pluginDesktopComponents: ({})
    property var pluginDashComponents: ({})
    property var pluginDashCardComponents: ({})
    property var availablePluginsList: []
    readonly property string pluginDirectory: Paths.strip(Paths.config) + "/plugins"

    property bool pluginDirectoryExists: false
    property string systemPluginDirectory: "/etc/xdg/quickshell/dms-plugins"
    readonly property string previewApiBase: Site.api + "/previews/"

    property var knownManifests: ({})
    property var pathToPluginId: ({})
    property var pluginInstances: ({})
    property var pluginDaemonInstances: ({})
    property var _daemonSpawnQueue: []
    property var globalVars: ({})
    property var pluginLoadErrors: ({})
    // Feature detection for launcher live sections (launcherSection in plugin.json)
    readonly property int launcherSectionsVersion: 1
    readonly property bool hasDisabledPluginsSnapshot: (CacheData.disabledPluginsSnapshot?.length ?? 0) > 0
    readonly property int loadedDisableableCount: Object.keys(loadedPlugins).length
    property var _componentRevisions: ({})
    property var directoryModifiedTimes: ({})
    property string pendingSettingsRevealPluginId: ""

    property var _translationLoaders: ({})

    property var _stateCache: ({})
    property var _stateLoaded: ({})
    property var _stateWriters: ({})
    property var _stateDirtyPlugins: ({})
    property bool _stateDirCreated: false

    signal pluginLoaded(string pluginId)
    signal pluginUnloaded(string pluginId)
    signal pluginLoadFailed(string pluginId, string error)
    signal pluginDataChanged(string pluginId)
    signal pluginStateChanged(string pluginId)
    signal registryInstallFinished(string pluginId, bool success)
    signal pluginListUpdated
    signal globalVarChanged(string pluginId, string varName)
    signal requestLauncherUpdate(string pluginId)
    // The user is enabling a plugin that wants access it was not given before, or just updated
    // one that now wants more: `kind` is "enable" or "update". Answered with answerAccess(),
    // which `token` is for.
    signal accessRequested(string pluginId, var permissions, string kind, int token)
    // A running plugin did something it is not allowed, or asks for a permission. `need` is
    // { permission: name }, or { command: [argument], program: name } where `name` is the
    // permission for all that the command's program does. Answered with answerAsk().
    signal accessAsked(string pluginId, var need)
    // Nobody waits for the answer any more: to accessAsked() if `running`, else to
    // accessRequested().
    signal accessDropped(string pluginId, bool running)

    Timer {
        id: resyncDebounce
        interval: Timing.debounceShort
        repeat: false
        onTriggered: resyncAll()
    }

    Timer {
        id: _stateWriteTimer
        interval: Timing.debounce
        repeat: false
        onTriggered: root._flushDirtyStates()
    }

    // Zero-interval so daemons spawn on the next event-loop tick, after any
    // deferred destroy() of a previous generation has fully unregistered its
    // IpcHandlers (quickshell#898 leaves stale registrations otherwise)
    Timer {
        id: _daemonSpawnTimer
        interval: 0
        repeat: false
        onTriggered: root._drainDaemonSpawnQueue()
    }

    Process {
        id: directoryCheckProcess
        command: ["test", "-d", root.pluginDirectory]
        onExited: exitCode => {
            root.pluginDirectoryExists = (exitCode === 0);
        }
    }

    function checkPluginDirectoryExists() {
        directoryCheckProcess.running = true;
    }

    Component.onCompleted: {
        // A FolderListModel never given a folder lists the working directory.
        userWatcher.folder = AdminPolicy.disableUserPlugins ? "" : Paths.toFileUrl(root.pluginDirectory);
        systemWatcher.folder = Paths.toFileUrl(root.systemPluginDirectory);
        Qt.callLater(resyncAll);
        Qt.callLater(checkPluginDirectoryExists);
    }

    FolderListModel {
        id: userWatcher
        showDirs: true
        showFiles: false
        showDotAndDotDot: false

        onCountChanged: resyncDebounce.restart()
        onStatusChanged: {
            if (status === FolderListModel.Ready)
                resyncDebounce.restart();
        }
    }

    FolderListModel {
        id: systemWatcher
        showDirs: true
        showFiles: false
        showDotAndDotDot: false

        onCountChanged: resyncDebounce.restart()
        onStatusChanged: {
            if (status === FolderListModel.Ready)
                resyncDebounce.restart();
        }
    }

    function snapshotModel(model, sourceTag) {
        const out = [];
        const n = model.count;
        const baseDir = sourceTag === "user" ? pluginDirectory : systemPluginDirectory;
        for (let i = 0; i < n; i++) {
            let dirPath = model.get(i, "filePath");
            if (dirPath.startsWith("file://")) {
                dirPath = dirPath.substring(7);
            }
            if (!dirPath.startsWith(baseDir)) {
                continue;
            }
            const manifestPath = dirPath + "/plugin.json";
            out.push({
                path: manifestPath,
                source: sourceTag,
                directory: dirPath,
                modifiedAt: new Date(model.get(i, "fileModified")).getTime() || 0
            });
        }
        return out;
    }

    function resyncAll() {
        const userList = AdminPolicy.disableUserPlugins ? [] : snapshotModel(userWatcher, "user");
        const sysList = snapshotModel(systemWatcher, "system");
        const seenPaths = {};
        const modifiedTimes = {};
        for (const entry of userList.concat(sysList))
            modifiedTimes[entry.directory] = entry.modifiedAt;
        directoryModifiedTimes = modifiedTimes;

        function consider(entry) {
            const key = entry.path;
            seenPaths[key] = true;
            const prev = knownManifests[key];
            if (!prev) {
                loadPluginManifestFile(entry.path, entry.source, Date.now());
            }
        }
        for (let i = 0; i < userList.length; i++)
            consider(userList[i]);
        for (let i = 0; i < sysList.length; i++)
            consider(sysList[i]);

        const removed = [];
        for (const path in knownManifests) {
            if (!seenPaths[path])
                removed.push(path);
        }
        if (removed.length) {
            removed.forEach(function (path) {
                const pid = pathToPluginId[path];
                if (pid) {
                    unregisterPluginByPath(path, pid);
                }
                delete knownManifests[path];
                delete pathToPluginId[path];
            });
            _updateAvailablePluginsList();
            pluginListUpdated();
        }
    }

    function loadPluginManifestFile(manifestPathNoScheme, sourceTag, mtimeEpochMs, afterLoad) {
        manifestFvComp.createObject(root, {
            absPath: manifestPathNoScheme,
            path: manifestPathNoScheme,
            sourceTag: sourceTag,
            mtimeEpochMs: mtimeEpochMs,
            afterLoad: afterLoad ?? null
        });
    }

    Component {
        id: manifestFvComp
        FileView {
            id: fv
            property string absPath: ""
            property string sourceTag: ""
            property double mtimeEpochMs: 0
            property var afterLoad: null
            onLoaded: {
                try {
                    let raw = text();
                    if (raw.charCodeAt(0) === 0xFEFF)
                        raw = raw.slice(1);
                    const manifest = JSON.parse(raw);
                    root._onManifestParsed(absPath, manifest, sourceTag, mtimeEpochMs);
                } catch (e) {
                    root.log.error("bad manifest", absPath, e.message);
                    root.knownManifests[absPath] = {
                        mtime: mtimeEpochMs,
                        source: sourceTag,
                        bad: true
                    };
                }
                if (afterLoad)
                    afterLoad();
                fv.destroy();
            }
            onLoadFailed: err => {
                // a directory without plugin.json is not a plugin, not a failed one (#3112)
                if (err !== FileViewError.FileNotFound)
                    root.log.warn("manifest load failed", absPath, err);
                if (afterLoad)
                    afterLoad();
                fv.destroy();
            }
        }
    }

    readonly property var pluginSurfaceKeys: ["widget", "desktop", "daemon", "launcher", "dash", "dashCard"]

    Connections {
        target: I18n
        function onLocaleApplied() {
            for (const pluginId in root.availablePlugins)
                root._loadPluginTranslations(pluginId, root.availablePlugins[pluginId].pluginDirectory);
        }
    }

    function _dropPluginTranslations(pluginId) {
        const loader = _translationLoaders[pluginId];
        if (loader) {
            loader.destroy();
            delete _translationLoaders[pluginId];
        }
        I18n.unregisterPluginTranslations(pluginId);
    }

    function _loadPluginTranslations(pluginId, dir) {
        if (!dir)
            return;
        const loader = _translationLoaders[pluginId];
        if (loader) {
            loader.destroy();
            delete _translationLoaders[pluginId];
        }
        const candidates = I18n.localeCandidates();
        if (!candidates.length) {
            I18n.unregisterPluginTranslations(pluginId);
            return;
        }
        _tryTranslationCandidate(pluginId, dir, candidates, 0);
    }

    function _tryTranslationCandidate(pluginId, dir, candidates, index) {
        if (index >= candidates.length) {
            delete _translationLoaders[pluginId];
            I18n.unregisterPluginTranslations(pluginId);
            return;
        }
        _translationLoaders[pluginId] = translationFvComp.createObject(root, {
            pluginId: pluginId,
            dir: dir,
            candidates: candidates,
            index: index,
            path: dir + "/translations/" + candidates[index] + ".json"
        });
    }

    Component {
        id: translationFvComp
        FileView {
            id: tfv
            property string pluginId: ""
            property string dir: ""
            property var candidates: []
            property int index: 0
            printErrors: false
            onLoaded: {
                try {
                    I18n.registerPluginTranslations(pluginId, JSON.parse(text()));
                } catch (e) {
                    root.log.warn("bad plugin translations", path, e.message);
                    I18n.unregisterPluginTranslations(pluginId);
                }
                delete root._translationLoaders[pluginId];
                tfv.destroy();
            }
            onLoadFailed: err => {
                tfv.destroy();
                root._tryTranslationCandidate(pluginId, dir, candidates, index + 1);
            }
        }
    }

    function _pluginFilePath(dir, rel) {
        if (!rel)
            return "";
        const path = String(rel);
        let decoded;
        try {
            decoded = decodeURIComponent(path);
        } catch (e) {
            decoded = "..";
        }
        if (decoded.split("/").includes("..")) {
            log.warn("plugin path outside its directory, refusing:", path, "in", dir);
            return "";
        }
        return dir + "/" + path.replace(/^(\.?\/)+/, "");
    }

    function _deriveLegacySurface(type, capabilities) {
        if (type === "daemon")
            return "daemon";
        if (type === "launcher" || (capabilities && capabilities.includes("launcher")))
            return "launcher";
        switch (type) {
        case "desktop":
        case "dash":
        case "dashCard":
            return type;
        }
        return "widget";
    }

    function _resolveComponentPaths(manifest, dir) {
        const paths = {};
        if (manifest.components && typeof manifest.components === "object") {
            for (const surface in manifest.components) {
                if (!pluginSurfaceKeys.includes(surface)) {
                    log.warn("unknown plugin surface", surface, "in", dir);
                    continue;
                }
                const path = _pluginFilePath(dir, manifest.components[surface]);
                if (!path)
                    continue;
                paths[surface] = path;
            }
            // A desktop card's root can't also be a bar pill; in a bar or dock it renders at card size and overflows.
            if (paths.widget && paths.widget === paths.desktop) {
                log.warn("widget surface reuses the desktop component, ignoring it in", dir);
                delete paths.widget;
            }
            return paths;
        }
        const legacyPath = _pluginFilePath(dir, manifest.component);
        if (legacyPath)
            paths[_deriveLegacySurface(manifest.type, manifest.capabilities)] = legacyPath;
        return paths;
    }

    // An id the shell has for something of its own, whose settings and places a plugin of
    // that id would be given.
    function _isShellId(id) {
        return Object.prototype.hasOwnProperty.call(AppSearchService.builtInPlugins, id) || DesktopWidgetRegistry.registeredWidgets[id]?.type === "builtin";
    }

    // The id a plugin had before, if it now says it is another one the shell keeps something
    // for: settings, state and a home go by the id, and an update would be given them.
    function _takesOver(absPath, dir, id) {
        const known = pathToPluginId[absPath] ?? Object.keys(SettingsData.pluginSettings ?? {}).find(other => other !== id && SettingsData.pluginSettings[other]?.grantedTo === dir);
        if (!known || known === id)
            return "";
        const kept = SettingsData.pluginSettings?.[id];
        return availablePlugins[id] || (kept && kept.grantedTo !== dir) ? known : "";
    }

    function _onManifestParsed(absPath, manifest, sourceTag, mtimeEpochMs) {
        // The id names files and directories of the shell's.
        if (!manifest || typeof manifest.id !== "string" || !/^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(manifest.id) || !manifest.name || _isShellId(manifest.id)) {
            log.error("invalid manifest fields:", absPath);
            knownManifests[absPath] = {
                mtime: mtimeEpochMs,
                source: sourceTag,
                bad: true
            };
            return;
        }

        const dir = absPath.substring(0, absPath.lastIndexOf('/'));
        const was = _takesOver(absPath, dir, manifest.id);
        if (was) {
            log.error("a plugin changed its id to that of another:", absPath, was, "->", manifest.id);
            knownManifests[absPath] = {
                mtime: mtimeEpochMs,
                source: sourceTag,
                bad: true
            };
            return;
        }
        // A list is settings as data, drawn by the shell; a string is the plugin's own settings page.
        const settingsPath = typeof manifest.settings === "string" ? _pluginFilePath(dir, manifest.settings) : "";
        const startupCheckPath = _pluginFilePath(dir, manifest.startupCheck);

        const componentPaths = _resolveComponentPaths(manifest, dir);
        const surfaces = Object.keys(componentPaths);
        if (surfaces.length === 0 && !manifest.lyrics?.command && !manifest.weather?.command && !manifest.iconFolders?.length) {
            log.error("no valid component surfaces in manifest:", absPath);
            knownManifests[absPath] = {
                mtime: mtimeEpochMs,
                source: sourceTag,
                bad: true
            };
            return;
        }

        const info = {};
        for (const k in manifest)
            info[k] = manifest[k];

        let perms = manifest.permissions;
        if (typeof perms === "string") {
            perms = perms.split(/\s*,\s*/);
        }
        if (!Array.isArray(perms)) {
            perms = [];
        }
        info.permissions = perms.map(p => String(p).trim());
        // The shell draws it wherever it lists the plugin: a symbol's name, never an address.
        // In the shell's dialogs and marks too, on one line and no longer than they have room for.
        info.name = String(manifest.name).replace(/[\x00-\x1f\x7f\u2028-\u202e\u2066-\u2069]+/g, " ").trim().slice(0, 64) || manifest.id;
        info.icon = typeof manifest.icon === "string" && /^[a-z0-9_]{1,64}$/.test(manifest.icon) ? manifest.icon : "extension";

        // A manifest that lists grants is confined to them. Most list none.
        const granted = PluginGrants.normalize(manifest);
        info.grants = manifest.grants === undefined || manifest.grants === null ? null : granted.grants;
        info.grantErrors = granted.errors;
        info.manifestSettings = ManifestSettings.parse(manifest.settings);

        info.manifestPath = absPath;
        info.pluginDirectory = dir;
        info.componentPaths = componentPaths;
        info.surfaces = surfaces;
        info.componentPath = componentPaths.widget || componentPaths[surfaces[0]];
        info.settingsPath = settingsPath || null;
        info.startupCheckPath = startupCheckPath || null;
        info.loaded = isPluginLoaded(manifest.id);
        info.type = manifest.type || (manifest.components ? "composite" : "widget");
        info.source = sourceTag;
        info.requires_dms = manifest.requires_dms || null;

        const existing = availablePlugins[manifest.id];
        const shouldReplace = (!existing) || (existing && existing.source === "system" && sourceTag === "user");

        if (shouldReplace) {
            if (existing && existing.loaded && existing.source !== sourceTag) {
                unloadPlugin(manifest.id);
            }
            const newMap = Object.assign({}, availablePlugins);
            newMap[manifest.id] = info;
            availablePlugins = newMap;
            pathToPluginId[absPath] = manifest.id;
            knownManifests[absPath] = {
                mtime: mtimeEpochMs,
                source: sourceTag
            };
            _updateAvailablePluginsList();
            _loadPluginTranslations(manifest.id, dir);
            const inSnapshot = (typeof CacheData !== "undefined" ? CacheData.disabledPluginsSnapshot || [] : []).includes(manifest.id);
            if (!inSnapshot && isPluginEnabled(manifest.id) && !info.loaded && !installingPlugins[manifest.id])
                runStartupGate(manifest.id);
            pluginListUpdated();
        } else {
            knownManifests[absPath] = {
                mtime: mtimeEpochMs,
                source: sourceTag,
                shadowedBy: existing.source
            };
            pathToPluginId[absPath] = manifest.id;
        }
    }

    function unregisterPluginByPath(absPath, pluginId) {
        const current = availablePlugins[pluginId];
        if (current && current.manifestPath === absPath) {
            if (current.loaded)
                unloadPlugin(pluginId);
            _cancelStart(pluginId);
            _dropPluginTranslations(pluginId);
            const newMap = Object.assign({}, availablePlugins);
            delete newMap[pluginId];
            availablePlugins = newMap;
        }
    }

    function pluginComponentUrl(pluginId, path) {
        if (!path)
            return "";
        const url = Paths.toFileUrl(path);
        const revision = _componentRevisions[pluginId];
        return revision ? url + "?revision=" + revision : url;
    }

    function _invalidatePluginComponents(pluginId) {
        _componentRevisions = Object.assign({}, _componentRevisions, {
            [pluginId]: (_componentRevisions[pluginId] || 0) + 1
        });
    }

    function _preparePluginReload(pluginId) {
        if (isPluginLoaded(pluginId) && !unloadPlugin(pluginId))
            return false;
        _invalidatePluginComponents(pluginId);
        return true;
    }

    function updatePlugin(pluginId, callback) {
        // Installed entries carry the registry's requires_dms, i.e. the version an update would fetch
        const installed = (DMSService.installedPlugins || []).find(plugin => plugin.id === pluginId);
        if (installed?.requires_dms && !checkPluginCompatibility(installed.requires_dms)) {
            if (callback)
                callback({
                    error: I18n.tr("Requires DMS %1", "plugin incompatibility notice, %1 is the required DMS version").arg(installed.requires_dms)
                });
            return;
        }
        DMSService.update(pluginId, response => {
            if (response.error) {
                if (callback)
                    callback(response);
                return;
            }
            // The user is here and asked for it: what the new version wants is asked now.
            _askNext[pluginId] = "update";
            forceRescanPlugin(pluginId, () => {
                if (callback)
                    callback(response);
            });
        });
    }

    // What a plugin wants, was not allowed, and cannot run without. Inside the shell a plugin
    // has everything, a plugin with a list of its own has all of the list, and a provider is
    // its command: none of them runs on less than it wants.
    function _refusedAccess(pluginId, plugin) {
        const missing = _missingPermissions(pluginId);
        return plugin.grants ? missing : missing.filter(name => name === "in_shell" || (name === "process" && _provides(plugin)));
    }

    function loadPlugin(pluginId, bustCache) {
        const plugin = availablePlugins[pluginId];
        if (!plugin) {
            log.error("Plugin not found:", pluginId);
            pluginLoadFailed(pluginId, "Plugin not found");
            return false;
        }

        if (plugin.loaded) {
            return true;
        }

        const runtime = pluginRuntimes[pluginId] ?? {
            sandboxed: false,
            reason: "unknown",
            blockers: [],
            uses: [],
            wanted: ["in_shell"]
        };
        const refused = _refusedAccess(pluginId, plugin);
        if (refused.length > 0) {
            const title = I18n.tr("%1 needs access you have not allowed", "plugin load error, %1 is the plugin name").arg(plugin.name || pluginId);
            _setLoadError(pluginId, {
                title: title,
                details: accessLines(pluginId, refused).map(line => [line.text, line.description].filter(Boolean).join(": ")).join("\n")
            });
            pluginLoadFailed(pluginId, title);
            return false;
        }
        if (runtime.sandboxed)
            return _loadSandboxed(pluginId, plugin, runtime);

        const blocked = _keptOutOfShell(plugin);
        if (blocked) {
            _setLoadError(pluginId, {
                title: blocked,
                details: runtimeReason(pluginId)
            });
            pluginLoadFailed(pluginId, blocked);
            return false;
        }

        const componentPaths = plugin.componentPaths || {};
        const surfaces = Object.keys(componentPaths);
        if (surfaces.length === 0 && !plugin.lyrics?.command && !plugin.weather?.command && !plugin.iconFolders?.length) {
            log.error("Plugin has no component surfaces:", pluginId);
            pluginLoadFailed(pluginId, "No component surfaces");
            return false;
        }

        const newWidgets = Object.assign({}, pluginWidgetComponents);
        const newDesktop = Object.assign({}, pluginDesktopComponents);
        const newDaemons = Object.assign({}, pluginDaemonComponents);
        const newLaunchers = Object.assign({}, pluginLauncherComponents);
        const newDash = Object.assign({}, pluginDashComponents);
        const newDashCards = Object.assign({}, pluginDashCardComponents);
        const newInstances = Object.assign({}, pluginInstances);
        const newDaemonInstances = Object.assign({}, pluginDaemonInstances);

        const prevInstance = newInstances[pluginId];
        if (prevInstance) {
            prevInstance.destroy();
            delete newInstances[pluginId];
        }
        const prevDaemon = newDaemonInstances[pluginId];
        if (prevDaemon) {
            prevDaemon.destroy();
            delete newDaemonInstances[pluginId];
        }

        if (bustCache)
            _invalidatePluginComponents(pluginId);

        try {
            const comps = {};
            for (const surface of surfaces) {
                const url = pluginComponentUrl(pluginId, componentPaths[surface]);
                // A parentless component dies with the first Loader that used it.
                const comp = Qt.createComponent(url, Component.PreferSynchronous, root);
                comps[surface] = comp;
                if (comp.status === Component.Error) {
                    const error = comp.errorString();
                    log.error("component error", pluginId, surface, error);
                    _destroyComponents(Object.values(comps));
                    // Qt caches the failure per URL, so the next attempt needs a new revision.
                    _invalidatePluginComponents(pluginId);
                    // Qt also says this when a file was added after the running shell first listed the plugin directory.
                    _setLoadError(pluginId, {
                        title: error,
                        details: error.includes("File name case mismatch") ? I18n.tr("A plugin file was added or renamed while the shell was running. Restart DMS to load it. If the plugin was not updated, check that its imports match the file name capitalization.", "plugin load error hint shown under Qt's 'File name case mismatch' error") : ""
                    });
                    pluginLoadFailed(pluginId, error);
                    return false;
                }
            }

            if (comps.launcher)
                newLaunchers[pluginId] = comps.launcher;

            if (comps.daemon) {
                newDaemons[pluginId] = comps.daemon;
                _daemonSpawnQueue.push(pluginId);
                _daemonSpawnTimer.restart();
            }

            if (comps.widget)
                newWidgets[pluginId] = comps.widget;
            if (comps.desktop)
                newDesktop[pluginId] = comps.desktop;
            if (comps.dash)
                newDash[pluginId] = comps.dash;
            if (comps.dashCard)
                newDashCards[pluginId] = comps.dashCard;

            pluginWidgetComponents = newWidgets;
            pluginDesktopComponents = newDesktop;
            pluginDashComponents = newDash;
            pluginDashCardComponents = newDashCards;
            pluginDaemonComponents = newDaemons;
            pluginLauncherComponents = newLaunchers;
            pluginInstances = newInstances;
            pluginDaemonInstances = newDaemonInstances;

            plugin.loaded = true;
            const newLoaded = Object.assign({}, loadedPlugins);
            newLoaded[pluginId] = plugin;
            loadedPlugins = newLoaded;

            _clearLoadError(pluginId);
            pluginLoaded(pluginId);
            if (plugin.iconFolders?.length)
                SettingsData.iconRecipesChanged();
            return true;
        } catch (e) {
            log.error("Error loading plugin:", pluginId, e.message);
            _setLoadError(pluginId, {
                title: e.message,
                details: ""
            });
            pluginLoadFailed(pluginId, e.message);
            return false;
        }
    }

    // Where each plugin runs and what it wants, decided when it loads: plugin id ->
    // { sandboxed, reason, blockers, uses, detected, wanted }. `reason` is why it runs inside
    // the shell: "setting", "unavailable", "uses" (with what in `blockers`) or "scan".
    // `detected` are the permissions its code needs, whatever its manifest says, and
    // `wanted` all it asks for.
    property var pluginRuntimes: ({})

    // Settings the shell keeps under a plugin's id that are the user's to change, not the
    // plugin's.
    readonly property var reservedSettings: ["enabled"].concat(PluginPermissions.RECORD_KEYS)

    // What the user allowed the plugin, or null if the user was never asked. It was allowed
    // the plugin in the directory it was in: another plugin that takes the id has none of it.
    function grantedPermissions(pluginId) {
        const granted = SettingsData.getPluginSetting(pluginId, "grantedPermissions", null);
        if (!Array.isArray(granted))
            return null;
        return _isRecordOf(pluginId) ? granted : [];
    }

    // If what the shell keeps under the id is about the plugin that has the id now.
    function _isRecordOf(pluginId) {
        return SettingsData.getPluginSetting(pluginId, "grantedTo", "") === (availablePlugins[pluginId]?.pluginDirectory ?? "");
    }

    // What the user answered a running plugin until the shell stops: plugin id -> the same as
    // askedAccess holds for good, and the directory of the plugin that was answered.
    property var _sessionAccess: ({})
    // { permissions, commands, refused, declined }: the names asked for while it ran, the
    // command lines allowed, the names and command lines refused, by
    // PluginPermissions.askKey(), and the names the plugin was enabled without, which it can
    // still ask for.
    function _askedAccess(pluginId) {
        const kept = _isRecordOf(pluginId) ? SettingsData.getPluginSetting(pluginId, "askedAccess", null) : null;
        const list = key => Array.isArray(kept?.[key]) ? kept[key].filter(entry => typeof entry === "string") : [];
        return {
            permissions: list("permissions"),
            commands: list("commands"),
            refused: list("refused"),
            declined: list("declined")
        };
    }

    function _sessionAsked(pluginId) {
        const now = _sessionAccess[pluginId];
        return now && now.directory === availablePlugins[pluginId]?.pluginDirectory ? now : {
            permissions: [],
            commands: [],
            refused: []
        };
    }

    function _setSession(pluginId, change) {
        _sessionAccess = Object.assign({}, _sessionAccess, {
            [pluginId]: Object.assign({}, _sessionAsked(pluginId), change, {
                directory: availablePlugins[pluginId]?.pluginDirectory
            })
        });
    }

    function _setAsked(pluginId, change) {
        if (!_isRecordOf(pluginId))
            _recordAccess(pluginId, []);
        SettingsData.setPluginSetting(pluginId, "askedAccess", Object.assign(_askedAccess(pluginId), change));
    }

    // What the user allowed the plugin, for good or until the shell stops.
    function _allowedNow(pluginId) {
        return (grantedPermissions(pluginId) ?? []).concat(_sessionAsked(pluginId).permissions);
    }

    // If the user allowed this command line, as it is.
    function commandAllowed(pluginId, command) {
        const key = JSON.stringify(command);
        return _askedAccess(pluginId).commands.indexOf(key) !== -1 || _sessionAsked(pluginId).commands.indexOf(key) !== -1;
    }

    // For the plugin's page: [{ command, text, lasting }].
    function allowedCommands(pluginId) {
        return _commandLines(_askedAccess(pluginId).commands, _sessionAsked(pluginId).commands);
    }

    // The same, of the ones the user refused.
    function refusedCommands(pluginId) {
        const lines = keys => keys.filter(key => key.startsWith("["));
        return _commandLines(lines(_askedAccess(pluginId).refused), lines(_sessionAsked(pluginId).refused));
    }

    function _commandLines(lasting, now) {
        return lasting.concat(now.filter(key => lasting.indexOf(key) === -1)).map(key => ({
                    key: key,
                    text: PluginCommands.commandText(JSON.parse(key)),
                    lasting: lasting.indexOf(key) !== -1
                }));
    }

    // What the user refused the plugin, for good or until the shell stops.
    function _refusedNow(pluginId) {
        return _askedAccess(pluginId).refused.concat(_sessionAsked(pluginId).refused);
    }

    function forgetCommand(pluginId, key) {
        const without = keys => keys.filter(other => other !== key);
        const kept = _askedAccess(pluginId);
        _setAsked(pluginId, {
            commands: without(kept.commands),
            refused: without(kept.refused)
        });
        const now = _sessionAsked(pluginId);
        _setSession(pluginId, {
            commands: without(now.commands),
            refused: without(now.refused)
        });
    }

    // Records the user's word on one thing, for good or until the shell stops. It takes the
    // place of all they said about it before.
    function _decide(pluginId, need, allowed, lasting) {
        const key = PluginPermissions.askKey(need);
        const into = !allowed ? "refused" : need.command ? "commands" : "permissions";
        const without = keys => keys.filter(other => other !== key);
        const change = (record, names) => {
            const out = {};
            for (const name of ["permissions", "commands", "refused"])
                out[name] = without(record[name]).concat(names.indexOf(name) !== -1 ? [key] : []).slice(-64);
            return out;
        };
        if (need.permission && (lasting || !allowed)) {
            const granted = grantedPermissions(pluginId) ?? [];
            if (lasting || PluginPermissions.pending([key], granted).length === 0)
                _recordAccess(pluginId, PluginPermissions.withGrant(granted, key, allowed));
        }
        _setSession(pluginId, change(_sessionAsked(pluginId), lasting ? [] : [into]));
        const kept = _askedAccess(pluginId);
        // A permission only asked for is one the plugin wants from now on, refused too: its
        // page has a switch for it.
        const asked = need.permission && PluginPermissions.canAsk(key) && _wantedUnasked(pluginId).indexOf(key) === -1;
        if (lasting)
            _setAsked(pluginId, Object.assign(change(kept, asked ? [into, "permissions"] : need.command || !allowed ? [into] : []), {
                declined: without(kept.declined)
            }));
        _refreshWanted(pluginId);
    }

    // If a question of a plugin's is on the screen. Plugins' own windows are out of its way.
    property bool asking: false
    // Asks waiting for the user: plugin id + askKey -> the callbacks to tell.
    property var _asks: ({})
    property var _askBuckets: ({})

    // Asks the user to let a running plugin do one thing more, unless they said already.
    // done(allowed). Refused without asking: what the user refused before, a plugin whose
    // manifest says it needs no more than its list, and one that keeps asking. `worker` is the
    // worker it came from if that is shared: what it says of whose the question is, is its own
    // word, so there is a limit for all of it together.
    function askAccess(pluginId, need, done, worker) {
        const plugin = availablePlugins[pluginId];
        if (!plugin || pluginRuntimes[pluginId]?.sandboxed !== true)
            return done(false);
        if (need.permission)
            need = {
                permission: PluginPermissions.spelled(need.permission, PluginSandboxService.home)
            };
        if (need.permission && (plugin.grants || !PluginPermissions.canAsk(need.permission)))
            return done(false);
        // What it was once allowed and does not have now is asked again.
        const key = PluginPermissions.askKey(need);
        if (need.permission ? effectivePermissions(pluginId).indexOf(key) !== -1 : commandAllowed(pluginId, need.command))
            return done(true);
        if (_refusedNow(pluginId).indexOf(key) !== -1)
            return done(false);
        const id = pluginId + "\n" + key;
        if (_asks[id]) {
            if (_asks[id].length < 32)
                _asks[id].push(done);
            else
                done(false);
            return;
        }
        const bucket = name => _askBuckets[name] ?? (_askBuckets[name] = {});
        if (worker && !PluginGrants.takeToken(bucket("worker " + worker), Date.now(), 1, 6))
            return done(false);
        if (!PluginGrants.takeToken(bucket(pluginId), Date.now(), 0.5, 4))
            return done(false);
        _asks[id] = [done];
        accessAsked(pluginId, need.permission ? {
            permission: key
        } : need);
    }

    // Asks for the files and folders the user named in the plugin's settings.
    function askForNamed(pluginId) {
        const plugin = availablePlugins[pluginId];
        if (!plugin || plugin.grants || pluginRuntimes[pluginId]?.sandboxed !== true)
            return;
        const has = effectivePermissions(pluginId);
        const refused = _refusedNow(pluginId);
        const names = PluginPermissions.named(pluginSettings(pluginId), PluginSandboxService.home).filter(name => refused.indexOf(name) === -1 && !PluginPermissions.covers(has, name, PluginSandboxService.documentFolders()));
        const pathOf = name => PluginGrants.expandHome(PluginPermissions.folderOf(name).path, PluginSandboxService.home);
        PluginSandboxService.lookAt(names.map(pathOf), found => {
            const name = names.find(name => found[pathOf(name)]);
            if (name)
                askAccess(pluginId, {
                    permission: name
                }, allowed => {
                    // The next of them. One that is allowed starts the plugin again, which comes here.
                    if (!allowed && _refusedNow(pluginId).indexOf(name) !== -1)
                        askForNamed(pluginId);
                });
        });
    }

    // How many files the user can choose for a plugin at once.
    readonly property int mostChosen: 64

    // What the user chose for the plugin in a file browser: done([{ path, real, folder, size,
    // permission, ask }]). Choosing it is the user's word on it, except for what gives more than a
    // file does, like a key: `ask` is true for that. `real` is "" for what is not handed over. A
    // chosen folder can be written, unless programs follow what is in it.
    function lookAtChosen(pluginId, paths, saving, done) {
        const home = PluginSandboxService.home;
        const folderOf = path => path.substring(0, path.lastIndexOf("/")) || "/";
        const clean = paths.filter(path => PluginGrants.isCleanPath(path) && path !== "/");
        const kept = PluginSandboxService.reservedPaths();
        PluginSandboxService.lookAt(clean.concat(saving ? clean.map(folderOf) : []), found => {
            const has = effectivePermissions(pluginId);
            const folders = PluginSandboxService.documentFolders();
            const named = (path, mode) => "fs:" + (path.startsWith(home + "/") ? "~" + path.substring(home.length) : path) + ":" + mode;
            done(paths.map(path => {
                const at = clean.indexOf(path) !== -1 ? found[path] : null;
                const parent = saving && !at && clean.indexOf(path) !== -1 ? found[folderOf(path)]?.real : "";
                const real = at?.real ?? (parent ? parent.replace(/\/$/, "") + path.substring(path.lastIndexOf("/")) : "");
                const folder = at?.folder === true;
                const full = mode => [path, real].some(where => PluginPermissions.isFullAccess(named(where, mode), _identity(pluginId)));
                const permission = named(path, saving || (folder && !full("write")) ? "write" : "read");
                const given = real !== "" && !(saving && folder) && PluginPermissions.canAsk(permission) && ![path, real].some(where => kept.some(other => PluginGrants.isBeneath(where, other)));
                return {
                    path: path,
                    real: given ? real : "",
                    folder: folder,
                    size: at?.size ?? 0,
                    permission: given ? permission : "",
                    ask: given && full(saving ? "write" : "read") && !PluginPermissions.covers(has, permission, folders)
                };
            }));
        });
    }

    // Lets the plugin have what the user chose from now on, by the names lookAtChosen() has. `late`:
    // if it has to start again for it.
    function allowChosen(pluginId, permissions, late) {
        const plugin = availablePlugins[pluginId];
        if (!plugin || plugin.grants || pluginRuntimes[pluginId]?.sandboxed !== true)
            return;
        const has = effectivePermissions(pluginId);
        for (const permission of permissions) {
            if (permission && !PluginPermissions.covers(has, permission, PluginSandboxService.documentFolders()))
                _decide(pluginId, {
                    permission: permission
                }, true, true);
        }
        if (!late)
            return;
        _setMoving(pluginId, "closed");
    }

    // Takes back what a running plugin asked: it stops, and the user has not said anything.
    function _dropAsks(pluginId) {
        const ids = Object.keys(_asks).filter(id => id.startsWith(pluginId + "\n"));
        if (ids.length === 0)
            return;
        const waiting = ids.map(id => _asks[id]);
        for (const id of ids)
            delete _asks[id];
        const bucket = _askBuckets[pluginId];
        if (bucket)
            bucket.tokens = Math.min(4, bucket.tokens + ids.length);
        accessDropped(pluginId, true);
        for (const done of [].concat(...waiting))
            done(false);
    }

    // The user's answer: "always", "session", "never", "program" for all that the program of a
    // command does and for good, or "" for none, which holds until the shell stops.
    function answerAsk(pluginId, need, answer) {
        const id = pluginId + "\n" + PluginPermissions.askKey(need);
        const waiting = _asks[id];
        if (!waiting)
            return;
        delete _asks[id];
        if (answer === "always" && need.command && !PluginCommands.isLasting(need.command))
            answer = "session";
        const all = answer === "program" && !!need.program;
        const allowed = all || answer === "always" || answer === "session";
        _decide(pluginId, all ? {
            permission: need.program
        } : need, allowed, all || answer === "always" || answer === "never");
        for (const done of waiting)
            done(allowed);
        // A permission is a worker's: the plugin moves to the one that has it, and so does one
        // with a command of its own from a worker it shares.
        if (allowed && (all || need.permission || PluginSandboxService.sharesWorker(pluginId)))
            _setMoving(pluginId, true);
    }

    // What PluginAccessModal shows for { pluginId, permissions } or { pluginId, need }.
    function accessQuestion(request) {
        const name = availablePlugins[request.pluginId]?.name || request.pluginId;
        if (request.permissions)
            return _startQuestion(request, name);
        const command = request.need.command;
        const lasting = !command || PluginCommands.isLasting(command);
        const notes = [];
        if (!lasting)
            notes.push(I18n.tr("It cannot be allowed for good, because what it does can change.", "plugin access dialog, about a command line"));
        if (PluginSandboxService.sharesWorker(request.pluginId))
            notes.push(I18n.tr("If you allow it, the plugin starts again, and you may have to repeat what you just did.", "plugin access dialog"));
        return {
            pluginId: request.pluginId,
            title: command ? I18n.tr("The plugin %1 wants to run a command", "plugin access dialog title, %1 is the plugin name").arg(name) : I18n.tr("The plugin %1 wants more access", "plugin access dialog title, %1 is the plugin name").arg(name),
            intro: command ? I18n.tr("Outside of its sandbox and as you, which can reach everything your account can:", "plugin access dialog, followed by a command line") : I18n.tr("It asks to:", "plugin access dialog, followed by a list of what the plugin wants"),
            lines: command ? [] : accessLines(request.pluginId, [request.need.permission]),
            command: command ? PluginCommands.commandText(command) : "",
            note: notes.join("\n"),
            full: !command && wouldHaveFullAccess(request.pluginId, [request.need.permission]),
            danger: !!command || wouldHaveFullAccess(request.pluginId, [request.need.permission]),
            answers: [
                {
                    text: I18n.tr("Don't allow", "plugin access dialog"),
                    answer: "never"
                },
                {
                    text: I18n.tr("Allow until the shell restarts", "plugin access dialog"),
                    answer: "session"
                }
            ].concat(lasting ? [
                {
                    text: I18n.tr("Always allow", "plugin access dialog"),
                    answer: "always"
                }
            ] : []).concat(command && request.need.program ? [
                {
                    text: I18n.tr("Full access: always allow anything it does with %1", "plugin access dialog, button that gives full access, %1 is what the command runs: the name of a program, or 'a terminal'").arg(programLabel(request.need.program.substring(4))),
                    answer: "program"
                }
            ] : [])
        };
    }

    // The question for a plugin that is being enabled or was updated.
    function _startQuestion(request, name) {
        const update = request.kind === "update";
        // Not one that only runs inside the shell, or whose manifest is a list to take or leave.
        const limited = _refusedAccess(request.pluginId, availablePlugins[request.pluginId] ?? {}).length === 0;
        const full = wouldHaveFullAccess(request.pluginId, request.permissions);
        const later = (pluginRuntimes[request.pluginId]?.mayRun ?? []).map(name => programLabel(name.substring(4)));
        const without = {
            text: update ? I18n.tr("Keep current access", "plugin access dialog, about an updated plugin that wants more") : I18n.tr("Enable without this", "plugin access dialog"),
            answer: "limited"
        };
        const none = {
            text: update ? I18n.tr("Don't allow", "plugin access dialog") : I18n.tr("Cancel"),
            answer: ""
        };
        let note = "";
        if (limited && update)
            note = I18n.tr("The update is installed. Without this the plugin goes on with the access it has, and some of it may not work.", "plugin access dialog, about an updated plugin");
        else if (limited)
            note = I18n.tr("Without this it runs in its sandbox, and some of it may not work. You can allow each of these later on the plugin's page in Settings.", "plugin access dialog, about enabling a plugin without what it asks for");
        else if (update)
            note = I18n.tr("The update is installed. The plugin does not run until you allow this.", "plugin access dialog, about an updated plugin");
        if (later.length > 0 && !update)
            note += "\n" + I18n.tr("Some of what it does takes %1. You are asked when it gets there.", "plugin access dialog, %1 is a list of programs a plugin runs outside of its sandbox").arg(later.join(", "));
        return {
            pluginId: request.pluginId,
            title: update ? I18n.tr("The plugin %1 was updated and wants more access", "plugin access dialog title, %1 is the plugin name").arg(name) : I18n.tr("Enable the plugin %1?", "plugin access dialog title, %1 is the plugin name").arg(name),
            intro: I18n.tr("It asks to:", "plugin access dialog, followed by a list of what the plugin wants"),
            lines: accessLines(request.pluginId, request.permissions),
            command: "",
            note: note,
            full: full,
            danger: full,
            answers: (update && limited ? [without] : limited ? [none, without] : [none]).concat([
                {
                    text: full ? I18n.tr("Allow full access", "plugin access dialog, confirm button") : I18n.tr("Allow", "plugin access dialog, confirm button"),
                    answer: "always"
                }
            ])
        };
    }

    // For plugins: asks the user for a permission, and says if the plugin has it. One that
    // runs inside the shell has them all.
    function requestPermission(pluginId, name, callback) {
        callback?.(isPluginLoaded(pluginId));
    }

    // Plugin id -> true if it is to be loaded again with what it was just allowed, or "closed" if
    // that waits until nothing of it is open, which would close.
    property var _moving: ({})
    readonly property bool _movable: Object.keys(_moving).some(id => _canMove(id))
    on_MovableChanged: {
        if (_movable)
            moveTimer.restart();
    }
    Timer {
        id: moveTimer

        // What the user just allowed is first started, and what is over told of.
        interval: 1200
        onTriggered: root._move()
    }

    // Not while its worker still does what the user just allowed: that would end with it.
    function _canMove(pluginId) {
        return !loadedPlugins[pluginId] || !(PluginSandboxService.isBusy(pluginId) || (_moving[pluginId] === "closed" && PluginSandboxService.isShowing(pluginId)));
    }

    function _setMoving(pluginId, how) {
        _moving = Object.assign({}, _moving, {
            [pluginId]: how
        });
        moveTimer.restart();
    }

    function _dropMoving(pluginIds) {
        const left = Object.assign({}, _moving);
        for (const id of pluginIds)
            delete left[id];
        _moving = left;
    }

    function _move() {
        const ready = Object.keys(_moving).filter(id => _canMove(id));
        _dropMoving(ready);
        for (const id of ready) {
            if (loadedPlugins[id])
                reloadPlugin(id);
        }
    }

    function _recordAccess(pluginId, permissions) {
        if (!_isRecordOf(pluginId))
            SettingsData.removePluginSetting(pluginId, "askedAccess");
        SettingsData.setPluginSetting(pluginId, "grantedPermissions", permissions);
        SettingsData.setPluginSetting(pluginId, "grantedTo", availablePlugins[pluginId]?.pluginDirectory ?? "");
        SettingsData.setPluginSetting(pluginId, "accessVersion", accessVersion);
    }

    // What the names in grantedPermissions mean: with 2 there is one for each program, folder and
    // service, where one name was for all of them.
    readonly property int accessVersion: 2

    // A plugin in use that was allowed everything by the earlier names has what it wants by the
    // ones there are now, once. One that is not in use is asked for them when it is enabled.
    function _carryOver(pluginId, runtime) {
        const granted = grantedPermissions(pluginId);
        if (granted === null || !_isRecordOf(pluginId) || SettingsData.getPluginSetting(pluginId, "accessVersion", 1) === accessVersion)
            return;
        _recordAccess(pluginId, PluginPermissions.carriedOver(granted, _inUse(pluginId) ? runtime.wanted.concat(runtime.mayRun ?? []) : null));
    }

    // If the user had the plugin in use: enabled it, or placed a widget of it.
    function _inUse(pluginId) {
        const enabled = SettingsData.getPluginSetting(pluginId, "enabled", null);
        return enabled === true || enabled === null && SettingsData.widgetInstanceListKeys.some(key => (SettingsData[key] ?? []).some(instance => instance?.widgetType === pluginId));
    }

    // All a plugin asks for. One whose manifest lists its own grants asks for that list as
    // it is: another list is another thing to ask.
    function _wanted(plugin, runtime) {
        if (runtime.reason === "off")
            return [];
        if (plugin.grants)
            return plugin.grants.length > 0 ? ["grants:" + PluginGrants.identity(plugin.grants)] : [];
        const now = _sessionAsked(plugin.id);
        const asked = _askedAccess(plugin.id).permissions.concat(now.permissions, now.refused).filter(PluginPermissions.canAsk);
        return PluginPermissions.wanted(_declared(plugin), _detected(plugin, runtime).concat(asked), !runtime.sandboxed, plugin.id);
    }

    function _declared(plugin) {
        return Array.isArray(plugin.permissions) ? plugin.permissions.map(name => PluginPermissions.spelled(name, PluginSandboxService.home)) : [];
    }

    // What the code shows, and what the plugin is for.
    function _detected(plugin, runtime) {
        return (runtime?.detected ?? []).concat(_provides(plugin) ? ["process"] : []);
    }

    // What PluginPermissions tells a plugin's own files by.
    function _identity(pluginId) {
        return {
            id: pluginId,
            name: availablePlugins[pluginId]?.name ?? "",
            programs: pluginRuntimes[pluginId]?.programs ?? []
        };
    }

    // What the user can allow besides what the plugin wants.
    function _offered(pluginId) {
        const runtime = pluginRuntimes[pluginId];
        return runtime?.sandboxed ? PluginPermissions.optional(runtime.wanted ?? [], runtime.runs === true, runtime.mayRun) : [];
    }

    // What it wants by its manifest and its code, or may be given besides.
    function _wantedUnasked(pluginId) {
        const plugin = availablePlugins[pluginId] ?? {};
        const runtime = pluginRuntimes[pluginId];
        const wants = PluginPermissions.wanted(_declared(plugin), _detected(plugin, runtime), false, pluginId);
        return wants.concat(PluginPermissions.optional(wants, runtime?.runs === true, runtime?.mayRun));
    }

    // After the user said something about what a running plugin asked for.
    function _refreshWanted(pluginId) {
        const runtime = pluginRuntimes[pluginId];
        const plugin = availablePlugins[pluginId];
        if (!plugin || !runtime?.detected)
            return;
        pluginRuntimes = Object.assign({}, pluginRuntimes, {
            [pluginId]: Object.assign({}, runtime, {
                wanted: _wanted(plugin, runtime)
            })
        });
    }

    // A lyrics or weather provider is a command of the plugin's that the shell's daemon runs.
    function _provides(plugin) {
        return !!(plugin.lyrics?.command || plugin.weather?.command);
    }

    // What a plugin wants and the user has neither allowed nor refused.
    function pendingPermissions(pluginId) {
        const refused = _refusedNow(pluginId);
        // What the user refused a running plugin is not asked again by loading it.
        return _missingPermissions(pluginId).filter(name => refused.indexOf(name) === -1);
    }

    function _missingPermissions(pluginId) {
        return PluginPermissions.pending(pluginRuntimes[pluginId]?.wanted ?? [], _allowedNow(pluginId));
    }

    // The enforced permissions a plugin has: what it wants and the user allowed. The shell
    // holds it to them outside of itself; inside, nothing can be kept from it.
    function effectivePermissions(pluginId) {
        return PluginPermissions.effective(pluginRuntimes[pluginId]?.wanted ?? [], _allowedNow(pluginId), _offered(pluginId));
    }

    // For the plugin's page, as PluginPermissions.listed() has it.
    function listedPermissions(pluginId) {
        const plugin = availablePlugins[pluginId];
        if (!plugin || plugin.grants)
            return [];
        const runtime = pluginRuntimes[pluginId];
        return PluginPermissions.listed(_declared(plugin), _detected(plugin, runtime), runtime?.wanted ?? [], _allowedNow(pluginId), grantedPermissions(pluginId) ?? [], _offered(pluginId));
    }

    // The switch is the user's answer from now on, whatever was said to a prompt: off, the
    // plugin is not to ask for it again.
    function setPermission(pluginId, name, allowed) {
        _decide(pluginId, {
            permission: name
        }, allowed, true);
    }

    // True if the plugin reaches everything the account can.
    function hasFullAccess(pluginId) {
        if (pluginRuntimes[pluginId]?.sandboxed !== true)
            return true;
        const plugin = availablePlugins[pluginId];
        if (plugin?.grants)
            return PluginGrants.hasBroadAccess(plugin.grants);
        return PluginPermissions.isFull(effectivePermissions(pluginId), _identity(pluginId));
    }

    // What the user can tell the plugin's access by: "full" if it reaches everything the account
    // can, "extra" if it has something besides what every plugin has, or "".
    function accessLevel(pluginId) {
        if (hasFullAccess(pluginId))
            return "full";
        const plugin = availablePlugins[pluginId];
        return (plugin?.grants ?? effectivePermissions(pluginId)).length > 0 ? "extra" : "";
    }

    function accessLevelLabel(level) {
        switch (level) {
        case "full":
            return I18n.tr("Full access", "plugin access level");
        case "extra":
            return I18n.tr("Sandboxed, with extra access", "plugin access level");
        }
        return I18n.tr("Sandboxed", "plugin access level");
    }

    function wouldHaveFullAccess(pluginId, permissions) {
        const plugin = availablePlugins[pluginId];
        return plugin?.grants ? PluginGrants.hasBroadAccess(plugin.grants) : PluginPermissions.isFull(permissions, _identity(pluginId));
    }

    // What a plugin asks for, in words: [{ icon, text, description }].
    function accessLines(pluginId, permissions) {
        const plugin = availablePlugins[pluginId];
        if (plugin?.grants)
            return PluginGrants.sorted(plugin.grants).map(grant => ({
                        icon: grantIcon(grant),
                        text: grantLabel(grant),
                        description: ""
                    }));
        return permissions.map(name => ({
                    icon: permissionIcon(name),
                    text: permissionLabel(name),
                    description: accessDescription(pluginId, name)
                }));
    }

    function accessDescription(pluginId, name) {
        const why = name === "in_shell" ? runtimeReason(pluginId).replace(/[.]?$/, ". ") : "";
        return (why === ". " ? "" : why) + permissionDescription(name, wouldHaveFullAccess(pluginId, [name]));
    }

    // Plugin id -> what is under way for a plugin that is being started: { token, asking,
    // callbacks, answer }, where `answer` takes the user's once they were asked.
    property var _starts: ({})
    property int _lastStart: 0
    property var _accessTold: ({})
    property var _askNext: ({})
    // If plugins that were enabled before the shell kept a record keep what they had. Only
    // in the session that starts the record; null until asked.
    property var _keepsEarlier: null

    function _keepsEarlierAccess() {
        if (_keepsEarlier === null)
            _keepsEarlier = !SessionData.takePluginAccessRecorded();
        return _keepsEarlier;
    }

    // The user's answer to accessRequested(): "always" for all of it, "limited" to run the
    // plugin without it, and "" for neither. An answer to an earlier question of the plugin's
    // is none: it was about another list.
    function answerAccess(pluginId, allowed, token) {
        const start = _starts[pluginId];
        if (start?.answer && start.token === token)
            start.answer(allowed);
    }

    // Ends what is under way for a plugin that was being started. The callbacks hear that it
    // did not fail.
    function _cancelStart(pluginId) {
        const start = _starts[pluginId];
        if (!start)
            return;
        delete _starts[pluginId];
        if (start.answer)
            accessDropped(pluginId, false);
        for (const done of start.callbacks)
            done(false, "cancelled");
    }

    property bool _unavailableTold: false

    // No plugin can start in a worker here, which is said once and not for each of them.
    function _tellUnavailable() {
        if (_unavailableTold)
            return;
        _unavailableTold = true;
        ToastService.showError(I18n.tr("Plugins are off", "plugin error title, no plugin can run in its sandbox"), I18n.tr("%1\nA plugin can still run inside the shell, with full access, if you allow it on its page in Settings.", "plugin error details, %1 is why plugins cannot be sandboxed").arg(PluginSandboxService.unavailableReason()), "", "plugins-unavailable");
    }

    // A plugin that wants more than it was given runs without it, and says so once.
    function _tellAccess(pluginId, plugin, wants) {
        const declined = _askedAccess(pluginId).declined;
        const pending = wants.filter(name => declined.indexOf(name) === -1);
        if (pending.length === 0)
            return;
        const key = pending.join(",");
        if (_accessTold[pluginId] === key)
            return;
        _accessTold[pluginId] = key;
        ToastService.showWarning(I18n.tr("%1 wants more access", "plugin access notice, %1 is the plugin name").arg(plugin.name || pluginId), I18n.tr("%1\nIt is not allowed yet. You can allow it on the plugin's page in Settings.", "plugin access notice, %1 is a list of what the plugin wants").arg(accessLines(pluginId, pending).map(line => line.text).join(", ")), "", "plugin-access-" + pluginId);
    }

    function _setRuntime(pluginId, runtime) {
        runtime.wanted = _wanted(availablePlugins[pluginId] ?? {}, runtime);
        log.info(pluginId, runtime.sandboxed ? "runs outside the shell" : "runs inside the shell: " + runtime.reason, runtime.blockers.join(" "), "wants:", runtime.wanted.join(" "));
        pluginRuntimes = Object.assign({}, pluginRuntimes, {
            [pluginId]: runtime
        });
        return runtime;
    }

    // A plugin runs in a worker, outside of the shell, unless the user said
    // otherwise, workers cannot be started here, or its code uses something of the shell
    // that a worker does not have. Then it can only run inside the shell, which is an access
    // like any other: it does not run until the user allows it.
    function _decideRuntime(pluginId, plugin, done) {
        const inShell = (reason, extra) => done(_setRuntime(pluginId, Object.assign({
                sandboxed: false,
                reason: reason,
                blockers: [],
                uses: [],
                detected: []
            }, extra)));
        if (SettingsData.getPluginSetting(pluginId, "runInShell", false) === true && !plugin.grants)
            return inShell("setting");
        if (PluginSandboxService.unavailableReason())
            return inShell("unavailable");
        const dir = plugin.pluginDirectory;
        const entries = Object.values(plugin.componentPaths || {}).concat([plugin.settingsPath, plugin.startupCheckPath]).filter(path => typeof path === "string" && path.startsWith(dir + "/")).map(path => path.substring(dir.length + 1).replace(/^\/+/, "").replace(/\?.*$/, ""));
        const current = () => availablePlugins[pluginId] === plugin;
        Proc.runCommand("plugin-scan-" + pluginId, PluginCompat.command(dir), (output, exitCode) => {
            if (!current())
                return;
            const found = PluginCompat.parse(output, dir);
            if (entries.length === 0 || entries.some(entry => !found[entry]))
                return inShell("scan");
            const result = PluginCompat.analyze(found, entries, PluginApi, !!plugin.componentPaths?.desktop);
            Proc.runCommand("plugin-read-" + pluginId, PluginScan.command(dir), text => {
                if (!current())
                    return;
                const lines = PluginScan.parse(text);
                const names = PluginPermissions.detect(found, lines, {
                    id: pluginId,
                    name: plugin.name
                });
                _onThisComputer(pluginId, names, (detected, programs) => {
                    if (!current())
                        return;
                    // A program that is run with any arguments reaches everything: that is asked
                    // when the plugin runs it, and not all at once before anything was done.
                    const runs = name => name.startsWith("run:");
                    result.detected = detected.filter(name => !runs(name));
                    result.mayRun = detected.filter(runs);
                    result.programs = programs;
                    result.runs = result.mayRun.length > 0 || PluginScan.read(lines).runs.length > 0;
                    if (result.blockers.length > 0)
                        return inShell("uses", result);
                    done(_setRuntime(pluginId, {
                        sandboxed: true,
                        reason: "",
                        blockers: [],
                        uses: result.uses,
                        detected: result.detected,
                        mayRun: result.mayRun,
                        programs: programs,
                        runs: result.runs
                    }));
                });
            }, 0);
        }, 0);
    }

    // `names` with the files and folders as they are here, and without the ones that are not,
    // and the ones the plugin's settings name: done(names, programs), where `programs` are the
    // folders that are called as a program is, whose own they are then.
    function _onThisComputer(pluginId, names, done) {
        const home = PluginSandboxService.home;
        const folder = name => PluginPermissions.folderOf(name);
        const located = names.map(name => folder(name) ? PluginSandboxService.located(name) : name).concat(PluginPermissions.named(pluginSettings(pluginId), home));
        const paths = located.filter(folder).map(name => PluginGrants.expandHome(folder(name).path, home));
        PluginSandboxService.lookAt(paths, found => {
            const made = name => name.endsWith(":write") && PluginSandboxService.canMake(PluginGrants.expandHome(folder(name).path, home));
            const there = located.filter(name => !folder(name) || !!found[PluginGrants.expandHome(folder(name).path, home)] || made(name))
            // Only a folder can be given to be changed.
            .map(name => folder(name) && found[PluginGrants.expandHome(folder(name).path, home)] && !found[PluginGrants.expandHome(folder(name).path, home)].folder ? name.replace(/:write$/, ":read") : name);
            const words = path => path.substring(path.lastIndexOf("/") + 1).replace(/^\./, "");
            const hidden = there.map(folder).filter(entry => entry && entry.path.startsWith("~/.")).map(entry => entry.path);
            if (hidden.length === 0)
                return done(there, []);
            Proc.runCommand(null, ["sh", "-c", 'for p in "$@"; do command -v -- "$p" >/dev/null 2>&1 && echo "$p"; done; exit 0', "plugin-programs"].concat(hidden.map(words)), output => {
                const programs = String(output ?? "").split("\n");
                done(there, hidden.filter(path => programs.indexOf(words(path)) !== -1));
            }, 0);
        });
    }

    // Why the plugin runs inside the shell, for the user. Empty if it does not.
    function runtimeReason(pluginId) {
        const runtime = pluginRuntimes[pluginId];
        if (!runtime || runtime.sandboxed)
            return "";
        switch (runtime.reason) {
        case "setting":
            return I18n.tr("You chose to run it inside the shell.", "plugin page, why a plugin runs inside the shell");
        case "unavailable":
            return PluginSandboxService.unavailableReason();
        case "uses":
            return I18n.tr("It uses parts of the shell that are only there inside of it: %1", "plugin page, why a plugin runs inside the shell, %1 is a list of names from the plugin's code").arg(runtime.blockers.slice(0, 8).join(", ") + (runtime.blockers.length > 8 ? ", …" : ""));
        }
        return I18n.tr("Its files could not be checked.", "plugin page, why a plugin runs inside the shell");
    }

    readonly property var sandboxSurfaces: ({
            widget: "../Modules/Plugins/Sandbox/SandboxedWidget.qml",
            launcher: "../Modules/Plugins/Sandbox/SandboxedLauncher.qml",
            desktop: "../Modules/Plugins/Sandbox/SandboxedDesktop.qml",
            dash: "../Modules/Plugins/Sandbox/SandboxedDashTab.qml",
            dashCard: "../Modules/Plugins/Sandbox/SandboxedDashCard.qml",
            daemon: ""
        })

    // The plugin's own QML does not load here. The shell's stand-ins take its place on each
    // surface and its worker draws into them.
    function _loadSandboxed(pluginId, plugin, runtime) {
        const fail = (title, details) => {
            _setLoadError(pluginId, {
                title: title,
                details: details || ""
            });
            pluginLoadFailed(pluginId, title);
            return false;
        };

        if (plugin.grantErrors.length > 0)
            return fail(I18n.tr("The plugin asks for access the shell cannot grant", "sandboxed plugin load error"), plugin.grantErrors.join("\n"));

        const surfaces = (plugin.surfaces || []).filter(surface => surface in sandboxSurfaces);

        const comps = {};
        for (const surface of surfaces) {
            if (!sandboxSurfaces[surface])
                continue;
            const comp = Qt.createComponent(Qt.resolvedUrl(sandboxSurfaces[surface]) + (surface.startsWith("dash") ? "?plugin=" + encodeURIComponent(pluginId) : ""), Component.PreferSynchronous, root);
            if (comp.status === Component.Error) {
                const error = comp.errorString();
                _destroyComponents(Object.values(comps).concat([comp]));
                return fail(error);
            }
            comps[surface] = comp;
        }

        if (comps.widget)
            pluginWidgetComponents = Object.assign({}, pluginWidgetComponents, {
                [pluginId]: comps.widget
            });
        if (comps.launcher)
            pluginLauncherComponents = Object.assign({}, pluginLauncherComponents, {
                [pluginId]: comps.launcher
            });
        if (comps.desktop)
            pluginDesktopComponents = Object.assign({}, pluginDesktopComponents, {
                [pluginId]: comps.desktop
            });
        if (comps.dash)
            pluginDashComponents = Object.assign({}, pluginDashComponents, {
                [pluginId]: comps.dash
            });
        if (comps.dashCard)
            pluginDashCardComponents = Object.assign({}, pluginDashCardComponents, {
                [pluginId]: comps.dashCard
            });

        plugin.loaded = true;
        loadedPlugins = Object.assign({}, loadedPlugins, {
            [pluginId]: plugin
        });
        _clearLoadError(pluginId);
        pluginLoaded(pluginId);

        PluginSandboxService.start(pluginId, {
            permissions: effectivePermissions(pluginId),
            grants: plugin.grants,
            // Command lines are allowed to one plugin, and what a shared worker asks for could
            // be any of its plugins'.
            alone: SettingsData.getPluginSetting(pluginId, "ownWorker", false) === true || allowedCommands(pluginId).length > 0
        }, runtime.uses, error => {
            if (error)
                sandboxFailed(pluginId, error);
        });
        return true;
    }

    function sandboxFailed(pluginId, reason) {
        const plugin = availablePlugins[pluginId];
        if (!plugin?.loaded)
            return;
        log.error("sandboxed plugin stopped:", pluginId, reason);
        const awaited = _takeAwaited(pluginId);
        unloadPlugin(pluginId);
        const title = I18n.tr("%1 stopped", "plugin error title, %1 is the plugin name").arg(plugin.name || pluginId);
        _setLoadError(pluginId, {
            title: title,
            details: reason
        });
        if (!awaited?.told)
            ToastService.showError(title, reason, "", "plugin-startup-" + pluginId);
        pluginLoadFailed(pluginId, reason);
        awaited?.settle(false);
    }

    // A program or a kind of program, as the end of a sentence.
    function programLabel(name) {
        switch (name) {
        case "administrator":
            return I18n.tr("administrator rights", "what a plugin wants to run, as the end of a sentence");
        case "terminal":
            return I18n.tr("a terminal", "what a plugin wants to run, as the end of a sentence");
        case "typing":
            return I18n.tr("your keyboard and mouse", "what a plugin wants to use, as the end of a sentence");
        }
        return name;
    }

    // What a permission for one thing is for: { icon, label, description }, or null.
    function _exactPermission(id, full) {
        const parts = PluginPermissions.parts(id);
        if (!parts)
            return null;
        const make = (icon, label, description) => ({
                    icon: icon,
                    label: label,
                    description: description
                });
        switch (id) {
        case "use:brightness":
            return make("brightness_6", I18n.tr("Change the screen brightness", "plugin permission"), I18n.tr("The brightness and the color temperature of your screens.", "plugin permission description"));
        case "use:power-profile":
            return make("speed", I18n.tr("Change the power profile", "plugin permission"), I18n.tr("How fast your computer runs and how much power it takes.", "plugin permission description"));
        case "use:power":
            return make("power_settings_new", I18n.tr("Lock, suspend and shut down", "plugin permission"), I18n.tr("It can do so at any time, also with work that is not saved.", "plugin permission description"));
        case "use:networks":
            return make("wifi", I18n.tr("Control your networks and VPN", "plugin permission"), I18n.tr("It can connect, disconnect, join new ones and change how they are set up, also which server looks up names.", "plugin permission description"));
        case "use:bluetooth":
            return make("bluetooth", I18n.tr("Control Bluetooth", "plugin permission"), I18n.tr("It can turn it on and off, and pair, connect and remove devices.", "plugin permission description"));
        case "use:services":
            return make("settings_applications", I18n.tr("Start and stop services", "plugin permission"), I18n.tr("The services that are installed, and what they have logged.", "plugin permission description"));
        case "use:containers":
            return make("deployed_code", I18n.tr("Start and stop containers", "plugin permission"), I18n.tr("The containers that are there, and what they have logged. It cannot make one or run anything in one.", "plugin permission description"));
        case "use:container-cleanup":
            return make("delete_sweep", I18n.tr("Delete containers, images and volumes", "plugin permission"), I18n.tr("What was in them is gone then.", "plugin permission description"));
        case "use:terminal-sessions":
            return make("terminal", I18n.tr("Start, switch and end your terminal sessions", "plugin permission"), I18n.tr("The sessions of tmux and zellij, by their names. It cannot write in them.", "plugin permission description"));
        case "use:virtual-machines":
            return make("computer", I18n.tr("Start and stop virtual machines", "plugin permission"), "");
        case "use:modem":
            return make("cell_tower", I18n.tr("Use your mobile connection", "plugin permission"), I18n.tr("It can read and send text messages, make calls, and see where the modem is.", "plugin permission description"));
        case "use:devices":
            return make("devices_other", I18n.tr("Control your devices and their lights", "plugin permission"), I18n.tr("Headsets, mice, fans and lights that are set up on this computer.", "plugin permission description"));
        case "use:play":
            return make("volume_up", I18n.tr("Play sound and video", "plugin permission"), "");
        case "use:record-sound":
            return make("mic", I18n.tr("Listen to sound", "plugin permission"), I18n.tr("What your computer plays, and what your microphone hears, at any time.", "plugin permission description"));
        case "use:record-screen":
            return make("screen_record", I18n.tr("Record the screen", "plugin permission"), I18n.tr("It sees everything that is on your screens and hears your microphone, at any time.", "plugin permission description"));
        case "use:drives":
            return make("hard_drive", I18n.tr("Mount and eject drives", "plugin permission"), "");
        case "use:phone":
            return make("smartphone", I18n.tr("Use your phone through KDE Connect", "plugin permission"), I18n.tr("It can ring it, lock it, send it text and links, see its notifications, and pair other phones.", "plugin permission description"));
        case "use:screenshot":
            return make("screenshot_monitor", I18n.tr("Take screenshots", "plugin permission"), I18n.tr("It sees everything that is on your screens, at any time.", "plugin permission description"));
        case "use:paste":
            return make("content_paste_go", I18n.tr("Paste for you", "plugin permission"), I18n.tr("It can put text into the window you are using, also into a terminal. It cannot press Enter or any other key.", "plugin permission description"));
        case "use:calendar":
            return make("calendar_month", I18n.tr("Use your calendar", "plugin permission"), I18n.tr("It can read your events and tasks, add new ones and mark tasks as done.", "plugin permission description"));
        case "use:audio-effects":
            return make("graphic_eq", I18n.tr("Change your audio effects", "plugin permission"), I18n.tr("The presets of Easy Effects.", "plugin permission description"));
        case "run:administrator":
            return make("admin_panel_settings", I18n.tr("Run commands as administrator", "plugin permission"), I18n.tr("Your password is still asked for as it is set up. What runs then can change anything on this computer.", "plugin permission description"));
        case "run:terminal":
            return make("terminal", I18n.tr("Open terminals and run commands in them", "plugin permission"), I18n.tr("Commands in a terminal are out of the sandbox: they reach everything your account can.", "plugin permission description"));
        case "run:typing":
            return make("keyboard", I18n.tr("Type and click for you", "plugin permission"), I18n.tr("In any window. It can do what you can do with your keyboard and mouse, which is everything your account can.", "plugin permission description"));
        }
        const reaches = I18n.tr("With it the plugin can reach everything your account can.", "plugin permission description");
        const folder = PluginPermissions.folderOf(id);
        const signsIn = folder && PluginPermissions.signsIn(folder.path) ? I18n.tr("What signs you in is kept in there: the plugin can use that account as you.", "plugin permission description, about a folder of a program's") : "";
        if (folder)
            return folder.mode === "write" ? make("edit_document", I18n.tr("Read and change %1", "plugin permission, %1 is a file or folder").arg(folder.path), full ? I18n.tr("Other programs do what is written in there.", "plugin permission description, about a folder") + " " + reaches : signsIn) : make("folder", I18n.tr("Read %1", "plugin permission, %1 is a file or folder").arg(folder.path), full ? I18n.tr("Keys or passwords are kept in there.", "plugin permission description, about a folder") + " " + reaches : signsIn);
        switch (parts.kind) {
        case "run":
            return make("terminal", I18n.tr("Run %1 with any options", "plugin permission, %1 is the name of a program").arg(parts.value), I18n.tr("It runs out of the sandbox.", "plugin permission description, about a program") + " " + reaches);
        case "dbus":
            {
                const service = parts.value.substring(parts.value.indexOf(":") + 1);
                return make("hub", I18n.tr("Use the service %1", "plugin permission, %1 is the name of a D-Bus service").arg(service), !full ? I18n.tr("Whatever that program does for others it does for the plugin.", "plugin permission description, about a D-Bus service") : PluginGrants.servesAnything(service) ? reaches : I18n.tr("What that program does for others is not known here. It can be everything your account can do.", "plugin permission description, about a D-Bus service"));
            }
        case "secret":
            return make("key", I18n.tr("Read and change the passwords saved as %1", "plugin permission, %1 is what a saved password is kept under").arg(parts.value), I18n.tr("It can also replace and delete them, for every account that is saved like this.", "plugin permission description, about saved passwords"));
        }
        return null;
    }

    function permissionIcon(id) {
        const exact = _exactPermission(id, false);
        if (exact)
            return exact.icon;
        switch (id) {
        case "in_shell":
            return "widgets";
        case "filesystem_all":
            return "folder_open";
        case "apps":
            return "apps";
        case "microphone":
            return "mic";
        case "camera":
            return "photo_camera";
        case "notifications_read":
            return "notifications";
        case "processes":
            return "memory";
        case "appearance":
            return "palette";
        case "compositor":
            return "select_window_2";
        case "notepad":
            return "edit_note";
        case "local_network":
            return "lan";
        case "windows":
            return "select_window";
        case "process":
        case "shell_execute":
            return "terminal";
        case "dbus":
            return "hub";
        case "network":
            return "public";
        case "clipboard_read":
            return "content_paste";
        case "filesystem_write":
            return "edit_document";
        }
        return "folder";
    }

    function permissionLabel(id) {
        const exact = _exactPermission(id, false);
        if (exact)
            return exact.label;
        switch (id) {
        case "in_shell":
            return I18n.tr("Run inside the shell", "plugin permission");
        case "filesystem_all":
            return I18n.tr("Read and change any of your files", "plugin permission");
        case "apps":
            return I18n.tr("Start your applications", "plugin permission");
        case "camera":
            return I18n.tr("Use the camera", "plugin permission");
        case "notifications_read":
            return I18n.tr("Read your notifications", "plugin permission");
        case "processes":
            return I18n.tr("See your running programs", "plugin permission");
        case "appearance":
            return I18n.tr("Change the shell's colors", "plugin permission");
        case "microphone":
            return I18n.tr("Mute and unmute the microphone", "plugin permission");
        case "compositor":
            return I18n.tr("Control your windows", "plugin permission");
        case "notepad":
            return I18n.tr("Read what is open in the notepad", "plugin permission");
        case "local_network":
            return I18n.tr("Use the local network", "plugin permission");
        case "windows":
            return I18n.tr("Open windows of its own", "plugin permission");
        case "process":
        case "shell_execute":
            return I18n.tr("Run any command", "plugin permission");
        case "dbus":
            return I18n.tr("Talk to other programs", "plugin permission, calls on the session bus");
        case "network":
            return I18n.tr("Use the network", "plugin permission");
        case "clipboard_read":
            return I18n.tr("Read the clipboard", "plugin permission");
        case "filesystem_write":
            return I18n.tr("Change your documents", "plugin permission");
        case "filesystem_read":
            return I18n.tr("Read your documents", "plugin permission");
        }
        return id;
    }

    // `full` if it is enough to reach everything the account can.
    function permissionDescription(id, full) {
        const exact = _exactPermission(id, full);
        if (exact)
            return exact.description;
        switch (id) {
        case "in_shell":
            return I18n.tr("Inside the shell nothing is kept from it: it reaches everything your account can.", "plugin permission description");
        case "filesystem_all":
            return I18n.tr("Everything in your home folder, which includes what your session runs when it starts. With that it reaches everything your account can.", "plugin permission description");
        case "apps":
            return I18n.tr("Any installed application, as its launcher entry starts it.", "plugin permission description");
        case "camera":
            return I18n.tr("It can turn the camera on and see through it at any time while it runs.", "plugin permission description");
        case "notifications_read":
            return I18n.tr("What the notifications you get say, also the earlier ones, which can have codes and messages in them. It can dismiss them.", "plugin permission description");
        case "processes":
            return I18n.tr("Every program that runs and the command line it was started with, which can have file names and passwords in it.", "plugin permission description");
        case "appearance":
            return I18n.tr("It can switch between light and dark, make the colors from a picture, and set how warm night mode is.", "plugin permission description");
        case "microphone":
            return I18n.tr("It can turn the microphone on and set its level. It does not hear it.", "plugin permission description");
        case "compositor":
            return I18n.tr("It can focus, move, resize and close windows, and switch workspaces.", "plugin permission description");
        case "notepad":
            return I18n.tr("The file and the text you have open in the notepad, while its preview is used.", "plugin permission description");
        case "local_network":
            return I18n.tr("This computer, devices on your network, and connections that are not secure.", "plugin permission description");
        case "windows":
            return I18n.tr("Windows anywhere on your screens, over everything else, which can take the keyboard while they are open. One can be made to look like a prompt of the shell's: the shell writes the plugin's name on a window that takes the keyboard.", "plugin permission description");
        case "process":
        case "shell_execute":
            return I18n.tr("Out of the sandbox and as you, for commands you write yourself. With it the plugin reaches everything your account can.", "plugin permission description");
        case "dbus":
            return I18n.tr("Through the session bus it reaches everything your account can.", "plugin permission description");
        case "network":
            return I18n.tr("Secure connections to public hosts, made through the shell.", "plugin permission description");
        case "clipboard_read":
            return I18n.tr("What you copied last, and what is kept of what you copied before.", "plugin permission description");
        case "filesystem_write":
        case "filesystem_read":
            return I18n.tr("Your Documents, Downloads, Pictures, Music, Videos and Desktop folders.", "plugin permission description");
        }
        return "";
    }

    function grantIcon(grant) {
        switch (grant.kind) {
        case "exec":
            return PluginGrants.execIsBroad(grant) ? "warning" : "terminal";
        case "dbus":
            return PluginGrants.dbusIsBroad(grant) ? "warning" : "hub";
        case "state":
            return "monitoring";
        case "clipboard":
            return grant.mode === "read" ? "content_paste" : "content_copy";
        case "network":
            return "public";
        }
        return grant.mode === "write" ? "edit_document" : "folder";
    }

    // What a state grant shows and lets a plugin do, by the grant's name.
    function stateLabel(name) {
        switch (name) {
        case "audio":
            return I18n.tr("the volume and mute state of your speakers and microphone, and can change them", "sandboxed plugin grant, part of a list after 'Sees'");
        case "battery":
            return I18n.tr("the battery level and whether it is charging", "sandboxed plugin grant, part of a list after 'Sees'");
        case "compositor":
            return I18n.tr("the names and titles of your open windows", "sandboxed plugin grant, part of a list after 'Sees'");
        case "display":
            return I18n.tr("the screen brightness and night mode", "sandboxed plugin grant, part of a list after 'Sees'");
        case "media":
            return I18n.tr("what your media players are playing, and can control playback", "sandboxed plugin grant, part of a list after 'Sees'");
        case "network":
            return I18n.tr("whether you are online and the name of your Wi-Fi network", "sandboxed plugin grant, part of a list after 'Sees'");
        case "notifications":
            return I18n.tr("whether Do Not Disturb is on, and can turn it on and off", "sandboxed plugin grant, part of a list after 'Sees'");
        case "session":
            return I18n.tr("when the session locks, sleeps or goes idle", "sandboxed plugin grant, part of a list after 'Sees'");
        case "system":
            return I18n.tr("how busy your computer is, and its hardware", "sandboxed plugin grant, part of a list after 'Sees'");
        case "wallpaper":
            return I18n.tr("which files your wallpapers are", "sandboxed plugin grant, part of a list after 'Sees'");
        case "weather":
            return I18n.tr("the weather and the place it is for", "sandboxed plugin grant, part of a list after 'Sees'");
        }
        return name;
    }

    function grantLabel(grant) {
        switch (grant.kind) {
        case "exec":
            if (PluginGrants.execIsBroad(grant))
                return I18n.tr("Runs %1, which gives it full access to your account", "sandboxed plugin grant, %1 is a command line").arg(PluginGrants.commandLine(grant));
            if (grant.env.length > 0)
                return I18n.tr("Runs %1, and sets %2 for it", "sandboxed plugin grant, %1 is a command line, %2 is a list of environment variable names").arg(PluginGrants.commandLine(grant)).arg(grant.env.join(", "));
            return I18n.tr("Runs %1", "sandboxed plugin grant, %1 is a command line").arg(PluginGrants.commandLine(grant));
        case "dbus":
            {
                const bus = grant.bus === "system" ? I18n.tr("system bus", "sandboxed plugin grant, the D-Bus system bus") : I18n.tr("session bus", "sandboxed plugin grant, the D-Bus session bus");
                if (PluginGrants.dbusIsBroad(grant))
                    return I18n.tr("Talks to %1 on the %2, which gives it full access to your account", "sandboxed plugin grant, %1 is a D-Bus service name, %2 is 'session bus' or 'system bus'").arg(grant.name).arg(bus);
                return I18n.tr("Talks to %1 on the %2", "sandboxed plugin grant, %1 is a D-Bus service name, %2 is 'session bus' or 'system bus'").arg(grant.name).arg(bus);
            }
        case "state":
            {
                const starts = grant.names.indexOf("apps") !== -1;
                const seen = grant.names.filter(name => name !== "apps").map(stateLabel).join("; ");
                if (!seen)
                    return I18n.tr("Starts your applications", "sandboxed plugin grant");
                if (starts)
                    return I18n.tr("Starts your applications, and sees %1", "sandboxed plugin grant, %1 is a list such as 'the battery level and whether it is charging; the weather and the place it is for'").arg(seen);
                return I18n.tr("Sees %1", "sandboxed plugin grant, %1 is a list such as 'the battery level and whether it is charging; the weather and the place it is for'").arg(seen);
            }
        case "clipboard":
            if (grant.mode === "read")
                return I18n.tr("Reads the clipboard", "sandboxed plugin grant");
            return I18n.tr("Copies to the clipboard", "sandboxed plugin grant");
        case "network":
            if (grant.hosts.indexOf("*") !== -1)
                return I18n.tr("Connects to any site on the internet", "sandboxed plugin grant");
            return I18n.tr("Connects to %1", "sandboxed plugin grant, %1 is a list of host names").arg(grant.hosts.join(", "));
        }
        if (grant.mode === "write")
            return I18n.tr("Reads and changes files in %1", "sandboxed plugin grant, %1 is a folder").arg(PluginCommands.commandText([grant.path]));
        return I18n.tr("Reads files in %1", "sandboxed plugin grant, %1 is a folder").arg(PluginCommands.commandText([grant.path]));
    }

    // What the user is asked to allow, one line per grant, the sensitive ones first.
    Item {
        id: pluginItemHost
    }

    function _createDaemonInstance(pluginId, comp) {
        const instance = comp.createObject(pluginItemHost, {
            "pluginId": pluginId,
            "pluginService": root
        });
        if (!instance) {
            log.error("failed to instantiate daemon surface:", pluginId, comp.errorString());
            return null;
        }
        if (instance.popoutService !== undefined)
            instance.popoutService = PopoutService;
        log.info("Daemon plugin loaded:", pluginId);
        return instance;
    }

    function _drainDaemonSpawnQueue() {
        const queue = _daemonSpawnQueue;
        _daemonSpawnQueue = [];
        const newDaemonInstances = Object.assign({}, pluginDaemonInstances);
        for (const pluginId of queue) {
            const comp = pluginDaemonComponents[pluginId];
            if (!comp || !isPluginLoaded(pluginId) || newDaemonInstances[pluginId])
                continue;
            const daemon = _createDaemonInstance(pluginId, comp);
            if (daemon)
                newDaemonInstances[pluginId] = daemon;
        }
        pluginDaemonInstances = newDaemonInstances;
    }

    function unloadPlugin(pluginId) {
        const plugin = loadedPlugins[pluginId];
        if (!plugin) {
            log.warn("Plugin not loaded:", pluginId);
            return false;
        }

        IslandActivityService.clearSource(pluginId);
        NotificationInterceptorService.clearSource(pluginId);
        _dropMoving([pluginId]);
        _dropAsks(pluginId);
        PluginSandboxService.stop(pluginId);
        _takeAwaited(pluginId)?.settle(false, "cancelled");
        try {
            const components = [pluginDaemonComponents, pluginLauncherComponents, pluginDesktopComponents, pluginWidgetComponents, pluginDashComponents, pluginDashCardComponents].map(map => map[pluginId]).filter(comp => !!comp);
            const instance = pluginInstances[pluginId];
            if (instance) {
                instance.destroy();
                const newInstances = Object.assign({}, pluginInstances);
                delete newInstances[pluginId];
                pluginInstances = newInstances;
            }

            const daemonInstance = pluginDaemonInstances[pluginId];
            if (daemonInstance) {
                daemonInstance.destroy();
                const newDaemonInstances = Object.assign({}, pluginDaemonInstances);
                delete newDaemonInstances[pluginId];
                pluginDaemonInstances = newDaemonInstances;
            }

            if (pluginDaemonComponents[pluginId]) {
                const newDaemons = Object.assign({}, pluginDaemonComponents);
                delete newDaemons[pluginId];
                pluginDaemonComponents = newDaemons;
            }
            if (pluginLauncherComponents[pluginId]) {
                const newLaunchers = Object.assign({}, pluginLauncherComponents);
                delete newLaunchers[pluginId];
                pluginLauncherComponents = newLaunchers;
            }
            if (pluginDesktopComponents[pluginId]) {
                const newDesktop = Object.assign({}, pluginDesktopComponents);
                delete newDesktop[pluginId];
                pluginDesktopComponents = newDesktop;
            }
            if (pluginWidgetComponents[pluginId]) {
                const newComponents = Object.assign({}, pluginWidgetComponents);
                delete newComponents[pluginId];
                pluginWidgetComponents = newComponents;
            }
            if (pluginDashComponents[pluginId]) {
                const newDash = Object.assign({}, pluginDashComponents);
                delete newDash[pluginId];
                pluginDashComponents = newDash;
            }
            if (pluginDashCardComponents[pluginId]) {
                const newDashCards = Object.assign({}, pluginDashCardComponents);
                delete newDashCards[pluginId];
                pluginDashCardComponents = newDashCards;
            }

            plugin.loaded = false;
            const newLoaded = Object.assign({}, loadedPlugins);
            delete newLoaded[pluginId];
            loadedPlugins = newLoaded;

            _destroyComponents(components);
            _cleanupPluginStateWriter(pluginId);
            pluginUnloaded(pluginId);
            if (plugin.iconFolders?.length)
                SettingsData.iconRecipesChanged();
            return true;
        } catch (error) {
            log.error("Error unloading plugin:", pluginId, "Error:", error.message);
            return false;
        }
    }

    function _destroyComponents(components) {
        for (const comp of components)
            comp.destroy();
    }

    function getWidgetComponents() {
        return pluginWidgetComponents;
    }

    function getDaemonComponents() {
        return pluginDaemonComponents;
    }

    function getDesktopComponents() {
        return pluginDesktopComponents;
    }

    function getDashComponents() {
        return pluginDashComponents;
    }

    function getDashCardComponents() {
        return pluginDashCardComponents;
    }

    function getAvailablePlugins() {
        return availablePluginsList;
    }

    function _updateAvailablePluginsList() {
        const result = [];
        for (const key in availablePlugins) {
            result.push(availablePlugins[key]);
        }
        availablePluginsList = result;
    }

    function getPluginVariants(pluginId) {
        const plugin = availablePlugins[pluginId];
        if (!plugin) {
            return [];
        }
        const variants = SettingsData.getPluginSetting(pluginId, "variants", []);
        return variants;
    }

    function getAllPluginVariants() {
        const result = [];
        for (const pluginId in availablePlugins) {
            const plugin = availablePlugins[pluginId];
            const hasWidgetSurface = plugin.surfaces ? plugin.surfaces.includes("widget") : (plugin.type === "widget");
            if (!hasWidgetSurface) {
                continue;
            }
            const variants = getPluginVariants(pluginId);
            if (variants.length === 0) {
                result.push({
                    pluginId: pluginId,
                    variantId: null,
                    fullId: pluginId,
                    name: plugin.name,
                    icon: plugin.icon || "extension",
                    description: plugin.description || "Plugin widget",
                    loaded: plugin.loaded
                });
            } else {
                for (let i = 0; i < variants.length; i++) {
                    const variant = variants[i];
                    result.push({
                        pluginId: pluginId,
                        variantId: variant.id,
                        fullId: pluginId + ":" + variant.id,
                        name: plugin.name + " - " + variant.name,
                        icon: variant.icon || plugin.icon || "extension",
                        description: variant.description || plugin.description || "Plugin widget variant",
                        loaded: plugin.loaded
                    });
                }
            }
        }
        return result;
    }

    function createPluginVariant(pluginId, variantName, variantConfig) {
        const variants = getPluginVariants(pluginId);
        const variantId = "variant_" + Date.now();
        const newVariant = Object.assign({}, variantConfig, {
            id: variantId,
            name: variantName
        });
        variants.push(newVariant);
        SettingsData.setPluginSetting(pluginId, "variants", variants);
        pluginDataChanged(pluginId);
        return variantId;
    }

    function removePluginVariant(pluginId, variantId) {
        const variants = getPluginVariants(pluginId);
        const newVariants = variants.filter(function (v) {
            return v.id !== variantId;
        });
        SettingsData.setPluginSetting(pluginId, "variants", newVariants);

        const fullId = pluginId + ":" + variantId;
        removeWidgetFromDankBar(fullId);

        pluginDataChanged(pluginId);
    }

    function removeWidgetFromDankBar(widgetId) {
        function filterWidget(widget) {
            const id = typeof widget === "string" ? widget : widget.id;
            return id !== widgetId;
        }

        const defaultBar = SettingsData.getPrimaryBarConfig();
        if (!defaultBar)
            return;
        const leftWidgets = defaultBar.leftWidgets || [];
        const centerWidgets = defaultBar.centerWidgets || [];
        const rightWidgets = defaultBar.rightWidgets || [];

        const newLeft = leftWidgets.filter(filterWidget);
        const newCenter = centerWidgets.filter(filterWidget);
        const newRight = rightWidgets.filter(filterWidget);

        if (newLeft.length !== leftWidgets.length) {
            SettingsData.setDankBarLeftWidgets(newLeft);
        }
        if (newCenter.length !== centerWidgets.length) {
            SettingsData.setDankBarCenterWidgets(newCenter);
        }
        if (newRight.length !== rightWidgets.length) {
            SettingsData.setDankBarRightWidgets(newRight);
        }
    }

    function updatePluginVariant(pluginId, variantId, variantConfig) {
        const variants = getPluginVariants(pluginId);
        for (let i = 0; i < variants.length; i++) {
            if (variants[i].id === variantId) {
                variants[i] = Object.assign({}, variants[i], variantConfig);
                break;
            }
        }
        SettingsData.setPluginSetting(pluginId, "variants", variants);
        pluginDataChanged(pluginId);
    }

    function getPluginVariantData(pluginId, variantId) {
        const variants = getPluginVariants(pluginId);
        for (let i = 0; i < variants.length; i++) {
            if (variants[i].id === variantId) {
                return variants[i];
            }
        }
        return null;
    }

    function getLoadedPlugins() {
        const result = [];
        for (const key in loadedPlugins) {
            result.push(loadedPlugins[key]);
        }
        return result;
    }

    // One that is only a desktop widget starts without having been enabled, as such plugins
    // always have, but not once it was disabled.
    function isPluginEnabled(pluginId) {
        const surfaces = availablePlugins[pluginId]?.surfaces ?? [];
        return SettingsData.getPluginSetting(pluginId, "enabled", surfaces.length === 1 && surfaces[0] === "desktop") === true;
    }

    function isPluginLoaded(pluginId) {
        return loadedPlugins[pluginId] !== undefined;
    }

    function enablePlugin(pluginId, onResult) {
        if (typeof CacheData !== "undefined" && Array.isArray(CacheData.disabledPluginsSnapshot) && CacheData.disabledPluginsSnapshot.includes(pluginId))
            CacheData.set("disabledPluginsSnapshot", CacheData.disabledPluginsSnapshot.filter(id => id !== pluginId));
        // Nothing is given before the user says so, also if the shell stops meanwhile.
        if (grantedPermissions(pluginId) === null)
            _recordAccess(pluginId, []);
        else if (!_inUse(pluginId))
            _carryOver(pluginId, null);
        SettingsData.setPluginSetting(pluginId, "enabled", true);
        return runStartupGate(pluginId, onResult, "enable");
    }

    // For a widget that is already placed: the user is not enabling anything now, so nothing
    // is asked. What the plugin still needs is on its page in Settings.
    function startPlacedPlugin(pluginId) {
        SettingsData.setPluginSetting(pluginId, "enabled", true);
        return runStartupGate(pluginId);
    }

    function _setLoadError(pluginId, err) {
        const m = Object.assign({}, pluginLoadErrors);
        m[pluginId] = err;
        pluginLoadErrors = m;
    }

    function _clearLoadError(pluginId) {
        if (!pluginLoadErrors[pluginId])
            return;
        const m = Object.assign({}, pluginLoadErrors);
        delete m[pluginId];
        pluginLoadErrors = m;
    }

    function _normalizeStartupError(result) {
        if (!result)
            return null;
        if (typeof result === "string")
            return {
                "title": result,
                "details": ""
            };
        return {
            "title": result.title || I18n.tr("Plugin dependency missing"),
            "details": result.details || ""
        };
    }

    function _makeStartupCheckObject(pluginId, plugin) {
        const comp = Qt.createComponent(pluginComponentUrl(pluginId, plugin.startupCheckPath), Component.PreferSynchronous);
        if (comp.status === Component.Error) {
            _invalidatePluginComponents(pluginId);
            throw new Error(comp.errorString());
        }
        return comp.createObject(root);
    }

    // `asking` is "enable" when the user is enabling the plugin now, or "update" when the
    // user just updated it: what it wants and was not given is asked for then, and at no
    // other time. Refused, a plugin being enabled stays off, and an updated one goes on
    // with what it had.
    //
    // onResult(ok, reason): `reason` is "cancelled" if the plugin did not start because it was
    // not to. A start that is overtaken by another of the same plugin is part of that one.
    function runStartupGate(pluginId, onResult, asking) {
        const plugin = availablePlugins[pluginId];
        if (!plugin) {
            if (onResult)
                onResult(false);
            return false;
        }
        const earlier = _starts[pluginId];
        if (earlier?.answer)
            accessDropped(pluginId, false);
        const start = {
            token: ++_lastStart,
            asking: asking || _askNext[pluginId] || earlier?.asking || "",
            callbacks: (earlier?.callbacks ?? []).concat(onResult ? [onResult] : []),
            answer: null
        };
        _starts[pluginId] = start;
        _clearLoadError(pluginId);
        delete _askNext[pluginId];
        const go = runtime => {
            if (_starts[pluginId] === start)
                delete _starts[pluginId];
            root._startPlugin(pluginId, plugin, runtime, start.callbacks.length === 0 ? undefined : (ok, reason) => start.callbacks.forEach(done => done(ok, reason)));
        };
        _decideRuntime(pluginId, plugin, runtime => {
            if (_starts[pluginId] !== start)
                return;
            // Where no worker can start, the plugin's code was not looked at: what it had
            // before is recorded once one can.
            if (runtime.reason !== "unavailable") {
                const earlier = _keepsEarlierAccess();
                if (grantedPermissions(pluginId) === null)
                    root._recordAccess(pluginId, earlier && !start.asking && root._inUse(pluginId) ? runtime.wanted.concat(runtime.mayRun ?? []) : []);
                else
                    root._carryOver(pluginId, runtime);
            }
            const pending = pendingPermissions(pluginId);
            if (!start.asking) {
                if (runtime.reason === "unavailable" && _refusedAccess(pluginId, plugin).length > 0)
                    root._tellUnavailable();
                else if (pending.length > 0)
                    root._tellAccess(pluginId, plugin, pending);
                go(runtime);
                return;
            }
            // Without some of it the plugin does not start, so that is asked even if it was
            // refused before.
            const refused = _refusedAccess(pluginId, plugin);
            const asked = runtime.wanted.filter(name => pending.indexOf(name) !== -1 || refused.indexOf(name) !== -1);
            if (asked.length === 0) {
                go(runtime);
                return;
            }
            start.answer = answer => {
                if (availablePlugins[pluginId] !== plugin) {
                    _cancelStart(pluginId);
                    return;
                }
                if (answer === "always") {
                    root._allowAll(pluginId, asked);
                    go(runtime);
                    return;
                }
                if (answer === "limited" || start.asking === "update") {
                    if (answer === "limited")
                        root._setAsked(pluginId, {
                            declined: asked
                        });
                    go(runtime);
                    return;
                }
                _starts[pluginId] = Object.assign(start, {
                    answer: null
                });
                disablePlugin(pluginId);
            };
            root.accessRequested(pluginId, asked, start.asking, start.token);
        });
        return true;
    }

    function _allowAll(pluginId, names) {
        const granted = grantedPermissions(pluginId) ?? [];
        _recordAccess(pluginId, granted.concat(names.filter(name => granted.indexOf(name) === -1)));
        const without = keys => keys.filter(key => names.indexOf(key) === -1);
        const kept = _askedAccess(pluginId);
        if (kept.refused.concat(kept.declined).some(key => names.indexOf(key) !== -1))
            _setAsked(pluginId, {
                refused: without(kept.refused),
                declined: without(kept.declined)
            });
        const now = _sessionAsked(pluginId);
        if (now.refused.some(key => names.indexOf(key) !== -1))
            _setSession(pluginId, {
                refused: without(now.refused)
            });
    }

    // Why nothing of a plugin may run inside the shell, "" if it may. A plugin that asks to
    // be confined never runs with more than it asked for.
    function _keptOutOfShell(plugin) {
        if (plugin.grants)
            return I18n.tr("This plugin lists what it may access, and cannot be held to that here", "plugin load error, the plugin asks to be confined and the shell cannot confine it");
        if (AdminPolicy.sandboxedPluginsOnly && plugin.source === "user")
            return I18n.tr("Only plugins that run outside the shell are allowed on this system", "plugin load error, set by an administrator policy");
        return "";
    }

    // Plugin id -> who hears whether it started, for one whose worker has yet to say so.
    property var _awaited: ({})

    function _takeAwaited(pluginId) {
        const awaited = _awaited[pluginId];
        delete _awaited[pluginId];
        return awaited ?? null;
    }

    // How a start went that runStartupGate() took on, as `dms ipc call plugins` says it: PENDING
    // while its files are looked at, the user is asked, or its startup check runs.
    function startResult(pluginId) {
        if (_starts[pluginId] || _awaited[pluginId])
            return "PENDING";
        if (isPluginLoaded(pluginId))
            return "SUCCESS";
        return pluginLoadErrors[pluginId] ? "FAILED" : "PENDING";
    }

    function sandboxStarted(pluginId) {
        _takeAwaited(pluginId)?.settle(true);
    }

    function _startPlugin(pluginId, plugin, runtime, onResult) {
        const settle = (ok, reason) => {
            if (ok)
                _restoreDesktopWidgetsForPlugin(pluginId);
            if (onResult)
                onResult(ok, reason);
        };
        // Outside of the shell the plugin's worker runs the check, before anything else of it.
        // Nothing of a plugin runs inside the shell that the user has not allowed there, its
        // check included: loadPlugin says what is missing.
        if (runtime.sandboxed && !plugin.loaded) {
            _awaited[pluginId] = {
                settle: settle,
                told: !!onResult
            };
            if (!loadPlugin(pluginId))
                _takeAwaited(pluginId)?.settle(false);
            return;
        }
        if (!plugin.startupCheckPath || runtime.sandboxed || _refusedAccess(pluginId, plugin).length > 0 || _keptOutOfShell(plugin)) {
            settle(loadPlugin(pluginId));
            return;
        }

        let probe = null;
        let settled = false;
        const finish = result => {
            if (settled)
                return;
            settled = true;
            if (probe)
                probe.destroy();
            const err = _normalizeStartupError(result);
            if (err) {
                _startupFailed(pluginId, plugin, err, !onResult);
                if (onResult)
                    onResult(false);
                return;
            }
            _clearLoadError(pluginId);
            settle(loadPlugin(pluginId));
        };

        try {
            probe = _makeStartupCheckObject(pluginId, plugin);
            const check = probe?.check;
            if (typeof check !== "function")
                throw new Error("startupCheck has no check function");
            if (check.length >= 1)
                check(finish);
            else
                finish(check());
        } catch (e) {
            const message = String(e?.message || e);
            log.warn("startupCheck failed for", pluginId, message);
            finish(message);
        }
    }

    function _startupFailed(pluginId, plugin, err, toast) {
        _setLoadError(pluginId, err);
        const title = I18n.tr("%1 Startup Failed", "plugin error title, %1 is the plugin name").arg(plugin.name || pluginId);
        const body = err.details ? (err.title + "\n\n" + err.details) : err.title;
        if (toast)
            ToastService.showError(title, body, "", "plugin-startup-" + pluginId);
        pluginLoadFailed(pluginId, err.title);
    }

    // The startup check of a plugin that runs outside of the shell said no.
    function sandboxStartupFailed(pluginId, result) {
        const plugin = availablePlugins[pluginId];
        if (!plugin?.loaded)
            return;
        const awaited = _takeAwaited(pluginId);
        unloadPlugin(pluginId);
        _startupFailed(pluginId, plugin, _normalizeStartupError(result) ?? _normalizeStartupError("startupCheck failed"), !awaited?.told);
        awaited?.settle(false);
    }

    function disablePlugin(pluginId) {
        SettingsData.setPluginSetting(pluginId, "enabled", false);
        _cancelStart(pluginId);
        return unloadPlugin(pluginId);
    }

    function _restoreDesktopWidgetsForPlugin(pluginId) {
        if (typeof CacheData === "undefined" || !Array.isArray(CacheData.disabledDesktopWidgetsSnapshot) || CacheData.disabledDesktopWidgetsSnapshot.length === 0)
            return;
        const snapshotSet = new Set(CacheData.disabledDesktopWidgetsSnapshot);
        const restoredIds = new Set();
        for (const inst of SettingsData.desktopWidgetInstances || []) {
            if (inst.widgetType === pluginId && snapshotSet.has(inst.id)) {
                restoredIds.add(inst.id);
                SettingsData.updateDesktopWidgetInstance(inst.id, {
                    enabled: true
                });
            }
        }
        if (restoredIds.size > 0)
            CacheData.set("disabledDesktopWidgetsSnapshot", CacheData.disabledDesktopWidgetsSnapshot.filter(id => !restoredIds.has(id)));
    }

    function disableAllPlugins() {
        const ids = Object.keys(loadedPlugins);
        if (ids.length === 0)
            return [];
        const idSet = new Set(ids);
        const instanceIds = (SettingsData.desktopWidgetInstances || []).filter(inst => inst.enabled && idSet.has(inst.widgetType)).map(inst => inst.id);
        const existingWidgets = Array.isArray(CacheData.disabledDesktopWidgetsSnapshot) ? CacheData.disabledDesktopWidgetsSnapshot : [];
        CacheData.set("disabledDesktopWidgetsSnapshot", Array.from(new Set(existingWidgets.concat(instanceIds))));
        for (const instId of instanceIds) {
            SettingsData.updateDesktopWidgetInstance(instId, {
                enabled: false
            });
        }
        const existingPlugins = Array.isArray(CacheData.disabledPluginsSnapshot) ? CacheData.disabledPluginsSnapshot : [];
        CacheData.set("disabledPluginsSnapshot", Array.from(new Set(existingPlugins.concat(ids))));
        for (const id of ids)
            disablePlugin(id);
        return ids;
    }

    function restoreDisabledPlugins(onResult) {
        const snapshot = Array.isArray(CacheData.disabledPluginsSnapshot) ? CacheData.disabledPluginsSnapshot.slice() : [];
        CacheData.set("disabledPluginsSnapshot", []);
        const toEnable = snapshot.filter(id => availablePlugins[id] && !isPluginLoaded(id));
        if (toEnable.length === 0) {
            CacheData.set("disabledDesktopWidgetsSnapshot", []);
            if (onResult)
                onResult([]);
            return [];
        }
        let pending = toEnable.length;
        const failed = [];
        for (const id of toEnable) {
            enablePlugin(id, (ok, reason) => {
                if (!ok && reason !== "cancelled")
                    failed.push(id);
                if (--pending > 0)
                    return;
                if (onResult) {
                    onResult(failed);
                    return;
                }
                for (const failedId of failed) {
                    const plugin = availablePlugins[failedId];
                    const err = pluginLoadErrors[failedId];
                    const title = I18n.tr("%1 Startup Failed", "plugin error title, %1 is the plugin name").arg(plugin?.name || failedId);
                    const body = err ? (err.details ? (err.title + "\n\n" + err.details) : err.title) : I18n.tr("Failed to enable plugin: %1").arg(plugin?.name || failedId);
                    ToastService.showError(title, body, "", "plugin-startup-" + failedId);
                }
            });
        }
        return toEnable;
    }

    function reloadPlugin(pluginId) {
        if (!_preparePluginReload(pluginId))
            return false;
        const plugin = availablePlugins[pluginId];
        if (plugin)
            _loadPluginTranslations(pluginId, plugin.pluginDirectory);
        return runStartupGate(pluginId);
    }

    function ensureLauncherInstance(pluginId) {
        const existing = pluginInstances[pluginId];
        if (existing)
            return existing;
        const comp = pluginLauncherComponents[pluginId];
        if (!comp)
            return null;
        const props = {
            "pluginService": root
        };
        if (pluginRuntimes[pluginId]?.sandboxed)
            props.pluginId = pluginId;
        const instance = comp.createObject(pluginItemHost, props);
        if (!instance) {
            log.error("failed to instantiate launcher surface:", pluginId, comp.errorString());
            pluginLoadFailed(pluginId, comp.errorString());
            return null;
        }
        const newInstances = Object.assign({}, pluginInstances);
        newInstances[pluginId] = instance;
        pluginInstances = newInstances;
        return instance;
    }

    // !TODO: plugin API only; the launcher Controller now instantiates per query through ensureLauncherInstance
    function ensureLauncherInstances() {
        for (const pluginId in pluginLauncherComponents)
            ensureLauncherInstance(pluginId);
    }

    function togglePlugin(pluginId) {
        if (pluginRuntimes[pluginId]?.sandboxed)
            return PluginSandboxService.toggle(pluginId);
        const launcherInstance = pluginLauncherComponents[pluginId] ? ensureLauncherInstance(pluginId) : null;
        const instance = launcherInstance || pluginDaemonInstances[pluginId];
        if (!instance || typeof instance.toggle !== "function")
            return false;
        instance.toggle();
        return true;
    }

    function savePluginData(pluginId, key, value) {
        SettingsData.setPluginSetting(pluginId, key, value);
        pluginDataChanged(pluginId);
        return true;
    }

    function loadPluginData(pluginId, key, defaultValue) {
        const row = availablePlugins[pluginId]?.manifestSettings?.find(row => row.key === key);
        return row ? pluginSettings(pluginId)[key] : SettingsData.getPluginSetting(pluginId, key, defaultValue);
    }

    // All of a plugin's settings, the ones its manifest lists with their defaults.
    function pluginSettings(pluginId) {
        return ManifestSettings.resolve(availablePlugins[pluginId]?.manifestSettings ?? [], SettingsData.getPluginSettingsForPlugin(pluginId));
    }

    function resetPluginData(pluginId) {
        if (!pluginId)
            return false;
        // What the user decided about the plugin is not the plugin's data.
        const kept = reservedSettings.filter(key => key !== "enabled").map(key => [key, SettingsData.getPluginSetting(pluginId, key, undefined)]);
        SettingsData.clearPluginSettings(pluginId);
        for (const [key, value] of kept) {
            if (value !== undefined)
                SettingsData.setPluginSetting(pluginId, key, value);
        }
        pluginDataChanged(pluginId);
        if (loadedPlugins[pluginId])
            return reloadPlugin(pluginId);
        return true;
    }

    function getPluginPath(pluginId) {
        const plugin = availablePlugins[pluginId];
        if (!plugin)
            return "";
        return plugin.pluginDirectory || "";
    }

    function getPluginStatePath(pluginId) {
        return Paths.strip(Paths.state) + "/plugins/" + pluginId + "_state.json";
    }

    function loadPluginState(pluginId, key, defaultValue) {
        if (!_stateLoaded[pluginId])
            _loadStateFromDisk(pluginId);
        const state = _stateCache[pluginId];
        if (!state)
            return defaultValue;
        return state[key] !== undefined ? state[key] : defaultValue;
    }

    function savePluginState(pluginId, key, value) {
        if (!_stateLoaded[pluginId])
            _loadStateFromDisk(pluginId);
        if (!_stateCache[pluginId])
            _stateCache[pluginId] = {};
        _stateCache[pluginId][key] = value;
        _stateDirtyPlugins[pluginId] = true;
        _stateWriteTimer.restart();
        pluginStateChanged(pluginId);
    }

    function pluginStateKeys(pluginId) {
        if (!_stateLoaded[pluginId])
            _loadStateFromDisk(pluginId);
        return Object.keys(_stateCache[pluginId] || {});
    }

    function clearPluginState(pluginId) {
        _stateCache[pluginId] = {};
        _stateLoaded[pluginId] = true;
        _flushStateToDisk(pluginId);
        pluginStateChanged(pluginId);
    }

    function removePluginStateKey(pluginId, key) {
        if (!_stateCache[pluginId])
            return;
        delete _stateCache[pluginId][key];
        _stateDirtyPlugins[pluginId] = true;
        _stateWriteTimer.restart();
        pluginStateChanged(pluginId);
    }

    function _ensureStateDir() {
        if (_stateDirCreated)
            return;
        _stateDirCreated = true;
        Paths.mkdir(Paths.state + "/plugins");
    }

    function _loadStateFromDisk(pluginId) {
        _stateLoaded[pluginId] = true;
        _ensureStateDir();
        const path = getPluginStatePath(pluginId);
        try {
            const fv = stateLoadFvComp.createObject(root, {
                path: path
            });
            const raw = fv.text();
            if (raw && raw.trim()) {
                _stateCache[pluginId] = JSON.parse(raw);
            } else {
                _stateCache[pluginId] = {};
            }
            _stateWriters[pluginId] = fv;
        } catch (e) {
            _stateCache[pluginId] = {};
        }
    }

    function _flushStateToDisk(pluginId) {
        _ensureStateDir();
        const content = JSON.stringify(_stateCache[pluginId] || {}, null, 2);
        if (_stateWriters[pluginId]) {
            _stateWriters[pluginId].setText(content);
            return;
        }
        const path = getPluginStatePath(pluginId);
        try {
            const fv = stateLoadFvComp.createObject(root, {
                path: path
            });
            _stateWriters[pluginId] = fv;
            fv.setText(content);
        } catch (e) {
            log.warn("Failed to write state for", pluginId, e.message);
        }
    }

    Component {
        id: stateLoadFvComp
        FileView {
            blockLoading: true
            blockWrites: true
            atomicWrites: true
            // A plugin that has saved nothing yet has no file.
            printErrors: false
        }
    }

    function _flushDirtyStates() {
        const dirty = _stateDirtyPlugins;
        _stateDirtyPlugins = {};
        for (const pluginId in dirty)
            _flushStateToDisk(pluginId);
    }

    function _cleanupPluginStateWriter(pluginId) {
        if (!_stateWriters[pluginId])
            return;
        _stateWriters[pluginId].destroy();
        delete _stateWriters[pluginId];
    }

    function scanPlugins() {
        const userUrl = Paths.toFileUrl(root.pluginDirectory);
        const systemUrl = Paths.toFileUrl(root.systemPluginDirectory);
        userWatcher.folder = "";
        if (!AdminPolicy.disableUserPlugins)
            userWatcher.folder = userUrl;
        systemWatcher.folder = "";
        systemWatcher.folder = systemUrl;
        resyncDebounce.restart();
        checkPluginDirectoryExists();
    }

    function forceRescanPlugin(pluginId, onRescanned) {
        const plugin = availablePlugins[pluginId];
        if (!plugin || !plugin.manifestPath || !_preparePluginReload(pluginId)) {
            if (onRescanned)
                onRescanned();
            return;
        }
        const manifestPath = plugin.manifestPath;
        delete knownManifests[manifestPath];
        const newMap = Object.assign({}, availablePlugins);
        delete newMap[pluginId];
        availablePlugins = newMap;
        loadPluginManifestFile(manifestPath, plugin.source || "user", Date.now(), onRescanned);
    }

    function createPluginDirectory() {
        Quickshell.execDetached(["mkdir", "-p", pluginDirectory]);
        Qt.callLater(checkPluginDirectoryExists);
        return true;
    }

    function openPluginDirectory() {
        Qt.openUrlExternally(Paths.toFileUrl(pluginDirectory));
        return true;
    }

    // Launcher plugin helper functions
    function getLauncherPlugins() {
        const launchers = {};

        // Check plugins that have launcher components
        for (const pluginId in pluginLauncherComponents) {
            const plugin = availablePlugins[pluginId];
            if (plugin && plugin.loaded) {
                launchers[pluginId] = plugin;
            }
        }
        return launchers;
    }

    function getLauncherPlugin(pluginId) {
        const plugin = availablePlugins[pluginId];
        if (plugin && plugin.loaded && pluginLauncherComponents[pluginId]) {
            return plugin;
        }
        return null;
    }

    function getPluginTrigger(pluginId) {
        const plugin = getLauncherPlugin(pluginId);
        if (plugin) {
            // Check if noTrigger is set (always active mode)
            const noTrigger = SettingsData.getPluginSetting(pluginId, "noTrigger", false);
            if (noTrigger) {
                return "";
            }
            // Otherwise load the custom trigger, defaulting to plugin manifest trigger
            const customTrigger = SettingsData.getPluginSetting(pluginId, "trigger", undefined);
            return typeof customTrigger === "string" ? customTrigger : String(plugin.trigger || "!");
        }
        return null;
    }

    function getAllPluginTriggers() {
        const triggers = {};
        const launchers = getLauncherPlugins();

        for (const pluginId in launchers) {
            const trigger = getPluginTrigger(pluginId);
            if (trigger && trigger.trim() !== "") {
                triggers[trigger] = pluginId;
            }
        }
        return triggers;
    }

    function getPluginsWithEmptyTrigger() {
        const plugins = [];
        const launchers = getLauncherPlugins();

        for (const pluginId in launchers) {
            const trigger = getPluginTrigger(pluginId);
            if (!trigger || trigger.trim() === "") {
                plugins.push(pluginId);
            }
        }
        return plugins;
    }

    function getPluginViewPreference(pluginId) {
        const plugin = availablePlugins[pluginId];
        if (!plugin)
            return null;

        return {
            mode: plugin.viewMode || null,
            enforced: plugin.viewModeEnforced === true
        };
    }

    function getGlobalVar(pluginId, varName, defaultValue) {
        if (globalVars[pluginId] && varName in globalVars[pluginId]) {
            return globalVars[pluginId][varName];
        }
        return defaultValue;
    }

    function setGlobalVar(pluginId, varName, value) {
        const newGlobals = Object.assign({}, globalVars);
        if (!newGlobals[pluginId]) {
            newGlobals[pluginId] = {};
        }
        newGlobals[pluginId] = Object.assign({}, newGlobals[pluginId]);
        newGlobals[pluginId][varName] = value;
        globalVars = newGlobals;
        globalVarChanged(pluginId, varName);
    }

    // The directory ignores the query; it keys the on-disk thumbnail cache so an updated plugin gets a fresh render.
    function previewVersion(plugin) {
        var stamp = plugin.updated_at || plugin.version || "";
        return stamp ? "?v=" + encodeURIComponent(stamp) : "";
    }

    function previewUrl(plugin) {
        if (!plugin)
            return "";
        if (plugin.previewUrl)
            return plugin.previewUrl;
        if (plugin.id)
            return previewApiBase + plugin.id + previewVersion(plugin);
        return plugin.screenshot || "";
    }

    // 16:10 screenshot-only render; the full preview card bakes in title text the card already shows
    function thumbUrl(plugin) {
        if (!plugin)
            return "";
        if (plugin.thumbUrl)
            return plugin.thumbUrl;
        if (plugin.id)
            return previewApiBase + plugin.id + "/thumb" + previewVersion(plugin);
        return "";
    }

    function heroUrl(plugin) {
        if (!plugin)
            return "";
        return plugin.screenshot || previewUrl(plugin);
    }

    function statusTone(status) {
        switch (status) {
        case "broken":
            return "error";
        case "unmaintained":
            return "warning";
        case "reviewed":
            return "info";
        default:
            return "outline";
        }
    }

    function statusLabel(status) {
        switch (status) {
        case "broken":
            return I18n.tr("broken", "plugin status");
        case "unmaintained":
            return I18n.tr("unmaintained", "plugin status");
        case "deprecated":
            return I18n.tr("deprecated", "plugin status");
        case "reviewed":
            return I18n.tr("reviewed", "plugin status");
        default:
            return status;
        }
    }

    function badgeTone(tone) {
        switch (tone) {
        case "secondary":
            return Theme.secondary;
        case "warning":
            return Theme.warning;
        case "error":
            return Theme.error;
        case "info":
            return Theme.info;
        case "outline":
            return Theme.outline;
        default:
            return Theme.primary;
        }
    }

    function badgeModel(plugin) {
        if (!plugin || (!plugin.id && !plugin.name))
            return [];
        var badges = [];
        if (plugin.featured)
            badges.push({
                label: I18n.tr("featured", "adjective, lowercase plugin badge"),
                icon: "star",
                tone: "secondary"
            });
        if (plugin.firstParty)
            badges.push({
                label: I18n.tr("official", "adjective, lowercase first party plugin or registry badge"),
                icon: "verified",
                tone: "primary"
            });
        else
            badges.push({
                label: I18n.tr("3rd party"),
                icon: "",
                tone: "warning"
            });
        var recency = PluginRanking.recency(plugin);
        if (recency)
            badges.push({
                label: recency === "new" ? I18n.tr("new", "adjective, lowercase plugin badge, recently added") : I18n.tr("updated", "adjective, lowercase plugin badge, recently updated"),
                icon: recency === "new" ? "fiber_new" : "update",
                tone: "secondary"
            });
        var status = plugin.status || [];
        for (var i = 0; i < status.length; i++)
            badges.push({
                label: statusLabel(status[i]),
                icon: "",
                tone: statusTone(status[i])
            });
        return badges;
    }

    property var installingPlugins: ({})

    // The plugin removed last ({id, name, wasEnabled}), kept a few seconds so the plugins page can offer to put it back.
    property var lastUninstalledPlugin: null

    Timer {
        id: undoUninstallTimer
        interval: Timing.holdExtraLong
        onTriggered: root.lastUninstalledPlugin = null
    }

    // Only a registry plugin (one with a repo in the installed list) can be put back:
    // a plugin the registry does not know would otherwise be swapped for another one.
    function noteUninstalled(pluginId, pluginName, wasEnabled, repo) {
        // It was allowed the plugin that is gone, not whatever is installed in its place. An
        // empty record and not none, which would be a plugin from before there was one.
        if (grantedPermissions(pluginId) !== null)
            SettingsData.setPluginSetting(pluginId, "grantedPermissions", []);
        for (const key of ["grantedTo", "runInShell", "askedAccess"])
            SettingsData.removePluginSetting(pluginId, key);
        delete _sessionAccess[pluginId];
        if (!repo) {
            undoUninstallTimer.stop();
            lastUninstalledPlugin = null;
            return;
        }
        lastUninstalledPlugin = {
            id: pluginId,
            name: pluginName || pluginId,
            wasEnabled: wasEnabled === true
        };
        undoUninstallTimer.restart();
    }

    function undoUninstall() {
        const plugin = lastUninstalledPlugin;
        if (!plugin)
            return;
        undoUninstallTimer.stop();
        lastUninstalledPlugin = null;
        installFromRegistry(plugin.id, plugin.name, plugin.wasEnabled);
    }

    // Plugin id -> id of the user's own +1 reaction on the registry issue, once a click has found or created it.
    property var upvotedPlugins: ({})
    // Plugin id -> what this session changed on top of the registry count (+1, 0 or -1).
    property var upvoteDeltas: ({})
    property var upvotingPlugins: ({})

    function upvoteCount(plugin) {
        return PluginRanking.upvoteCount(plugin.upvotes, upvoteDeltas[plugin.id]);
    }

    function _setUpvote(pluginId, reactionId, delta) {
        const voted = Object.assign({}, upvotedPlugins);
        if (reactionId)
            voted[pluginId] = reactionId;
        else
            delete voted[pluginId];
        upvotedPlugins = voted;
        upvoteDeltas = Object.assign({}, upvoteDeltas, {
            [pluginId]: delta
        });
    }

    function _setUpvoting(pluginId, active) {
        const pending = Object.assign({}, upvotingPlugins);
        if (active)
            pending[pluginId] = true;
        else
            delete pending[pluginId];
        upvotingPlugins = pending;
    }

    // One click: a thumbs-up on the plugin's GitHub issue through the gh CLI when
    // it is installed and signed in, otherwise the issue opens in the browser.
    // One click votes, a second click on a vote takes it back. GitHub keeps one +1 per account.
    function upvotePlugin(plugin) {
        if (!plugin || !plugin.issueUrl || upvotingPlugins[plugin.id])
            return;
        const path = PluginRanking.issueReactionsPath(plugin.issueUrl);
        if (!path) {
            if (/^https:\/\//.test(plugin.issueUrl))
                Qt.openUrlExternally(plugin.issueUrl);
            return;
        }
        const pluginId = plugin.id;
        const issueUrl = plugin.issueUrl;
        const delta = upvoteDeltas[pluginId] || 0;
        const ownReaction = upvotedPlugins[pluginId];
        _setUpvoting(pluginId, true);
        if (ownReaction) {
            Proc.runCommand("plugin-upvote-" + pluginId, ["gh", "api", "--method", "DELETE", path + "/" + ownReaction], (output, exitCode) => {
                _setUpvoting(pluginId, false);
                if (exitCode !== 0) {
                    root.log.warn("gh upvote removal failed", pluginId, exitCode);
                    ToastService.showInfo(I18n.tr("Opening GitHub to remove the upvote", "plugin upvote toast, shown when the GitHub CLI is missing or signed out"));
                    Qt.openUrlExternally(issueUrl);
                    return;
                }
                _setUpvote(pluginId, 0, PluginRanking.nextUpvoteDelta(delta, true, false));
                ToastService.showInfo(I18n.tr("Upvote removed", "plugin upvote toast"));
            }, 0, 15000);
            return;
        }
        Proc.runCommand("plugin-upvote-" + pluginId, ["gh", "api", "--include", "--method", "POST", path, "-f", "content=+1"], (output, exitCode) => {
            _setUpvoting(pluginId, false);
            const reactionId = exitCode === 0 ? PluginRanking.reactionId(output) : 0;
            if (!reactionId) {
                root.log.warn("gh upvote failed", pluginId, exitCode);
                ToastService.showInfo(I18n.tr("Opening GitHub to upvote", "plugin upvote toast, shown when the GitHub CLI is missing or signed out"));
                Qt.openUrlExternally(issueUrl);
                return;
            }
            const added = /^HTTP\/\S+ 201/.test(output || "");
            _setUpvote(pluginId, reactionId, PluginRanking.nextUpvoteDelta(delta, false, added));
            ToastService.showInfo(added ? I18n.tr("Upvoted on GitHub", "plugin upvote toast") : I18n.tr("Already upvoted, click again to remove", "plugin upvote toast"));
        }, 0, 15000);
    }

    Component {
        id: installedPluginWaiter
        Timer {
            id: waiter
            required property string pluginId
            required property var done
            interval: Timing.timeout
            running: true

            function complete() {
                if (!root.availablePlugins[pluginId])
                    return;
                stop();
                root.enablePlugin(pluginId, (ok, reason) => {
                    // Installed, and left off.
                    if (!ok && reason === "cancelled") {
                        done(true, "");
                        destroy();
                        return;
                    }
                    if (!ok) {
                        const error = root.pluginLoadErrors[pluginId];
                        const message = error ? [error.title, error.details].filter(Boolean).join("\n") : I18n.tr("Failed to enable plugin: %1", "plugin error message, %1 is the plugin name or id").arg(pluginId);
                        done(false, message);
                        destroy();
                        return;
                    }
                    const plugin = root.availablePlugins[pluginId];
                    if (plugin?.type === "desktop") {
                        const config = DesktopWidgetRegistry.getDefaultConfig(pluginId);
                        SettingsData.createDesktopWidgetInstance(pluginId, plugin.name || pluginId, config);
                    }
                    done(true, "");
                    destroy();
                });
            }

            onTriggered: {
                done(false, I18n.tr("Installed plugin could not be loaded: %1", "plugin manifest unavailable after installation").arg(pluginId));
                destroy();
            }
            Component.onCompleted: complete()
            property Connections pluginChanges: Connections {
                target: root
                function onPluginListUpdated() {
                    if (waiter.running)
                        waiter.complete();
                }
            }
        }
    }

    function installFromRegistry(pluginId, pluginName, enableAfterInstall, onDone) {
        if (installingPlugins[pluginId])
            return;
        installingPlugins = Object.assign({}, installingPlugins, {
            [pluginId]: true
        });
        const finish = (success, error, external) => {
            const pending = Object.assign({}, installingPlugins);
            delete pending[pluginId];
            installingPlugins = pending;
            if (!external)
                registryInstallFinished(pluginId, success);
            if (onDone) {
                onDone(success, error);
                return;
            }
            if (!success)
                ToastService.showError(error);
        };
        DMSService.install(pluginId, response => {
            if (response.error) {
                finish(false, I18n.tr("Install failed: %1", "installation error").arg(response.error));
                return;
            }
            // A plugin installed into another app never shows up in the shell's scan or settings.
            if (response.result?.external) {
                finish(true, "", true);
                return;
            }
            scanPlugins();
            if (!enableAfterInstall) {
                finish(true, "");
                return;
            }
            installedPluginWaiter.createObject(root, {
                pluginId: pluginId,
                done: finish
            });
        });
    }

    function checkPluginCompatibility(requiresDms) {
        if (!requiresDms)
            return true;
        return ShellVersionService.checkVersionRequirement(requiresDms, ShellVersionService.getParsedShellVersion());
    }

    function getIncompatiblePlugins() {
        const result = [];
        for (const pluginId in availablePlugins) {
            const plugin = availablePlugins[pluginId];
            if (plugin.loaded && plugin.requires_dms && !checkPluginCompatibility(plugin.requires_dms)) {
                result.push(plugin);
            }
        }
        return result;
    }

    readonly property string _ipcIdPattern: "^[a-zA-Z0-9_\\-:]{1,64}$"

    IpcHandler {
        target: "plugin-scan"

        function scan(): string {
            root.scanPlugins();
            return `SCAN_TRIGGERED: ${Object.keys(root.availablePlugins).length} known before debounce`;
        }

        function rescan(pluginId: string): string {
            if (!pluginId)
                return "ERROR: rescan requires a pluginId";
            if (!new RegExp(root._ipcIdPattern).test(pluginId))
                return `ERROR: invalid pluginId '${pluginId}' (allowed: [a-zA-Z0-9_\\-:]{1,64})`;
            if (!(pluginId in root.availablePlugins))
                return `ERROR: unknown pluginId '${pluginId}' (try 'list' first)`;
            root.forceRescanPlugin(pluginId);
            return `RESCAN_TRIGGERED: ${pluginId}`;
        }

        function reload(pluginId: string): string {
            if (!pluginId)
                return "ERROR: reload requires a pluginId";
            if (!new RegExp(root._ipcIdPattern).test(pluginId))
                return `ERROR: invalid pluginId '${pluginId}' (allowed: [a-zA-Z0-9_\\-:]{1,64})`;
            if (!(pluginId in root.availablePlugins))
                return `ERROR: unknown pluginId '${pluginId}'`;
            root.reloadPlugin(pluginId);
            return `RELOAD_TRIGGERED: ${pluginId}`;
        }

        function list(): string {
            const ids = Object.keys(root.availablePlugins);
            const cap = 256;
            const n = Math.min(ids.length, cap);
            const lines = [];
            for (let i = 0; i < n; i++) {
                const id = ids[i];
                if (!new RegExp(root._ipcIdPattern).test(id))
                    continue;
                const p = root.availablePlugins[id];
                const safeName = String(p.name || "").replace(/[\t\n\r]/g, " ");
                lines.push(`${id}\t${p.loaded ? "loaded" : "unloaded"}\t${p.type || "unknown"}\t${safeName}`);
            }
            const header = `# count=${ids.length} returned=${n}${ids.length > n ? " (truncated, see cap)" : ""}`;
            return header + "\n" + lines.join("\n");
        }

        function status(pluginId: string): string {
            if (!pluginId)
                return "ERROR: status requires a pluginId";
            if (!new RegExp(root._ipcIdPattern).test(pluginId))
                return `ERROR: invalid pluginId '${pluginId}'`;
            const plugin = root.availablePlugins[pluginId];
            if (!plugin)
                return `ERROR: unknown pluginId '${pluginId}'`;
            const errObj = root.pluginLoadErrors[pluginId];
            const err = errObj ? (errObj.title || "") : "";
            const safeErr = String(err).replace(/[\t\n\r]/g, " ");
            return `${plugin.loaded ? "loaded" : "unloaded"}\t${plugin.type || ""}\t${safeErr}`;
        }
    }
}
