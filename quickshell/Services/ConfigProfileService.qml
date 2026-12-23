pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/settings/ConfigProfiles.js" as Profiles
import "../DCommon/Common/settings/SpecUtil.js" as SpecUtil

Singleton {
    id: root
    readonly property var log: Log.scoped("ConfigProfileService")

    readonly property string profilesDir: Paths.strip(Paths.config) + "/profiles"
    readonly property string _snapshotFile: Paths.strip(Paths.cache) + "/config-profile-snapshot.json"

    property var profiles: []
    // Folder name -> { state: "ok" | "broken" | "missing", profile, text }
    property var _entries: ({})
    property var _views: ({})
    property var _folderIds: []
    property bool _folderExists: false
    property bool _folderReady: false
    property bool _scanned: false
    property bool _started: false
    property var _creating: ({})
    property var _deleting: ({})
    property bool _applying: false
    // True from a request until the overlay has revealed the result (or a limit timer ended it).
    property bool switching: false
    readonly property bool switchHeld: Object.keys(_held).length > 0
    property var _held: ({})
    property var _pending: null
    property var _queued: null
    property string _activated: ""
    // Starts true so the first sync also compares settings changed while the shell was down.
    property bool _settingsDirty: true
    property bool _wantsDefault: false
    property string capturingId: ""
    property string screenshotTargetId: ""
    property var draft: null
    property string _pendingImport: ""
    // The active profile as it was stored when it became active.
    property var _snapshot: null
    property bool _snapshotRead: false
    readonly property var imageExtensions: ["jpg", "jpeg", "png", "bmp", "gif", "webp", "jxl", "avif", "heif", "exr", "svg"]
    readonly property var _groupLabels: ({
            "colors": I18n.tr("Theme"),
            "wallpaper": I18n.tr("Wallpaper"),
            "dark_mode": I18n.tr("Dark mode"),
            "app_theming": I18n.tr("App theming"),
            "interface_style": I18n.tr("Interface style"),
            "shadows": I18n.tr("Shadows"),
            "bar": I18n.tr("Bar"),
            "frame": I18n.tr("Frame"),
            "dock": I18n.tr("Dock"),
            "desktop_widgets": I18n.tr("Desktop widgets"),
            "control_center": I18n.tr("Control Center"),
            "dashboard": I18n.tr("Dashboard"),
            "displays": I18n.tr("Display assignment"),
            "fonts_motion": I18n.tr("Fonts & motion"),
            "icons": I18n.tr("Icons"),
            "cursor": I18n.tr("Cursor"),
            "date_time": I18n.tr("Date & time"),
            "weather": I18n.tr("Weather"),
            "lock_screen": I18n.tr("Lock screen"),
            "launcher": I18n.tr("Launcher"),
            "notifications": I18n.tr("Notifications"),
            "osd": I18n.tr("On-screen displays"),
            "sound_media": I18n.tr("Sound & media"),
            "plugins": I18n.tr("Plugins"),
            "general": I18n.tr("General")
        })
    readonly property var _categoryLabels: ({
            "theme": I18n.tr("Theme & colors"),
            "layout": I18n.tr("Layout"),
            "appearance": I18n.tr("Appearance"),
            "other": I18n.tr("Other")
        })

    readonly property bool ready: _scanned && SettingsData._hasLoaded && SessionData._hasLoaded && !SettingsData._parseError && !SessionData._parseError && !SettingsData._pluginParseError
    readonly property string activeProfileId: profiles.some(p => p.id === SessionData.activeConfigProfile) ? SessionData.activeConfigProfile : ""
    readonly property var activeProfile: find(activeProfileId)
    readonly property bool screenshotPending: screenshotTargetId !== "" && capturingId === ""
    // Users who never opened profiles have no pointer; the folder is only scanned once one is set or requested.
    readonly property bool _wanted: SessionData.activeConfigProfile !== "" || _wantsDefault

    signal liveChanged
    signal profileImported(string id)
    signal screenshotEnded(string id)
    signal pickerToggleRequested

    on_WantedChanged: _start()
    Component.onCompleted: _start()

    onReadyChanged: {
        if (ready && _wantsDefault)
            ensureDefault();
        _ensureSnapshot();
    }
    onActiveProfileIdChanged: _ensureSnapshot()

    // The folder must exist before the model is pointed at it, or it never becomes Ready.
    function _start() {
        if (_started || !_wanted)
            return;
        _started = true;
        Proc.runCommand(null, ["mkdir", "-p", "--", profilesDir], (output, exitCode) => {
            if (exitCode !== 0) {
                root.log.warn("Failed to create", root.profilesDir, output);
                ToastService.showError(I18n.tr("Failed to save profile"), root.profilesDir);
                return;
            }
            root._folderExists = true;
        });
    }

    // Without a folder the model lists the working directory, so it only exists once there is one.
    Loader {
        id: folderLoader
        active: root._folderExists
        sourceComponent: FolderListModel {
            folder: Paths.toFileUrl(root.profilesDir)
            showDirs: true
            showFiles: false
            showDotAndDotDot: false
            showHidden: false
            onCountChanged: root._scanFolder()
            onStatusChanged: root._scanFolder()
        }
    }

    Loader {
        id: snapshotLoader
        active: root._started
        sourceComponent: FileView {
            path: root._snapshotFile
            blockLoading: true
            atomicWrites: true
            printErrors: false
            onLoaded: root._readSnapshot(text(), "")
            onLoadFailed: error => root._readSnapshot(null, error === FileViewError.FileNotFound ? "" : FileViewError.toString(error))
            onSaveFailed: error => root.log.warn("Failed to save", path, FileViewError.toString(error))
        }
    }

    Component {
        id: profileView

        FileView {
            required property string profileId

            blockLoading: true
            blockWrites: true
            atomicWrites: true
            watchChanges: true
            printErrors: false
            onLoaded: root._loaded(profileId, text())
            onLoadFailed: error => root._loadFailed(profileId, error === FileViewError.FileNotFound, error)
            onFileChanged: reload()
            onSaveFailed: error => {
                root.log.warn("Failed to save", path, error);
                ToastService.showError(I18n.tr("Failed to save profile"), FileViewError.toString(error));
            }
        }
    }

    Connections {
        target: SettingsData
        function onSettingsSaved() {
            root._settingsDirty = true;
            root.liveChanged();
            root._scheduleSync();
        }
    }

    Connections {
        target: SessionData
        function onSaved() {
            root.liveChanged();
            root._scheduleSync();
        }

        function onConfigProfileOrderChanged() {
            root._refresh();
        }
    }

    Timer {
        id: syncTimer
        interval: Timing.settleSlow
        onTriggered: root._sync()
    }

    Timer {
        id: applyLimit
        interval: Timing.settleSlow
        onTriggered: root.applySwitch()
    }

    Timer {
        id: endLimit
        interval: Timing.holdLong
        onTriggered: root.endSwitch()
    }

    Timer {
        id: captureTimer
        interval: Timing.debounceLong
        onTriggered: root._runCapture()
    }

    function _scanFolder() {
        const model = folderLoader.item;
        if (model?.status !== FolderListModel.Ready)
            return;
        const names = [];
        for (let i = 0; i < model.count; i++)
            names.push(model.get(i, "fileName"));
        _setFolders(names);
    }

    // Ids end up in paths that are removed with rm -rf.
    function _validId(id) {
        return typeof id === "string" && /^[\w-]+$/.test(id);
    }

    // Registered before the path is set: a blocking load can already write (normalization) through it.
    function _createView(id) {
        const view = profileView.createObject(root, {
            "profileId": id
        });
        _views[id] = view;
        view.path = profilesDir + "/" + id + "/profile.json";
        return view;
    }

    function _removeView(id) {
        _views[id]?.destroy();
        delete _views[id];
        delete _entries[id];
    }

    function _setFolders(names) {
        for (const name of _folderIds) {
            if (!names.includes(name))
                _removeView(name);
        }
        for (const name of names) {
            if (!_views[name] && !_deleting[name])
                _createView(name);
        }
        _folderIds = names;
        _folderReady = true;
        _refresh();
    }

    function _orderIds() {
        const order = SessionData.configProfileOrder;
        return Array.isArray(order) ? order.filter(id => typeof id === "string") : [];
    }

    function _refresh() {
        const order = _orderIds();
        const rank = id => {
            const i = order.indexOf(id);
            return i < 0 ? order.length : i;
        };
        profiles = Object.values(_entries).filter(e => e.state === "ok").map(e => e.profile).sort((a, b) => rank(a.id) - rank(b.id) || (a.created || 0) - (b.created || 0) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
        _scanned = _folderReady && _folderIds.every(name => _entries[name] || _deleting[name]);
        if (_pendingImport && find(_pendingImport)) {
            const id = _pendingImport;
            _pendingImport = "";
            profileImported(id);
        }
    }

    function _parseProfile(id, text) {
        if (!_validId(id))
            throw new Error("invalid profile id");
        const data = JSON.parse(text);
        if (!data || typeof data !== "object" || Array.isArray(data))
            throw new Error("not a JSON object");
        if (data.version > 1)
            throw new Error("written by a newer shell (version " + data.version + ")");
        if (typeof data.name !== "string" || !data.name.trim())
            throw new Error("missing name");
        if (!Array.isArray(data.groups))
            throw new Error("missing groups");
        data.groups = Profiles.renamed(data.groups);
        Profiles.upgradeUnits(data.settings);
        data.id = id;
        return data;
    }

    function _markBroken(id, text, message) {
        const prev = _entries[id];
        _entries[id] = {
            "state": "broken",
            "text": text
        };
        if (prev?.state === "broken" && prev.text === text)
            return;
        log.warn(id + "/profile.json is unreadable and stays untouched:", message);
        Qt.callLater(() => ToastService.showError(I18n.tr("Failed to parse %1").arg(id + "/profile.json"), message));
    }

    function _loaded(id, text) {
        let loaded;
        try {
            loaded = _parseProfile(id, text);
        } catch (e) {
            _markBroken(id, text, e.message || String(e));
            _refresh();
            return;
        }
        const prev = _entries[id];
        if (prev?.state === "ok" && SpecUtil.stableStringify(_fileForm(prev.profile)) === SpecUtil.stableStringify(_fileForm(loaded)))
            return;
        _entries[id] = {
            "state": "ok",
            "profile": loaded
        };
        _refresh();
        const migrated = Profiles.migrate(loaded, SettingsData.settingsConfigVersion, SessionData.sessionConfigVersion, SessionData);
        if (migrated)
            _write(migrated);
    }

    function _loadFailed(id, notFound, error) {
        if (_creating[id])
            return;
        if (notFound)
            _entries[id] = {
                "state": "missing"
            };
        else
            _markBroken(id, null, FileViewError.toString(error));
        _refresh();
    }

    function _fileForm(profile) {
        const out = Object.assign({
            "version": 1
        }, profile);
        delete out.id;
        return out;
    }

    function _write(profile) {
        const id = profile?.id;
        if (!_validId(id) || _entries[id]?.state === "broken") {
            ToastService.showError(I18n.tr("Failed to save profile"));
            return false;
        }
        _entries[id] = {
            "state": "ok",
            "profile": profile
        };
        _refresh();
        if (_views[id]) {
            _views[id].setText(JSON.stringify(_fileForm(profile), null, 2));
            return true;
        }
        if (_creating[id])
            return true;
        _creating[id] = true;
        Proc.runCommand(null, ["mkdir", "-p", "--", profilesDir + "/" + id], (output, exitCode) => {
            const latest = root._entries[id]?.state === "ok" ? root._entries[id].profile : null;
            if (exitCode !== 0 || !latest) {
                delete root._creating[id];
                if (exitCode !== 0) {
                    root.log.warn("Failed to create profile folder:", id, output);
                    ToastService.showError(I18n.tr("Failed to save profile"), String(output || "").trim());
                }
                return;
            }
            if (!root._views[id])
                root._createView(id);
            delete root._creating[id];
            root._views[id].setText(JSON.stringify(root._fileForm(latest), null, 2));
        });
        return true;
    }

    function find(id) {
        return profiles.find(p => p.id === id) ?? null;
    }

    // An unknown or empty id selects a new profile.
    function selectForSettings(id, imported) {
        const profile = find(id);
        SettingsUiState.selectedConfigProfileId = profile ? id : "";
        SettingsUiState.selectedConfigProfileImported = !!imported;
        SettingsUiState.selectedWidgetTitle = profile?.name ?? I18n.tr("New profile");
    }

    function _isNewer(profile) {
        return Profiles.isNewer(profile, SettingsData.settingsConfigVersion, SessionData.sessionConfigVersion);
    }

    function _current() {
        return {
            "settings": SettingsData.profileSettingsSnapshot(),
            "session": SessionData.profileValues(Profiles.sessionKeys(Profiles.GROUPS)),
            "pluginSettings": SettingsData.pluginSettings
        };
    }

    function _captureInto(profile, groups, current) {
        const data = Profiles.capture(groups, current.settings, current.session, current.pluginSettings);
        if (!data)
            return null;
        const out = {
            "id": profile.id,
            "name": profile.name,
            "groups": data.groups,
            "sync": !!profile.sync,
            "configVersion": SettingsData.settingsConfigVersion,
            "sessionConfigVersion": SessionData.sessionConfigVersion,
            "settings": data.settings,
            "session": data.session,
            "thumbnail": profile.thumbnail || "",
            "thumbnailUpdated": profile.thumbnailUpdated || 0,
            "created": profile.created || Date.now()
        };
        if (data.pluginSettings)
            out.pluginSettings = data.pluginSettings;
        return out;
    }

    function _sameData(a, b) {
        const data = p => SpecUtil.stableStringify([p.groups, p.configVersion, p.sessionConfigVersion, p.settings, p.session, p.pluginSettings ?? null]);
        return data(a) === data(b);
    }

    function _scheduleSync() {
        if (_applying || !ready || !activeProfile?.sync || _isNewer(activeProfile))
            return;
        syncTimer.restart();
    }

    // Session saves are frequent and mostly outside any profile, so alone they only compare its session keys.
    function _sync() {
        if (_applying || !ready)
            return;
        const profile = activeProfile;
        const settingsDirty = _settingsDirty;
        _settingsDirty = false;
        if (!settingsDirty && profile && SpecUtil.stableStringify(SessionData.profileValues(Profiles.sessionKeys(profile.groups))) === SpecUtil.stableStringify(profile.session ?? {}))
            return;
        _syncProfile(profile);
    }

    function _syncProfile(profile) {
        if (!profile?.sync || _isNewer(profile))
            return;
        const next = _captureInto(profile, profile.groups, _current());
        if (next && !_sameData(profile, next))
            _write(next);
    }

    function ensureDefault() {
        if (!ready) {
            _wantsDefault = true;
            return;
        }
        _wantsDefault = false;
        if (Object.values(_entries).some(e => e.state !== "missing"))
            return;
        const created = _captureInto({
            "id": _generateId(),
            "name": I18n.tr("Default", "name of the first config profile"),
            "sync": true
        }, Profiles.GROUPS, _current());
        if (_write(created))
            SessionData.set("activeConfigProfile", created.id);
    }

    function groupLabel(id) {
        if (id === "compositor")
            return CompositorService.displayName;
        return _groupLabels[id] ?? id;
    }

    function categoryLabel(id) {
        return _categoryLabels[id] ?? id;
    }

    function _generateId() {
        return "profile_" + Date.now() + "_" + Math.random().toString(36).slice(2, 9);
    }

    function createProfile(name, groups, sync, ignoreDraft) {
        const trimmed = (name || "").trim();
        if (!ready || !trimmed)
            return "";
        const fromDraft = ignoreDraft ? null : draft;
        const created = _captureInto({
            "id": fromDraft?.id || _generateId(),
            "name": trimmed,
            "sync": sync ?? true,
            "thumbnail": fromDraft?.thumbnail,
            "thumbnailUpdated": fromDraft?.thumbnailUpdated
        }, groups ?? Profiles.GROUPS, _current());
        if (!created || !_write(created))
            return "";
        if (fromDraft)
            draft = null;
        return created.id;
    }

    function updateProfile(id, name, groups, sync) {
        const profile = find(id);
        const trimmed = (name || "").trim();
        if (!ready || !profile || !trimmed)
            return false;
        let next;
        if (_isNewer(profile)) {
            const sameScope = SpecUtil.stableStringify(Profiles.normalize(groups)) === SpecUtil.stableStringify(Profiles.normalize(profile.groups));
            if (!sameScope || !!sync !== !!profile.sync)
                return false;
            next = Object.assign({}, profile, {
                "name": trimmed
            });
        } else {
            next = Profiles.rescope(profile, groups, _current(), SettingsData.settingsConfigVersion, SessionData.sessionConfigVersion);
            if (!next)
                return false;
            next.name = trimmed;
            next.sync = !!sync;
        }
        if (!_write(next))
            return false;
        if (next.sync && !profile.sync && id === activeProfileId)
            _syncProfile(next);
        return true;
    }

    function updateFromCurrent(id) {
        const profile = find(id);
        if (!ready || !profile || _isNewer(profile))
            return false;
        const next = _captureInto(profile, profile.groups, _current());
        return !!next && _write(next);
    }

    function deleteProfile(id) {
        if (!ready || !find(id) || id === activeProfileId)
            return false;
        if (screenshotTargetId === id)
            cancelScreenshot();
        _removeView(id);
        _deleting[id] = true;
        _refresh();
        Proc.runCommand(null, ["rm", "-rf", "--", profilesDir + "/" + id], (output, exitCode) => {
            delete root._deleting[id];
            if (exitCode !== 0) {
                root.log.warn("Failed to remove profile folder:", id, output);
                ToastService.showError(I18n.tr("Failed to delete profile", "toast title, config profile"));
                root._scanFolder();
                return;
            }
            ToastService.showInfo(I18n.tr("Profile deleted"));
        });
        return true;
    }

    function _isImageName(name) {
        const ext = /^preview\.(\w+)$/.exec(name || "")?.[1];
        return !!ext && imageExtensions.includes(ext.toLowerCase());
    }

    function _removeImage(id, name) {
        if (!_validId(id) || !_isImageName(name) || _entries[id]?.state === "broken")
            return;
        if (find(id)?.thumbnail === name || (draft?.id === id && draft.thumbnail === name))
            return;
        Proc.runCommand(null, ["rm", "-f", "--", profilesDir + "/" + id + "/" + name], () => {});
    }

    function startDraft() {
        discardDraft();
        const id = _generateId();
        draft = {
            "id": id,
            "thumbnail": "",
            "thumbnailUpdated": 0
        };
        Proc.runCommand(null, ["mkdir", "-p", "--", profilesDir + "/" + id], (output, exitCode) => {
            if (exitCode !== 0)
                root.log.warn("Failed to create profile folder:", id, output);
        });
        _sweep();
        return id;
    }

    function discardDraft() {
        const old = draft;
        if (!old)
            return;
        if (screenshotTargetId === old.id)
            cancelScreenshot();
        draft = null;
        if (_validId(old.id) && (_entries[old.id]?.state ?? "missing") === "missing" && !_creating[old.id])
            Proc.runCommand(null, ["rm", "-rf", "--", profilesDir + "/" + old.id], () => {});
    }

    function _sweep() {
        if (!ready)
            return;
        Proc.runCommand(null, ["find", profilesDir, "-mindepth", "1", "-maxdepth", "1", "-type", "d", "!", "-exec", "test", "-e", "{}/profile.json", "-o", "-L", "{}/profile.json", ";", "-printf", "%f\\n"], (output, exitCode) => {
            if (exitCode !== 0 || !root.ready)
                return;
            const stale = output.split("\n").filter(name => root._validId(name) && root.draft?.id !== name && !root._creating[name] && !root._deleting[name] && (root._entries[name]?.state ?? "missing") === "missing");
            if (stale.length)
                Proc.runCommand(null, ["rm", "-rf", "--"].concat(stale.map(name => root.profilesDir + "/" + name)), () => {});
        });
    }

    function _hasTarget(id) {
        return !!id && (!!find(id) || draft?.id === id);
    }

    function _imageFailed(id, name, output) {
        log.warn("Failed to save profile image:", id, output);
        _removeImage(id, name);
        if (_hasTarget(id))
            ToastService.showError(I18n.tr("Failed to save profile"));
    }

    function _applyImage(id, name) {
        const fields = {
            "thumbnail": name,
            "thumbnailUpdated": Date.now()
        };
        const profile = find(id);
        let old = "";
        if (profile) {
            old = profile.thumbnail;
            if (!_write(Object.assign({}, profile, fields)))
                return false;
        } else if (draft?.id === id) {
            old = draft.thumbnail;
            draft = Object.assign({}, draft, fields);
        } else {
            _removeImage(id, name);
            return false;
        }
        if (old !== name)
            _removeImage(id, old);
        return true;
    }

    function setImageFromFile(id, path) {
        const ext = (String(path || "").match(/\.([^./]+)$/)?.[1] ?? "").toLowerCase();
        if (!ready || !_hasTarget(id) || !imageExtensions.includes(ext))
            return false;
        const name = "preview." + ext;
        Proc.runCommand(null, ["cp", "--remove-destination", "-T", "--", path, profilesDir + "/" + id + "/" + name], (output, exitCode) => {
            if (exitCode !== 0)
                root._imageFailed(id, name, output);
            else
                root._applyImage(id, name);
        });
        return true;
    }

    function startScreenshot(id) {
        if (!ready || screenshotTargetId || capturingId || !_hasTarget(id))
            return false;
        screenshotTargetId = id;
        return true;
    }

    function cancelScreenshot() {
        if (capturingId || !screenshotTargetId)
            return;
        const id = screenshotTargetId;
        screenshotTargetId = "";
        screenshotEnded(id);
    }

    function captureScreenshot() {
        if (!screenshotTargetId || capturingId)
            return;
        capturingId = screenshotTargetId;
        captureTimer.restart();
    }

    function _newest() {
        return _queued ?? _pending;
    }

    function activate(id) {
        const target = find(id);
        const newest = _newest();
        if (!ready || _applying || !target)
            return false;
        if (newest ? newest.id === id && !newest.groups : id === activeProfileId)
            return !!newest;
        return _request(target, null);
    }

    // Runs the apply now when no overlay can freeze the screen, else hands it to the switch.
    function _request(target, groups) {
        const req = {
            "id": target.id,
            "groups": groups
        };
        if (switching) {
            if (groups && _queued && !_queued.groups) {
                ToastService.showError(I18n.tr("Failed to apply profile"));
                return false;
            }
            _queued = req;
            return true;
        }
        if (_switchTransitionOf(target, groups) === "none" || IdleService.isShellLocked || Quickshell.screens.length === 0)
            return _run(target, groups);
        _pending = req;
        switching = true;
        applyLimit.start();
        return true;
    }

    // The transition setting as it will be once the target is applied.
    function _switchTransitionOf(target, groups) {
        const scoped = Profiles.scoped(target, groups);
        if (!scoped.settingsKeys.includes("configProfileSwitchTransition"))
            return SettingsData.configProfileSwitchTransition === "wallpaper" ? SessionData.wallpaperTransition : SettingsData.configProfileSwitchTransition;
        const setting = scoped.settings.configProfileSwitchTransition ?? "wallpaper";
        return setting === "wallpaper" ? scoped.session.wallpaperTransition ?? "fade" : setting;
    }

    function _run(target, groups) {
        _applying = true;
        let ok = false;
        try {
            if (groups) {
                ok = _apply(target, groups);
            } else {
                syncTimer.stop();
                _syncProfile(activeProfile);
                ok = _apply(target);
                if (ok)
                    SessionData.set("activeConfigProfile", target.id);
            }
        } finally {
            _applying = false;
            if (!groups)
                syncTimer.stop();
        }
        if (!ok)
            return false;
        if (groups) {
            _scheduleSync();
        } else {
            _activated = target.name;
            if (!switching)
                _showActivated();
        }
        return true;
    }

    function _showActivated() {
        if (_activated)
            ToastService.showInfo(I18n.tr("Profile activated: %1").arg(_activated));
        _activated = "";
    }

    function applySwitch() {
        const req = _pending;
        if (!req)
            return;
        _pending = null;
        applyLimit.stop();
        const target = find(req.id);
        endLimit.interval = Timing.holdLong;
        endLimit.start();
        if (ready && !_applying && target)
            _run(target, req.groups);
    }

    function endSwitch() {
        try {
            if (_pending)
                applySwitch();
        } finally {
            applyLimit.stop();
            endLimit.stop();
            switching = false;
            _held = {};
        }
        _showActivated();
        const next = _queued;
        _queued = null;
        if (next)
            Qt.callLater(() => next.groups ? applyGroups(next.id, next.groups) : activate(next.id));
    }

    // The reveal can start late and run long, so the end limit restarts from it.
    function revealSwitch(duration) {
        if (!switching)
            return;
        endLimit.interval = duration + Timing.settleSlow;
        endLimit.restart();
    }

    function holdSwitch(key, held) {
        if (!switching)
            return;
        const next = Object.assign({}, _held);
        if (held)
            next[key] = true;
        else
            delete next[key];
        _held = next;
    }

    function _readSnapshot(text, error) {
        _snapshot = null;
        try {
            if (text !== null) {
                const data = JSON.parse(text);
                if (data && Object.keys(data).length === 1 && _validId(data.id)) {
                    _snapshot = data;
                } else {
                    const loaded = _parseProfile(data?.id, text);
                    if (!_isNewer(loaded))
                        _snapshot = Profiles.migrate(loaded, SettingsData.settingsConfigVersion, SessionData.sessionConfigVersion, SessionData) || loaded;
                }
            } else if (error) {
                log.warn("Failed to read", _snapshotFile, error);
            }
        } catch (e) {
            log.warn(_snapshotFile + " is unreadable:", e.message || String(e));
        }
        _snapshotRead = true;
        _ensureSnapshot();
    }

    // Never cleared without an active profile: a hand-edited profile.json is briefly unreadable.
    function _ensureSnapshot() {
        const profile = find(activeProfileId);
        if (!ready || !_snapshotRead || !profile)
            return;
        // A newer profile can't be restored, but it still ends the old profile's snapshot.
        const newer = _isNewer(profile);
        const idOnly = !_snapshot?.groups;
        if (_snapshot?.id === profile.id && idOnly === newer)
            return;
        // At startup the active profile can still be unmigrated: its migration is written after ready turns true.
        const stored = newer ? null : Profiles.migrate(profile, SettingsData.settingsConfigVersion, SessionData.sessionConfigVersion, SessionData) || profile;
        _snapshot = newer ? {
            "id": profile.id
        } : SpecUtil.cloneDef(stored);
        snapshotLoader.item?.setText(JSON.stringify(newer ? _snapshot : Object.assign({
            "id": profile.id
        }, _fileForm(stored)), null, 2));
    }

    function _restoredSnapshot() {
        const profile = activeProfile;
        if (!ready || !profile || _isNewer(profile) || _snapshot?.id !== profile.id || !_snapshot.groups)
            return null;
        return Profiles.rescope(_snapshot, profile.groups, _current(), SettingsData.settingsConfigVersion, SessionData.sessionConfigVersion);
    }

    function canResetToApplied() {
        const restored = _restoredSnapshot();
        return !!restored && Profiles.diff(restored, _current()).length > 0;
    }

    // Groups added to the profile since it became active keep their current values.
    function resetToApplied() {
        const profile = activeProfile;
        const restored = _restoredSnapshot();
        if (_applying || !restored)
            return false;
        _applying = true;
        try {
            syncTimer.stop();
            if (!_apply(restored))
                return false;
            if (profile.sync) {
                const next = Object.assign({}, profile, {
                    "groups": restored.groups,
                    "configVersion": restored.configVersion,
                    "sessionConfigVersion": restored.sessionConfigVersion,
                    "settings": restored.settings,
                    "session": restored.session
                });
                delete next.pluginSettings;
                if (restored.pluginSettings)
                    next.pluginSettings = restored.pluginSettings;
                if (!_sameData(profile, next))
                    _write(next);
            }
        } finally {
            _applying = false;
            syncTimer.stop();
        }
        return true;
    }

    function cycle(step) {
        if (profiles.length === 0 || (profiles.length < 2 && activeProfileId))
            return false;
        const cur = [_queued, _pending].find(r => r && !r.groups)?.id ?? activeProfileId;
        const idx = profiles.findIndex(p => p.id === cur);
        const from = idx < 0 && step < 0 ? 0 : idx;
        return activate(profiles[(from + step + profiles.length) % profiles.length].id);
    }

    // The visible order wins, then loaded profiles it lacks, then stored ids of folders that exist but aren't loaded.
    function setOrder(ids) {
        if (!ready)
            return false;
        const loaded = profiles.map(p => p.id);
        const stored = _orderIds();
        const next = [...new Set([...ids.filter(id => loaded.includes(id)), ...loaded, ...stored.filter(id => _folderIds.includes(id))])];
        if (JSON.stringify(next) !== JSON.stringify(stored)) {
            SessionData.set("configProfileOrder", next);
        }
        return true;
    }

    // Returns the final 0-based index, or -1.
    function moveProfile(id, index) {
        const order = profiles.map(p => p.id);
        const from = order.indexOf(id);
        if (!ready || from < 0)
            return -1;
        const to = Math.max(0, Math.min(index, order.length - 1));
        order.splice(from, 1);
        order.splice(to, 0, id);
        return setOrder(order) ? to : -1;
    }

    function _ipcMove(ref, position) {
        const p = _ipcResolve(ref);
        if (typeof p === "string")
            return p;
        const to = Math.max(1, Math.min(position, profiles.length));
        if (profiles.findIndex(q => q.id === p.id) === to - 1)
            return "SUCCESS: " + p.name + " is already at position " + to;
        return moveProfile(p.id, to - 1) >= 0 ? "SUCCESS: Moved " + p.name + " to position " + to : "ERROR: Failed to move " + p.name;
    }

    function _ipcReady() {
        ensureDefault();
        return ready;
    }

    function _ipcCycle(step) {
        if (cycle(step))
            return switching ? "SUCCESS: Switching to " + find(_newest()?.id)?.name : "SUCCESS: Switched to " + activeProfile.name;
        return profiles.length < 2 ? "ERROR: No other profile to switch to" : "ERROR: Failed to switch profile";
    }

    function _ipcResolve(ref) {
        const byId = find(ref);
        if (byId)
            return byId;
        const named = profiles.filter(p => p.name === ref);
        if (named.length > 1)
            return "ERROR: Several profiles are named " + ref + ", use the id";
        return named[0] ?? "ERROR: No profile " + ref;
    }

    function applyGroups(id, groups) {
        const target = find(id);
        if (!ready || _applying || !target || !Profiles.normalize(groups).some(g => target.groups.includes(g)))
            return false;
        return _request(target, groups);
    }

    // Callers hold _applying.
    function _apply(target, groups) {
        const scoped = Profiles.scoped(target, groups);
        if (!SettingsData.applyProfileSettings(scoped.settings, scoped.settingsKeys)) {
            ToastService.showError(I18n.tr("Failed to apply profile"));
            return false;
        }
        if (Object.keys(scoped.session).length)
            SessionData.applyProfileValues(scoped.session);
        if (scoped.pluginSettings)
            _applyPluginSettings(scoped.pluginSettings);
        return true;
    }

    function compare(id) {
        const profile = find(id);
        return profile ? Profiles.diff(profile, _current()) : null;
    }

    // Plugins the profile doesn't know (installed after it was captured) keep their current settings.
    function _applyPluginSettings(stored) {
        const before = SettingsData.pluginSettings || {};
        SettingsData.pluginSettings = Object.assign(SpecUtil.cloneDef(before), SpecUtil.cloneDef(stored));
        SettingsData.savePluginSettings();
        for (const pluginId of Object.keys(stored)) {
            const wasEnabled = !!before[pluginId]?.enabled;
            if (!!stored[pluginId]?.enabled !== wasEnabled) {
                if (wasEnabled)
                    PluginService.disablePlugin(pluginId);
                else
                    PluginService.enablePlugin(pluginId);
            } else if (SpecUtil.stableStringify(before[pluginId]) !== SpecUtil.stableStringify(stored[pluginId])) {
                PluginService.pluginDataChanged(pluginId);
            }
        }
    }

    function exportProfile(id, path) {
        if (!ready || !find(id) || !path)
            return false;
        if (id === activeProfileId)
            _sync();
        Proc.runCommand(null, [Proc.dmsBin, "profile", "export", id, path], (output, exitCode) => {
            const out = String(output || "").trim();
            const saved = I18n.tr("Profile saved: %1").arg(path);
            if (exitCode !== 0)
                ToastService.showError(I18n.tr("Failed to export profile", "toast title, config profile archive"), out);
            else if (out)
                ToastService.showWarning(saved, out);
            else
                ToastService.showInfo(saved);
        }, 0, Proc.noTimeout);
        return true;
    }

    function importProfile(path) {
        if (!ready || !path)
            return false;
        _pendingImport = "";
        Proc.runCommand(null, [Proc.dmsBin, "profile", "import", path], (output, exitCode) => {
            const out = String(output || "").trim();
            if (exitCode !== 0 || !root._validId(out)) {
                ToastService.showError(I18n.tr("Failed to import profile", "toast title, config profile archive"), exitCode !== 0 ? out : "");
                return;
            }
            root._pendingImport = out;
            root._scanFolder();
        }, 0, Proc.noTimeout);
        return true;
    }

    function thumbnailSource(profile) {
        if (!_validId(profile?.id) || !_isImageName(profile.thumbnail))
            return "";
        return Paths.toFileUrl(profilesDir + "/" + profile.id + "/" + profile.thumbnail) + "?v=" + (profile.thumbnailUpdated || 0);
    }

    function _runCapture() {
        const id = capturingId;
        Proc.runCommand(null, [Proc.dmsBin, "screenshot", "full", "--no-clipboard", "--no-notify", "--cursor", "off", "-f", "jpg", "-q", "92", "-d", profilesDir + "/" + id, "--filename", "preview.jpg"], (output, exitCode) => root._finishCapture(id, exitCode === 0, output));
    }

    function _finishCapture(id, ok, output) {
        if (ok)
            _applyImage(id, "preview.jpg");
        else
            _imageFailed(id, "preview.jpg", output);
        capturingId = "";
        screenshotTargetId = "";
        screenshotEnded(id);
    }

    IpcHandler {
        function toggle(): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            if (!root.profiles.length)
                return "ERROR: No profiles";
            root.pickerToggleRequested();
            return "SUCCESS: Toggled the profile picker";
        }

        function list(): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            return root.profiles.map(p => p.id + "\t" + p.name).join("\n");
        }

        function current(): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            const p = root.activeProfile;
            return p ? p.id + "\t" + p.name : "";
        }

        function apply(ref: string): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            const p = root._ipcResolve(ref);
            if (typeof p === "string")
                return p;
            if (p.id === root.activeProfileId && !root._newest())
                return "SUCCESS: " + p.name + " is already active";
            return root.activate(p.id) ? "SUCCESS: " + (root.switching ? "Switching to " : "Switched to ") + p.name : "ERROR: Failed to apply " + p.name;
        }

        function next(): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            return root._ipcCycle(1);
        }

        function prev(): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            return root._ipcCycle(-1);
        }

        function save(ref: string): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            const p = root._ipcResolve(ref);
            if (typeof p === "string")
                return p;
            return root.updateFromCurrent(p.id) ? "SUCCESS: Saved " + p.name : "ERROR: Failed to save " + p.name;
        }

        function create(name: string): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            if (!name.trim())
                return "ERROR: No name given";
            const id = root.createProfile(name, null, true, true);
            return id ? "SUCCESS: Created " + name.trim() + " (" + id + ")" : "ERROR: Failed to create " + name;
        }

        function rename(ref: string, name: string): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            const p = root._ipcResolve(ref);
            if (typeof p === "string")
                return p;
            if (!name.trim())
                return "ERROR: No name given";
            return root.updateProfile(p.id, name, p.groups, p.sync) ? "SUCCESS: Renamed " + p.name + " to " + name.trim() : "ERROR: Failed to rename " + p.name;
        }

        function move(ref: string, position: int): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            return root._ipcMove(ref, position);
        }

        function remove(ref: string): string {
            if (!root._ipcReady())
                return "ERROR: Profiles are not loaded yet";
            const p = root._ipcResolve(ref);
            if (typeof p === "string")
                return p;
            if (p.id === root.activeProfileId)
                return "ERROR: " + p.name + " is the active profile";
            return root.deleteProfile(p.id) ? "SUCCESS: Deleting " + p.name + "..." : "ERROR: Failed to delete " + p.name;
        }

        target: "config-profile"
    }
}
