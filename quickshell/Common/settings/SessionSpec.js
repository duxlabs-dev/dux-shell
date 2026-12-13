.pragma library
.import "../../DCommon/Common/settings/SharedSessionSpec.js" as Shared
.import "../../DCommon/Common/settings/SpecUtil.js" as Util
.import "../WallpaperTransitions.js" as Transitions
.import "../WallpaperPosition.js" as WallpaperPosition

function coerceWallpaperFolders(value) {
    if (!Array.isArray(value))
        return [];
    return value.filter(e => e !== null && typeof e === "object" && typeof e.path === "string" && e.path.startsWith("/")).map(e => Object.assign({}, e, {
            recursive: e.recursive === true,
            hidden: e.hidden === true,
            appearance: e.appearance === "light" || e.appearance === "dark" ? e.appearance : ""
        }));
}

function coerceStringList(value) {
    return Array.isArray(value) ? value.filter(p => typeof p === "string") : [];
}

var LOCAL_SPEC = {
    doNotDisturb: {
        def: false
    },
    doNotDisturbUntil: {
        def: 0
    },
    doNotDisturbHeldByScreenShare: {
        def: false
    },
    screenShareDndDismissed: {
        def: false
    },
    notificationKeyHintsShown: {
        def: false
    },
    screenShareDismissedIds: {
        def: []
    },
    idleInhibited: {
        def: false
    },
    idleInhibitedUntil: {
        def: 0
    },
    updaterNotifiedUnix: {
        def: 0
    },
    updaterNotifiedCount: {
        def: 0
    },
    repoMoveNoticeVersion: {
        def: ""
    },
    terminalOverride: {
        def: ""
    },
    wallpaperPathLight: {
        def: ""
    },
    wallpaperPathDark: {
        def: ""
    },
    monitorWallpapersLight: {
        def: {}
    },
    monitorWallpapersDark: {
        def: {}
    },
    wallpaperTransition: {
        def: "fade"
    },
    wallpaperTransitionDuration: {
        def: 1000
    },
    includedTransitions: {
        def: Transitions.NAMES.filter(t => t !== "none")
    },
    wallpaperCyclingEnabled: {
        def: false
    },
    wallpaperCyclingRandom: {
        def: false
    },
    wallpaperCyclingRecursive: {
        def: false
    },
    wallpaperCyclingMode: {
        def: "interval"
    },
    wallpaperCyclingInterval: {
        def: 300
    },
    wallpaperCyclingTime: {
        def: "06:00"
    },
    wallpaperCyclingFolderPath: {
        def: ""
    },
    wallpaperCyclingVideoEnd: {
        def: false
    },
    wallpaperFolders: {
        def: [],
        coerce: coerceWallpaperFolders
    },
    wallpaperFolderSelection: {
        def: [],
        coerce: coerceStringList
    },
    wallpaperHideMismatched: {
        def: false
    },
    monitorCyclingSettings: {
        def: {}
    },
    nightModeEnabled: {
        def: false
    },
    nightModeTemperature: {
        def: 4500
    },
    nightModeHighTemperature: {
        def: 6500
    },
    nightModeAutoEnabled: {
        def: false
    },
    nightModeAutoMode: {
        def: "time"
    },
    nightModeStartHour: {
        def: 18
    },
    nightModeStartMinute: {
        def: 0
    },
    nightModeEndHour: {
        def: 6
    },
    nightModeEndMinute: {
        def: 0
    },
    nightModeTransitionMinutes: {
        def: 60
    },
    displayGamma: {
        def: 1.0
    },
    displayContrast: {
        def: 1.0
    },
    latitude: {
        def: 0.0
    },
    longitude: {
        def: 0.0
    },
    nightModeUseIPLocation: {
        def: false
    },
    nightModeLocationName: {
        def: ""
    },
    nightModeLocationOverride: {
        def: false
    },
    themeModeLocationOverride: {
        def: false
    },
    themeModeUseIPLocation: {
        def: false
    },
    themeModeLocationName: {
        def: ""
    },
    themeModeLatitude: {
        def: 0.0
    },
    themeModeLongitude: {
        def: 0.0
    },
    regionLocationAuto: {
        def: false
    },
    regionLocationName: {
        def: "New York, NY"
    },
    regionLatitude: {
        def: 40.7128
    },
    regionLongitude: {
        def: -74.0060
    },
    weatherLocationOverride: {
        def: false
    },
    timezoneAuto: {
        def: false
    },
    timezoneLocationOverride: {
        def: false
    },
    timezoneLocationAuto: {
        def: false
    },
    timezoneLocationName: {
        def: ""
    },
    timezoneLatitude: {
        def: 0.0
    },
    timezoneLongitude: {
        def: 0.0
    },
    themeModeAutoEnabled: {
        def: false
    },
    themeModeAutoMode: {
        def: "time"
    },
    themeModeStartHour: {
        def: 18
    },
    themeModeStartMinute: {
        def: 0
    },
    themeModeEndHour: {
        def: 6
    },
    themeModeEndMinute: {
        def: 0
    },
    dockPins: {
        def: {
            dock: ["dms_notepad", "dms_sysmon", "dms_colorpicker", "dms_qr_generator", "dms_settings"]
        }
    },
    barPinnedApps: {
        def: []
    },
    hiddenTrayIds: {
        def: []
    },
    trayItemOrder: {
        def: []
    },
    recentColors: {
        def: []
    },
    recentWallpapers: {
        def: [],
        coerce: coerceStringList
    },
    showThirdPartyPlugins: {
        def: false
    },
    pluginBrowserInstalledFirst: {
        def: false
    },
    pluginBrowserSortMode: {
        def: "default"
    },
    lastBrightnessDevice: {
        def: ""
    },
    brightnessExponentialDevices: {
        def: {}
    },
    brightnessUserSetValues: {
        def: {}
    },
    brightnessExponentValues: {
        def: {}
    },
    nvidiaGpuTempEnabled: {
        def: false
    },
    nonNvidiaGpuTempEnabled: {
        def: false
    },
    enabledGpuPciIds: {
        def: []
    },
    wifiDeviceOverride: {
        def: ""
    },
    hiddenApps: {
        def: []
    },
    appOverrides: {
        def: {}
    },
    launcherFolders: {
        def: []
    },
    searchAppActions: {
        def: true
    },
    vpnLastConnected: {
        def: ""
    },
    bluetoothAdapterOverride: {
        def: ""
    },
    lastPlayerIdentity: {
        def: ""
    },
    pinnedPlayerIdentity: {
        def: ""
    },
    deviceMaxVolumes: {
        def: {}
    },
    deviceBalances: {
        def: {}
    },
    hiddenOutputDeviceNames: {
        def: []
    },
    hiddenInputDeviceNames: {
        def: []
    },
    locale: {
        def: "",
        onChange: "updateLocale"
    },
    notepadLastMode: {
        def: ""
    },
    niriOutputSettings: {
        def: {}
    },
    hyprlandOutputSettings: {
        def: {}
    },
    activeConfigProfile: {
        def: ""
    },
    configProfileOrder: {
        def: []
    },
    activeDisplayProfile: {
        def: {}
    },
    activeDisplayProfileModes: {
        def: {}
    },
    desktopWidgetGridSettings: {
        def: {}
    },
    lockScreenWidgetGridSettings: {
        def: {}
    },
    islandFreePositions: {
        def: {}
    },
    builtInPluginState: {
        def: {}
    },
    greeterSyncPending: {
        def: false
    },
    greeterSyncBaseline: {
        def: {}
    },
    lastAppliedIconTheme: {
        def: ""
    },
    iconFoldersPresent: {
        def: false
    },
    launcherLastMode: {
        def: "all"
    },
    launcherLastFileSearchType: {
        def: "all"
    },
    launcherLastQuery: {
        def: ""
    },
    launcherQueryHistory: {
        def: []
    },
    appDrawerLastMode: {
        def: "apps"
    },
    niriOverviewLastMode: {
        def: "apps"
    },
    umbrielOverviewLastMode: {
        def: "apps"
    },
    showConfigReloadToast: {
        def: true
    },
    wallpaperPositions: {
        def: {},
        coerce: WallpaperPosition.coerceMap
    }
};

var SPEC = Util.mergeSpec(Shared.SPEC, LOCAL_SPEC);

function getValidKeys() {
    return Object.keys(SPEC).concat(["configVersion"]);
}

function set(root, key, value, saveFn, hooks) {
    if (!(key in SPEC))
        return;
    root[key] = value;
    var hookName = SPEC[key].onChange;
    if (hookName && hooks && hooks[hookName]) {
        hooks[hookName](root);
    }
    saveFn();
}
