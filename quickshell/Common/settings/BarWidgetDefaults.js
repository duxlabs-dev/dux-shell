.pragma library
.import "./ColorValue.js" as ColorValue

// Bar widget ids that settings v49 merged into one sysmon widget.
var SYSMON_LEGACY_IDS = ["cpuUsage", "memUsage", "diskUsage", "cpuTemp", "gpuTemp", "network_speed_monitor"];

var SYSMON_LEGACY_TYPES = {
    cpuUsage: "cpu",
    cpuTemp: "cpu",
    memUsage: "memory",
    diskUsage: "disk",
    gpuTemp: "gpu",
    network_speed_monitor: "net"
};

var CONTROL_CENTER_GROUP_ORDER = ["network", "vpn", "bluetooth", "audio", "microphone", "brightness", "battery", "printer", "screenSharing", "idleInhibitor", "doNotDisturb"];

// Island-layout bars and dots keep these keys on the bar config; the island widget carries them on its entry.
var ISLAND_DEFAULTS = {
    islandFloating: false,
    islandPlacement: "edge",
    islandFreeSize: 48,
    islandFreeIcon: "blur_on",
    islandFreeIconMode: "icon",
    islandFreeIconPath: "",
    islandFreeIconColor: "primary",
    islandFreeEdgeMargin: 2,
    islandFreeIdleDelay: 2500,
    islandFreeIdleOpacity: 0.45,
    islandFreeIdleScale: 0.4,
    islandSharedRouting: "normal",
    islandRouteLauncher: "follow",
    islandRouteControlCenter: "follow",
    islandRouteNotificationCenter: "follow",
    islandRouteClipboard: "follow",
    islandRoutePowerMenu: "follow",
    islandRouteDash: "island",
    islandRouteMedia: "island",
    islandRouteWeather: "island",
    islandRouteWallpaper: "island",
    islandUseOverlayLayer: false,
    islandReserveThickness: 40,
    islandCompactThickness: 38,
    islandOuterGap: 4,
    islandNotch: false,
    islandHardwareNotch: "wrap",
    islandNotchBlend: true,
    islandAlongOffset: 0,
    islandInteractionMode: "hybrid",
    islandHoverOpenDelay: 150,
    islandHoverCloseDelay: 150,
    islandPalette: "default",
    islandHighContrast: false,
    islandDashTabs: false,
    islandDashDefaultTab: "overview",
    islandMediaClockVisible: true,
    islandMediaControls: true,
    islandMediaLyrics: false,
    islandMediaScrollLyrics: false,
    islandMediaAutoSwitch: false,
    islandActivityDuration: 5000,
    islandActivityIconMotion: "activity",
    islandActivityIconMotionDuration: 650,
    islandActivityIconMotionIntensity: 65,
    islandActivitiesEnabled: true,
    islandExcludedSources: [],
    islandActivitySlotLimit: 3,
    islandActivitySourceOverrides: {},
    islandPillShape: false,
    islandExpandedOpacity: -1,
    islandCompactColor: "",
    islandExpandedColor: "",
    islandActivityColors: false,
    islandNotificationBadgeClearOnOpen: false,
    islandNotificationExpand: false,
    islandNotificationPopups: false,
    islandSystemOsd: true,
    islandWorkspaceOsd: false,
    islandChargingPulse: true,
    islandHomeCompactTight: false,
    islandHomeClockDisplay: "both",
    islandHomeClockDateFormat: "",
    islandHomeVolumeDisplay: "both",
    islandHomeBrightnessDisplay: "both",
    islandHomeStatusContent: "battery",
    islandBatteryStyle: "duo",
    islandSatellitesEnabled: true,
    islandSatellitePosition: "edges",
    islandSatelliteGap: 12,
    islandSatelliteBackground: false,
    islandSatelliteGothCorners: true,
    islandSatelliteFollowInterfaceStyle: true,
    islandSatelliteTransparency: 1,
    islandScrollEmptyStrip: true,
    islandSpringStiffness: 600,
    islandSpringDamping: 49,
    islandSpringMass: 1
};

var DEFAULTS = {
    // A hosted island starts with popups, OSDs and hover left to the bar; island-layout bars take them by default.
    island: Object.assign({}, ISLAND_DEFAULTS, {
        islandNotificationPopups: true,
        islandSystemOsd: false,
        islandInteractionMode: "click",
        islandWidgetBackground: true
    }),
    spacer: {
        size: 20
    },
    launcherButton: {
        launcherLogoMode: "apps",
        launcherLogoCustomPath: "",
        launcherLogoColorOverride: "",
        launcherLogoBrightness: 0.5,
        launcherLogoContrast: 1,
        launcherLogoSizeOffset: 0
    },
    workspaceSwitcher: {
        workspaceIndicatorStyle: "pills",
        workspaceIndicatorRoundness: -1,
        workspaceIndicatorCompact: false,
        showWorkspaceIndex: false,
        showWorkspaceName: false,
        showWorkspacePadding: false,
        workspacePaddingCount: 3,
        showWorkspaceApps: false,
        workspaceDragReorder: true,
        maxWorkspaceIcons: 3,
        workspaceAppIconSizeOffset: 0,
        groupWorkspaceApps: true,
        groupActiveWorkspaceApps: false,
        workspaceFollowFocus: false,
        workspaceMoveToOutput: false,
        showOccupiedWorkspacesOnly: false,
        showSpecialWorkspaces: false,
        showEmptyWorkspaces: false,
        scrollEnabled: true,
        reverseScrolling: false,
        dwlShowAllTags: false,
        workspaceActiveAppHighlightEnabled: false,
        workspaceUnfocusedAppsFullOpacity: false,
        workspaceColorMode: "default",
        workspaceFocusedCustomColor: "#6750A4",
        workspaceOccupiedColorMode: "none",
        workspaceOccupiedCustomColor: "#625B71",
        workspaceUnfocusedColorMode: "default",
        workspaceUnfocusedCustomColor: "#49454E",
        workspaceUrgentColorMode: "default",
        workspaceUrgentCustomColor: "#B3261E",
        workspaceFocusedBorderEnabled: false,
        workspaceFocusedBorderColor: "primary",
        workspaceFocusedBorderCustomColor: "#6750A4",
        workspaceFocusedBorderThickness: 2,
        workspaceUnfocusedMonitorSeparateAppearance: false,
        workspaceUnfocusedMonitorColorMode: "default",
        workspaceUnfocusedMonitorFocusedCustomColor: "#6750A4",
        workspaceUnfocusedMonitorOccupiedColorMode: "none",
        workspaceUnfocusedMonitorOccupiedCustomColor: "#625B71",
        workspaceUnfocusedMonitorUnfocusedColorMode: "default",
        workspaceUnfocusedMonitorUnfocusedCustomColor: "#49454E",
        workspaceUnfocusedMonitorUrgentColorMode: "default",
        workspaceUnfocusedMonitorUrgentCustomColor: "#B3261E",
        workspaceUnfocusedMonitorBorderEnabled: false,
        workspaceUnfocusedMonitorBorderColor: "primary",
        workspaceUnfocusedMonitorBorderCustomColor: "#6750A4",
        workspaceUnfocusedMonitorBorderThickness: 2
    },
    clock: {
        clockCompactMode: false,
        clockDateOrder: "timeFirst",
        clockShowTimezone: false,
        clockSecondaryTimezone: "",
        clockSecondaryTimezoneLabel: "",
        clockNotificationBadge: false,
        clockClickAction: "dash",
        clockClickCommand: "",
        clockTooltipTimezones: []
    },
    music: {
        mediaStyle: "controls",
        mediaSize: 1,
        mediaAdaptiveWidthEnabled: true,
        mediaAdaptiveLyricsWidth: false,
        mediaShowLyrics: true,
        mediaSmoothLyrics: false,
        mediaScrollLyrics: false,
        mediaShowCoverArt: true,
        mediaArtworkShape: "rounded",
        mediaVisualizerMode: "always",
        mediaTitleMode: "always",
        mediaTitleDuration: 2400,
        mediaTitleMaxWidth: 0,
        audioScrollMode: "nothing"
    },
    focusedWindow: {
        focusedWindowShowAppName: true,
        focusedWindowShowWindowTitle: true,
        focusedWindowShowIcon: true,
        focusedWindowSize: 1
    },
    runningApps: {
        runningAppsCompactMode: true,
        runningAppsGroupByApp: false,
        runningAppsCurrentWorkspace: true,
        runningAppsOtherWorkspaces: false,
        runningAppsCurrentMonitor: false,
        scrollEnabled: true
    },
    appsDock: {
        barMaxVisibleApps: 0,
        barMaxVisibleRunningApps: 0,
        barShowOverflowBadge: true,
        launcherEnabled: false,
        launcherLogoMode: "os",
        launcherLogoCustomPath: "",
        launcherLogoColorOverride: "",
        launcherLogoSizeOffset: 0,
        launcherLogoBrightness: 0.5,
        launcherLogoContrast: 1,
        runningAppsCompactMode: true,
        runningAppsCurrentWorkspace: true,
        appsDockHideIndicators: true,
        appsDockColorizeActive: false,
        appsDockActiveColorMode: "primary",
        appsDockEnlargeOnHover: false,
        appsDockEnlargePercentage: 125,
        appsDockIconSizePercentage: 125,
        appsDockSpacing: 4
    },
    systemTray: {
        trayUseInlineExpansion: false,
        trayPopupSingleLine: true,
        trayAutoOverflow: true,
        trayMaxVisibleItems: 0,
        trayIconSpacing: 0
    },
    battery: {
        batterySeparator: "gap",
        batteryDevices: [
            {
                id: "system",
                on: true
            }
        ],
        showBatteryPercent: true,
        showBatteryPercentOnlyOnBattery: false,
        showBatteryTime: false,
        showBatteryTimeOnlyOnBattery: false,
        showBatteryPowerCharging: false,
        showBatteryPowerDischarging: false,
        batteryStyle: "icon",
        scrollEnabled: true
    },
    controlCenterButton: {
        showNetworkIcon: true,
        showVpnIcon: true,
        showBluetoothIcon: true,
        showAudioIcon: true,
        showAudioPercent: false,
        showMicIcon: false,
        showMicPercent: false,
        showBrightnessIcon: false,
        showBrightnessPercent: false,
        showBatteryIcon: false,
        showPrinterIcon: false,
        showScreenSharingIcon: true,
        showIdleInhibitorIcon: false,
        showDoNotDisturbIcon: false,
        scrollEnabled: true,
        controlCenterGroupOrder: CONTROL_CENTER_GROUP_ORDER
    },
    privacyIndicator: {
        privacyShowMicIcon: false,
        privacyShowCameraIcon: false,
        privacyShowScreenShareIcon: false
    },
    keyboard_layout_name: {
        keyboardLayoutNameCompactMode: false,
        keyboardLayoutNameShowIcon: false,
        keyboardLayoutNameLabelOverrides: {}
    },
    input_method_name: {
        inputMethodNameShowName: true,
        inputMethodNameShortMode: false,
        inputMethodNameShowIcon: false
    },
    sysmon: {
        metrics: [
            {
                device: "cpu",
                vals: ["usage"],
                graph: false,
                on: true
            }
        ],
        separator: "gap",
        popout: "compact",
        style: "icon",
        label: "icon",
        colorMode: "default",
        customColor: "#ffffff"
    },
    systemUpdate: {
        hideWhenIdle: false
    },
    notificationButton: {
        hideWhenEmpty: false
    }
};

// entry key -> settings.json key that held the value before config version 19 (launcherButton: 29)
var MIGRATED_GLOBALS = {
    launcherButton: sameNames(["launcherLogoMode", "launcherLogoCustomPath", "launcherLogoColorOverride", "launcherLogoBrightness", "launcherLogoContrast", "launcherLogoSizeOffset"]),
    workspaceSwitcher: sameNames(["showWorkspaceIndex", "showWorkspaceName", "showWorkspacePadding", "workspacePaddingCount", "showWorkspaceApps", "workspaceDragReorder", "maxWorkspaceIcons", "workspaceAppIconSizeOffset", "groupWorkspaceApps", "groupActiveWorkspaceApps", "workspaceFollowFocus", "workspaceMoveToOutput", "showOccupiedWorkspacesOnly", "reverseScrolling", "dwlShowAllTags", "workspaceActiveAppHighlightEnabled", "workspaceColorMode", "workspaceFocusedCustomColor", "workspaceOccupiedColorMode", "workspaceOccupiedCustomColor", "workspaceUnfocusedColorMode", "workspaceUnfocusedCustomColor", "workspaceUrgentColorMode", "workspaceUrgentCustomColor", "workspaceFocusedBorderEnabled", "workspaceFocusedBorderColor", "workspaceFocusedBorderCustomColor", "workspaceFocusedBorderThickness", "workspaceUnfocusedMonitorSeparateAppearance", "workspaceUnfocusedMonitorColorMode", "workspaceUnfocusedMonitorFocusedCustomColor", "workspaceUnfocusedMonitorOccupiedColorMode", "workspaceUnfocusedMonitorOccupiedCustomColor", "workspaceUnfocusedMonitorUnfocusedColorMode", "workspaceUnfocusedMonitorUnfocusedCustomColor", "workspaceUnfocusedMonitorUrgentColorMode", "workspaceUnfocusedMonitorUrgentCustomColor", "workspaceUnfocusedMonitorBorderEnabled", "workspaceUnfocusedMonitorBorderColor", "workspaceUnfocusedMonitorBorderCustomColor", "workspaceUnfocusedMonitorBorderThickness"]),
    clock: sameNames(["clockCompactMode"]),
    music: sameNames(["mediaSize", "mediaAdaptiveWidthEnabled", "audioScrollMode"]),
    focusedWindow: sameNames(["focusedWindowCompactMode", "focusedWindowShowIcon", "focusedWindowSize"]),
    runningApps: sameNames(["runningAppsCompactMode", "runningAppsGroupByApp", "runningAppsCurrentWorkspace", "runningAppsCurrentMonitor"]),
    appsDock: sameNames(["barMaxVisibleApps", "barMaxVisibleRunningApps", "barShowOverflowBadge", "runningAppsCompactMode", "runningAppsCurrentWorkspace", "appsDockHideIndicators", "appsDockColorizeActive", "appsDockActiveColorMode", "appsDockEnlargeOnHover", "appsDockEnlargePercentage", "appsDockIconSizePercentage"]),
    systemTray: sameNames(["trayPopupSingleLine", "trayAutoOverflow", "trayMaxVisibleItems", "trayIconSpacing"]),
    battery: sameNames(["showBatteryPercent", "showBatteryPercentOnlyOnBattery", "showBatteryTime", "showBatteryTimeOnlyOnBattery", "showBatteryPowerCharging", "showBatteryPowerDischarging", "batteryStyle"]),
    controlCenterButton: {
        showNetworkIcon: "controlCenterShowNetworkIcon",
        showVpnIcon: "controlCenterShowVpnIcon",
        showBluetoothIcon: "controlCenterShowBluetoothIcon",
        showAudioIcon: "controlCenterShowAudioIcon",
        showAudioPercent: "controlCenterShowAudioPercent",
        showMicIcon: "controlCenterShowMicIcon",
        showMicPercent: "controlCenterShowMicPercent",
        showBrightnessIcon: "controlCenterShowBrightnessIcon",
        showBrightnessPercent: "controlCenterShowBrightnessPercent",
        showBatteryIcon: "controlCenterShowBatteryIcon",
        showPrinterIcon: "controlCenterShowPrinterIcon",
        showScreenSharingIcon: "controlCenterShowScreenSharingIcon",
        showIdleInhibitorIcon: "controlCenterShowIdleInhibitorIcon",
        showDoNotDisturbIcon: "controlCenterShowDoNotDisturbIcon"
    },
    privacyIndicator: sameNames(["privacyShowMicIcon", "privacyShowCameraIcon", "privacyShowScreenShareIcon"]),
    keyboard_layout_name: sameNames(["keyboardLayoutNameCompactMode", "keyboardLayoutNameShowIcon"])
};

var LEGACY_GLOBAL_DEFAULTS = {
    appsDockHideIndicators: false,
    appsDockIconSizePercentage: 100
};

function sameNames(keys) {
    var map = {};
    for (var i = 0; i < keys.length; i++)
        map[keys[i]] = keys[i];
    return map;
}

function removedGlobals() {
    var out = [];
    for (var type in MIGRATED_GLOBALS) {
        var map = MIGRATED_GLOBALS[type];
        for (var key in map) {
            var globalKey = map[key];
            if (out.indexOf(globalKey) === -1)
                out.push(globalKey);
        }
    }
    return out;
}

// Without a saved direction the icon stands upright and a meter runs along its bar or dock.
function batteryDirection(style, verticalHost) {
    return style === "icon" || verticalHost ? "vertical" : "horizontal";
}

function option(widgetType, data, key) {
    if (data && data[key] !== undefined)
        return key === "launcherLogoColorOverride" ? ColorValue.stringify(data[key]) : data[key];
    var defaults = DEFAULTS[widgetType];
    return defaults ? defaults[key] : undefined;
}
