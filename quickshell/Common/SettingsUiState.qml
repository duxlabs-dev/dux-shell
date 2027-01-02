pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "WallpaperPosition.js" as WallpaperPosition

Singleton {
    id: root

    property string selectedBarId: "default"
    property string selectedWallpaperScreen: ""
    readonly property string wallpaperScreenName: {
        const screens = Quickshell.screens;
        if (screens.some(screen => screen.name === selectedWallpaperScreen))
            return selectedWallpaperScreen;
        return screens[0]?.name ?? "";
    }
    property string selectedWallpaperFolder: ""
    // Makes the Wallpapers page show the folders the next time it opens.
    property bool wallpaperFoldersRequested: false
    property bool wallpaperEditLight: SessionData.isLightMode
    readonly property string selectedWallpaperFolderTitle: WallpaperLibraryService.folderName(selectedWallpaperFolder)
    property var liveWallpaperPosition: null
    property var wallpaperPositionUndoStack: ({})
    property int _wallpaperEditorRefs: 0
    readonly property bool wallpaperEditorActive: _wallpaperEditorRefs > 0

    function acquireWallpaperEditor() {
        _wallpaperEditorRefs++;
    }

    function releaseWallpaperEditor() {
        _wallpaperEditorRefs = Math.max(0, _wallpaperEditorRefs - 1);
    }

    function _wallpaperHistoryKey(screenName, path) {
        const targetPath = SessionData.targetWallpaperPath(screenName, path);
        const screen = SessionData._screenByName(screenName);
        const monitorKey = SessionData.perMonitorWallpaper ? (screen ? screen.name : (screenName || "")) : "";
        return WallpaperPosition.historyKey(targetPath, monitorKey, SessionData.perMonitorWallpaper);
    }

    function getLiveWallpaperPosition(screenName, path) {
        const targetPath = SessionData.targetWallpaperPath(screenName, path);
        return WallpaperPosition.resolveWithLive(SessionData.wallpaperPositions, liveWallpaperPosition, targetPath, SessionData.screenMonitorKeys(screenName), SessionData.perMonitorWallpaper);
    }

    function isLiveWallpaperPositionFor(screenName, path) {
        const targetPath = SessionData.targetWallpaperPath(screenName, path);
        return WallpaperPosition.isLiveTarget(liveWallpaperPosition, targetPath, SessionData.screenMonitorKeys(screenName), SessionData.perMonitorWallpaper);
    }

    function setLiveWallpaperPosition(screenName, path, x, y, scale) {
        const targetPath = SessionData.targetWallpaperPath(screenName, path);
        const key = WallpaperPosition.normalizePath(targetPath);
        if (!key)
            return;
        if (SessionData.perMonitorWallpaper && !SessionData.screenMonitorIdentifier(screenName))
            return;
        liveWallpaperPosition = {
            path: key,
            monitorKeys: SessionData.perMonitorWallpaper ? SessionData.screenMonitorKeys(screenName) : [],
            x: WallpaperPosition.clamp(x, WallpaperPosition.DEFAULT_X),
            y: WallpaperPosition.clamp(y, WallpaperPosition.DEFAULT_Y),
            scale: WallpaperPosition.clampScale(scale, WallpaperPosition.DEFAULT_SCALE)
        };
    }

    function clearLiveWallpaperPosition() {
        if (liveWallpaperPosition !== null)
            liveWallpaperPosition = null;
    }

    function canUndoWallpaperPosition(screenName, path) {
        return WallpaperPosition.hasUndo(wallpaperPositionUndoStack, _wallpaperHistoryKey(screenName, path));
    }

    function commitWallpaperPosition(screenName, path, x, y, scale) {
        const targetPath = SessionData.targetWallpaperPath(screenName, path);
        const hKey = _wallpaperHistoryKey(screenName, targetPath);
        if (!hKey)
            return;
        const prev = SessionData.getWallpaperPosition(screenName, targetPath);
        const nextState = {
            x: WallpaperPosition.clamp(x, WallpaperPosition.DEFAULT_X),
            y: WallpaperPosition.clamp(y, WallpaperPosition.DEFAULT_Y),
            scale: WallpaperPosition.clampScale(scale, WallpaperPosition.DEFAULT_SCALE)
        };
        if (!WallpaperPosition.sameState(prev, nextState))
            wallpaperPositionUndoStack = WallpaperPosition.pushUndo(wallpaperPositionUndoStack, hKey, prev);
        liveWallpaperPosition = null;
        SessionData.setWallpaperPosition(screenName, targetPath, x, y, scale);
    }

    function undoWallpaperPosition(screenName, path) {
        const targetPath = SessionData.targetWallpaperPath(screenName, path);
        const hKey = _wallpaperHistoryKey(screenName, targetPath);
        if (!hKey)
            return;
        const popped = WallpaperPosition.popUndo(wallpaperPositionUndoStack, hKey);
        if (!popped.state)
            return;
        wallpaperPositionUndoStack = popped.stack;
        liveWallpaperPosition = null;
        SessionData.setWallpaperPosition(screenName, targetPath, popped.state.x, popped.state.y, popped.state.scale);
    }

    function resetWallpaperPosition(screenName, path) {
        const targetPath = SessionData.targetWallpaperPath(screenName, path);
        const hKey = _wallpaperHistoryKey(screenName, targetPath);
        if (!hKey)
            return;
        const prev = SessionData.getWallpaperPosition(screenName, targetPath);
        if (!WallpaperPosition.isDefault(prev.x, prev.y, prev.scale))
            wallpaperPositionUndoStack = WallpaperPosition.pushUndo(wallpaperPositionUndoStack, hKey, prev);
        liveWallpaperPosition = null;
        SessionData.resetWallpaperPosition(screenName, targetPath);
    }
    // Which dock the Dock hub pages are editing.
    property string dockHubSelection: ""
    // Set only while the widget settings page is showing a dock-hosted widget; empty means bar-hosted.
    property string selectedDockId: ""
    property string selectedDockWidgetId: ""
    property string selectedDesktopWidgetId: ""
    property string selectedDashCardId: ""
    // "" = new profile
    property string selectedConfigProfileId: ""
    // Kept editor form per profile id ("" = new profile)
    property var configProfileEdits: ({})
    property bool selectedConfigProfileImported: false

    function dropConfigProfileEdits(id) {
        const rest = Object.assign({}, configProfileEdits);
        delete rest[id];
        configProfileEdits = rest;
    }
    property string selectedWidgetSection: ""
    property int selectedWidgetIndex: -1
    property string selectedWidgetTitle: ""
    property string selectedWidgetDescription: ""
    property string selectedWidgetIcon: ""
    // Empty selectedConnectionUuid means a new connection of newConnectionType.
    property string selectedConnectionUuid: ""
    property string selectedConnectionTitle: ""
    property string newConnectionType: ""
    property string selectedUsername: ""
    property string selectedUserTitle: ""

    // `where` is a SettingsData.locateBarWidget result.
    function selectBarWidget(widgetId, where) {
        const widget = BarWidgetCatalog.get(widgetId);
        selectedBarId = where.barId;
        selectedWidgetSection = where.section;
        selectedWidgetIndex = where.index;
        selectedDockId = "";
        selectedWidgetTitle = widget?.text ?? widgetId;
        selectedWidgetDescription = widget?.description ?? "";
        selectedWidgetIcon = widget?.icon ?? "widgets";
    }

    function selectConnection(uuid, title, newType) {
        selectedConnectionUuid = uuid ?? "";
        selectedConnectionTitle = title ?? "";
        newConnectionType = newType ?? "";
    }

    function selectUser(name, title) {
        selectedUsername = name ?? "";
        selectedUserTitle = title ?? "";
    }

    // mode: "password", "hidden" or "import"; empty means no pending connect.
    property string wifiConnectMode: ""
    property string wifiConnectSsid: ""
    property var wifiConnectProfile: null
    property string wifiConnectFileName: ""
    property string wifiConnectTitle: ""

    function selectWifiConnect(mode, ssid, profile, fileName) {
        wifiConnectMode = mode ?? "";
        wifiConnectSsid = ssid ?? "";
        wifiConnectProfile = profile ?? null;
        wifiConnectFileName = fileName ?? "";
        if (mode === "hidden")
            wifiConnectTitle = I18n.tr("Connect to Hidden Network");
        else if (mode === "import")
            wifiConnectTitle = profile?.providerName || I18n.tr("Connect to Wi-Fi");
        else
            wifiConnectTitle = I18n.tr("Connect to Wi-Fi");
    }

    property string selectedFcitx5Addon: ""
    property string selectedFcitx5AddonTitle: ""
    property string selectedFcitx5SubAddon: ""
    property string selectedFcitx5SubAddonTitle: ""
    property string selectedFirewallZone: ""
    property string selectedFirewallRuleId: ""
    property string selectedFirewallRuleTitle: ""

    // The dot has its own page, so bar selection never lands on it.
    function normalizeSelectedBar() {
        const config = SettingsData.getBarConfig(selectedBarId);
        if (config && !SettingsData.isDotBarConfig(config))
            return;
        selectedBarId = SettingsData.barConfigs.find(cfg => !SettingsData.isDotBarConfig(cfg))?.id ?? "default";
    }

    Connections {
        target: SettingsData

        function onBarConfigsChanged() {
            root.normalizeSelectedBar();
        }
    }
}
