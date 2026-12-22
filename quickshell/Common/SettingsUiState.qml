pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.Services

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
    property bool wallpaperEditLight: SessionData.isLightMode
    readonly property string selectedWallpaperFolderTitle: WallpaperLibraryService.folderName(selectedWallpaperFolder)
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
