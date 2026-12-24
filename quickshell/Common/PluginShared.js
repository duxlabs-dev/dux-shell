.pragma library

// What of the shell's own state a sandboxed plugin is shown. Whatever is not listed here
// reads as its default inside a sandbox.

// Settings every sandboxed plugin sees: how things look and how values are written.
const SETTINGS = ["clockFormat", "use24HourClock", "showSeconds", "padHours12Hour", "showAmPm", "clockDateFormat", "lockDateFormat", "firstDayOfWeek", "showWeekNumber", "useFahrenheit", "windSpeedUnit", "motionDuration", "motionEffect", "reduceMotion", "springBounce", "enableRippleEffects", "scrollbarsEnabled", "scrollShadowsEnabled", "switchStateIcons", "density", "interfaceStyle", "m3ElevationEnabled", "m3ElevationIntensity", "m3ElevationOpacity", "m3ElevationColorMode", "m3ElevationLightDirection", "m3ElevationCustomColor", "modalElevationEnabled", "popoutElevationEnabled", "barElevationEnabled", "blurEnabled", "blurStrength", "blurForegroundLayers", "foregroundLayerTransparency", "blurLayerOutlineOpacity", "sectionDividerOpacity", "blurBorderEnabled", "blurBorderColor", "blurBorderCustomColor", "blurBorderOpacity", "focusRingEnabled", "focusRingWidth", "focusRingColor", "popupTransparency", "radiusStrength", "radiusMode", "fixedRadius", "fontFamily", "monoFontFamily", "displayFontFamily", "fontScale", "fontWeight", "textRenderType", "textRenderQuality", "soundsEnabled", "widgetColorMode", "buttonColorMode", "iconShape", "iconAppStyle", "iconThemePerMode", "iconThemeLight", "iconThemeDark", "controlCenterIconScale", "keybindsModifierStyle", "notepadUseMonospace", "notepadFontFamily", "notepadFontSize", "notepadShowLineNumbers"];

// Session values every sandboxed plugin sees.
const SESSION = ["isLightMode", "locale", "timeLocale"];

// What a worker's /app is made of, in the order it is mounted: the shell's own files as they
// are, then the runtime's, which stand in for the parts that only work inside the shell.
//
// The files of Common are named one by one. Importing a module loads every singleton in it,
// and most of the shell's are about the shell.
const RUNTIME_COMMON = ["Timing.qml", "Appearance.qml", "PopoutMetrics.qml", "Deprecation.qml", "Site.qml", "Anims.qml", "AnimVariants.qml", "DankAnim.qml", "DankColorAnim.qml", "Ref.qml", "ElevationShadow.qml", "OpacityMotion.qml", "SpringMotion.qml", "RectSpringMotion.qml", "DeferredAction.qml", "QmlUtils.js", "KeyUtils.js", "Format.js", "DateOnly.js", "htmlElide.js", "markdown2html.js", "IconFolders.js", "GridLayout.js", "WorkspaceModel.js", "PopoutBounds.js", "FluidGeometry.js", "ConnectedSurfaceGeometry.js", "TimezoneData.js", "WallpaperPosition.js"];
// The parts of the plugin module that are for plugins. The rest of it is the shell's side.
const RUNTIME_PLUGINS = ["PluginSettings.qml", "StringSetting.qml", "SliderSetting.qml", "ToggleSetting.qml", "SelectionSetting.qml", "ColorSetting.qml", "ListSetting.qml", "ListSettingWithInput.qml", "ListSettingRemoveButton.qml", "PopoutComponent.qml", "DesktopPluginComponent.qml", "DashTabComponent.qml", "DashCardComponent.qml"];
// The rows and cards a settings page is built from. The rest of that module is the shell's
// own settings.
const RUNTIME_SETTINGS = ["SettingsMetrics.qml", "SettingsGroup.qml", "SettingsSectionLabel.qml", "SettingsCard.qml", "SettingsRow.qml", "SettingsToggleRow.qml", "SettingsSliderRow.qml", "SettingsSliderControl.qml", "SettingsSliderValue.qml", "SettingsDropdownRow.qml", "SettingsFontDropdownRow.qml", "SettingsTextFieldRow.qml", "SettingsButtonGroupRow.qml", "SettingsNoteRow.qml", "SettingsNavRow.qml", "SettingsLinkRow.qml", "SettingsFoldRow.qml", "SettingsSplitRow.qml", "SettingsTimeRow.qml", "SettingsToggleCard.qml", "SettingsToggleSliderRow.qml", "SettingsDivider.qml", "SettingsPreviewBox.qml", "SettingsDeleteButton.qml", "SettingsSwatchGrid.qml", "SettingsReorderList.qml", "SettingsReorderRow.qml", "SettingsDisplayPicker.qml", "SettingsColorPicker.qml", "SettingsDeferred.qml", "SettingsSearchRegistration.qml"];
// The rows a control center detail is built from, and their measures.
const RUNTIME_CONTROL_CENTER = ["CcMetrics.qml", "Widgets/CcGroup.qml", "Widgets/CcSectionLabel.qml", "Widgets/CcListRow.qml", "Widgets/CcToggleRow.qml", "Widgets/CcEmptyState.qml", "Widgets/CcTileActions.qml", "Widgets/CcPinChip.qml", "Widgets/CcStatusDot.qml", "Widgets/CcConnectingSpinner.qml"];
// The shell's modals that are built on DModal, which a worker has a stand-in of.
const RUNTIME_MODALS = ["DankModal.qml", "ConfirmModal.qml", "InputModal.qml", "ConfirmDialogContent.qml"];
const RUNTIME_SHELL = ["Widgets", "DCommon", "translations/poexports", "Modules/DDash/utils", "Modules/DDash/Overview/Card.qml"].concat(RUNTIME_MODALS.map(name => "Modals/Common/" + name), RUNTIME_COMMON.map(name => "Common/" + name), RUNTIME_PLUGINS.map(name => "Modules/Plugins/" + name), RUNTIME_SETTINGS.map(name => "Modules/Settings/Widgets/" + name), RUNTIME_CONTROL_CENTER.map(name => "Modules/ControlCenter/" + name));
const RUNTIME_OWN = ["shell.qml", "Runtime", "Services", "Modals/FileBrowser/FileBrowserSurfaceModal.qml", "Modals/FileBrowser/FileBrowserModal.qml", "Modals/Common/DModal.qml", "Widgets/DFocusGrab.qml", "Common/KeyboardFocus.qml", "Modules/DDash/DashMetrics.qml", "Modules/DDash/DashRegistry.qml", "Modules/DDash/DashWidgetGrid.qml", "Modules/ControlCenter/Widgets/CcTileContent.qml", "Common/Theme.qml", "Common/I18n.qml", "Common/SettingsData.qml", "Common/SessionData.qml", "Common/SettingsTabs.qml", "Common/Paths.qml", "Common/Proc.qml", "Modules/Plugins/PluginComponent.qml"];

function runtimeMounts(shellDir, runtimeDir) {
    const shell = RUNTIME_SHELL.map(name => ({
                source: shellDir + "/" + name,
                target: "/app/" + name
            }));
    const own = RUNTIME_OWN.map(name => ({
                source: runtimeDir + "/" + name,
                target: "/app/" + name
            }));
    return shell.concat(own);
}

// What a worker reads of the system when its plugin is not confined, next to the user's home
// and /tmp, which it can also write. Not /run: nothing there is reachable from a worker.
const OPEN_READ = ["/etc", "/run/systemd/resolve", "/sys", "/opt", "/mnt", "/media", "/run/media"];

// A menu opens inside the window it belongs to, and a worker's window is only as tall as its
// content. Windows whose height is their content's get this much room below it, which the
// shell does not show.
const MENU_ROOM = 320;

function pick(source, names) {
    const out = {};
    for (const name of names) {
        const value = source[name];
        if (value !== undefined && value !== null && typeof value !== "function")
            out[name] = value;
    }
    return out;
}

// With what the shell's AudioService makes of the node, which a plugin asks it for by node.
function _audioNode(node, service) {
    if (!node)
        return null;
    return {
        id: node.id ?? 0,
        name: node.name ?? "",
        description: node.description ?? "",
        nickname: node.nickname ?? "",
        displayName: String(service.displayName(node) ?? ""),
        icon: node.isSink ? String(service.sinkIcon(node) ?? "") : "",
        maxVolume: Number(service.getMaxVolumePercent(node)) || 100,
        audio: node.audio ? {
            volume: node.audio.volume ?? 0,
            muted: node.audio.muted === true
        } : null
    };
}

function _screenNames(context, test) {
    const out = [];
    for (const screen of context.screens) {
        if (test(screen))
            out.push(screen.name);
    }
    return out;
}

// The desktop widgets of the worker's own plugins, as the shell's settings hold them.
function _ownInstances(list, context) {
    const out = [];
    for (const instance of list ?? []) {
        if (instance && (context.open || context.plugins.indexOf(instance.widgetType) !== -1))
            out.push(_plain(instance));
    }
    return out;
}

function _ownEntries(map, context) {
    if (context.open)
        return _plain(map) ?? {};
    const out = {};
    for (const pluginId of context.plugins) {
        if (map && map[pluginId] !== undefined)
            out[pluginId] = _plain(map[pluginId]);
    }
    return out;
}

// What dgop measures that is about the machine. The process modules list every program that
// runs, with its command line.
const SYSTEM_MODULES = ["cpu", "memory", "network", "net-rate", "disk", "disk-rate", "diskmounts", "system", "hardware", "gpu", "sensors", "memory-modules"];
const IMAGE_FILE = /\.(png|jpe?g|webp|gif|bmp|avif|jxl|svg|tiff?)$/i;

// Without the position, which moves all the time a track plays.
function _player(player) {
    if (!player)
        return null;
    return {
        identity: player.identity ?? "",
        dbusName: player.dbusName ?? "",
        desktopEntry: player.desktopEntry ?? "",
        trackTitle: player.trackTitle ?? "",
        trackArtist: player.trackArtist ?? "",
        trackAlbum: player.trackAlbum ?? "",
        trackArtUrl: player.trackArtUrl ?? "",
        playbackState: player.playbackState ?? 0,
        isPlaying: player.isPlaying === true,
        length: player.length ?? 0,
        volume: player.volume ?? 0,
        canPlay: player.canPlay === true,
        canPause: player.canPause === true,
        canTogglePlaying: player.canTogglePlaying === true,
        canGoNext: player.canGoNext === true,
        canGoPrevious: player.canGoPrevious === true,
        canSeek: player.canSeek === true
    };
}

function _players(players) {
    const out = [];
    for (let i = 0; i < (players?.length ?? 0) && i < 16; i++)
        out.push(_player(players[i]));
    return out;
}

function _toplevels(toplevels, service) {
    const out = [];
    for (let i = 0; i < (toplevels?.length ?? 0) && i < 128; i++) {
        const toplevel = toplevels[i];
        if (!toplevel)
            continue;
        out.push({
            appId: toplevel.appId ?? "",
            title: toplevel.title ?? "",
            pid: Number(service.windowPid(toplevel)) || 0,
            activated: toplevel.activated === true,
            maximized: toplevel.maximized === true,
            minimized: toplevel.minimized === true,
            fullscreen: toplevel.fullscreen === true
        });
    }
    return out;
}

// What a `state` grant shows a plugin and lets it do, by the grant's name and the shell
// singleton it is about:
//   props    properties that are plain values, copied as they are
//   read     properties that are objects of the shell, each with what makes plain data of it
//   derive   values the shell works out with functions of the singleton, by the name the
//            worker's stand-in reads them under
//   signals  passed on to the plugin as they are emitted, with their arguments
//   calls    methods the plugin may call, each with the types of its arguments. Next to the
//            JavaScript types there are: { list } for a list of the strings named; "plugin"
//            for the id of a plugin of the worker; "instance" for the id of a desktop widget
//            of one; "entry" for the id of a desktop entry the shell knows; "image" for the
//            path of a picture the worker can read, or none; and "data" for plain data of
//            a size
//   refs     calls that hold something until their counterpart lets go of it. The shell
//            lets go for a worker that stops without doing so
// A reader and a deriving function are given the singleton and the context of read().
const STATE = {
    audio: {
        AudioService: {
            props: ["sinkVolumePercent", "sourceVolumePercent", "soundsAvailable", "sinkMaxVolume", "wheelVolumeStep"],
            read: {
                sink: _audioNode,
                source: _audioNode
            },
            signals: ["micMuteChanged", "micVolumeChanged"],
            calls: {
                playNormalNotificationSound: [],
                playCriticalNotificationSound: [],
                playVolumeChangeSoundIfEnabled: [],
                setVolume: ["number"],
                toggleMute: [],
                setMicVolume: ["number"],
                toggleMicMute: [],
                setDefaultSinkByName: ["string"],
                setDefaultSourceByName: ["string"]
            }
        }
    },
    battery: {
        BatteryService: {
            props: ["batteryAvailable", "batteryLevel", "displayBatteryLevel", "displayBatteryLevelText", "isCharging", "isPluggedIn", "isLowBattery", "isCriticalBattery", "batteryStatus", "batteryHealth", "changeRate", "signedChangeRate", "batteryCapacity", "batteryEnergy"],
            derive: {
                timeRemaining: service => String(service.formatTimeRemaining() ?? ""),
                batteryIcon: service => String(service.getBatteryIcon() ?? ""),
                powerRate: service => String(service.formatPowerRate(false) ?? ""),
                powerRateCompact: service => String(service.formatPowerRate(true) ?? "")
            }
        }
    },
    compositor: {
        CompositorService: {
            read: {
                sortedToplevels: _toplevels
            },
            derive: {
                focusedScreenName: service => String(service.getFocusedScreenName() ?? ""),
                screenScales: (service, context) => {
                    const out = {};
                    for (const screen of context.screens)
                        out[screen.name] = Number(service.getScreenScale(screen)) || 1;
                    return out;
                },
                fullscreenScreens: (service, context) => _screenNames(context, screen => service.fullscreenToplevelOnScreen(screen.name) === true),
                maximizedScreens: (service, context) => _screenNames(context, screen => service.maximizedWindowOnScreen(screen.name) === true)
            }
        },
        // Not `send`, which takes any request: niri starts programs when asked.
        NiriService: {
            props: ["workspaces", "allWorkspaces", "focusedWorkspaceIndex", "focusedWorkspaceId", "currentOutputWorkspaces", "currentOutput", "outputs", "windows", "titleOnlyWindowsUpdate", "displayScales", "lastFocusedWindowId", "inOverview", "currentKeyboardLayoutIndex", "keyboardLayoutNames", "hasInitialConnection"],
            signals: ["windowUrgentChanged"],
            calls: {
                fetchOutputs: [],
                focusWindow: ["number"],
                switchToWorkspace: ["number"],
                focusMonitor: ["string"],
                toggleOverview: [],
                closeOverview: [],
                cycleKeyboardLayout: []
            }
        }
    },
    // Not the name of a state grant: what a plugin with a dbus grant is shown, which is
    // whether the daemon that makes its calls is there.
    dbus: {
        DMSService: {
            props: ["isConnected", "subscribeConnected", "capabilities", "apiVersion"]
        }
    },
    display: {
        DisplayService: {
            props: ["brightnessAvailable", "brightnessLevel", "nightModeEnabled"],
            calls: {
                setBrightness: ["number", "string", "boolean"],
                toggleNightMode: []
            }
        },
        SessionData: {
            props: ["nightModeEnabled"],
            calls: {
                suppressOSDTemporarily: []
            }
        }
    },
    media: {
        MprisController: {
            props: ["activePlayerStableLength", "stableTitle", "stableArtist", "stableAlbum"],
            read: {
                activePlayer: _player,
                availablePlayers: _players
            },
            calls: {
                play: [],
                pause: [],
                playPause: [],
                stop: [],
                next: [],
                previous: [],
                previousOrRewind: [],
                // One of the players, by its bus name: what to do, and seconds for "seek".
                player: ["string", "string", "number"]
            }
        }
    },
    network: {
        DMSNetworkService: {
            props: ["networkAvailable", "wifiEnabled", "currentWifiSSID", "vpnAvailable", "vpnConnected"]
        },
        NetworkService: {
            props: ["networkAvailable", "networkStatus", "ethernetConnected", "ethernetIP", "wifiConnected", "wifiEnabled", "wifiIP", "currentWifiSSID", "wifiSignalStrength", "wifiSignalIcon", "cellularConnected", "connectivity", "wifiAvailable", "wifiInterface", "wifiToggling", "isWifiConnecting"]
        }
    },
    notifications: {
        SessionData: {
            props: ["doNotDisturb", "doNotDisturbUntil"],
            calls: {
                setDoNotDisturb: ["boolean", "number"]
            }
        }
    },
    session: {
        SessionService: {
            props: ["idleInhibited", "locked", "preparingForSleep"],
            signals: ["sessionLocked", "sessionUnlocked", "sessionResumed", "inhibitorChanged"],
            calls: {
                enableIdleInhibit: ["number"],
                disableIdleInhibit: [],
                toggleIdleInhibit: ["number"]
            }
        },
        UserInfoService: {
            props: ["username", "fullName", "hostname", "uid", "profilePicture", "profileAvailable"]
        },
        IdleService: {
            props: ["monitorsOff", "isShellLocked"],
            signals: ["lockRequested", "requestMonitorOff", "requestMonitorOn", "requestSuspend"]
        },
        DMSService: {
            signals: ["loginctlStateUpdate"]
        }
    },
    wallpaper: {
        SessionData: {
            props: ["wallpaperPath", "perMonitorWallpaper", "monitorWallpapers", "perModeWallpaper", "wallpaperPathLight", "wallpaperPathDark"],
            derive: {
                wallpaperFillModes: (service, context) => {
                    const out = {};
                    for (const screen of context.screens)
                        out[screen.name] = String(service.getMonitorWallpaperFillMode(screen.name) ?? "");
                    return out;
                }
            },
            calls: {
                setWallpaper: ["image"],
                setMonitorWallpaper: ["string", "image"],
                setPerMonitorWallpaper: ["boolean"]
            }
        }
    },
    // Starting a program that is installed, by the id of its desktop entry: the shell looks
    // the entry up itself, and no arguments go with it.
    apps: {
        SessionService: {
            calls: {
                launchDesktopEntry: ["entry", "boolean"],
                launchDesktopAction: ["entry", "string", "boolean"]
            }
        }
    },
    system: {
        DgopService: {
            props: ["dgopAvailable", "isUpdating", "updateInterval", "cpuUsage", "cpuFrequency", "cpuTemperature", "cpuCores", "cpuModel", "perCoreCpuUsage", "memoryUsage", "totalMemoryMB", "usedMemoryMB", "freeMemoryMB", "availableMemoryMB", "totalMemoryKB", "usedMemoryKB", "totalSwapKB", "usedSwapKB", "networkRxRate", "networkTxRate", "networkInterfaces", "diskReadRate", "diskWriteRate", "diskMounts", "diskDevices", "sensors", "availableGpus", "kernelVersion", "distribution", "hostname", "architecture", "loadAverage", "uptime", "shortUptime"],
            signals: ["statsUpdated"],
            calls: {
                addRef: [
                    {
                        list: SYSTEM_MODULES
                    }
                ],
                removeRef: [
                    {
                        list: SYSTEM_MODULES
                    }
                ],
                addGpuPciId: ["string"],
                removeGpuPciId: ["string"]
            },
            refs: {
                addRef: "removeRef",
                addGpuPciId: "removeGpuPciId"
            }
        }
    },
    // Not the name of a state grant: what the shell's settings hold about the worker's own
    // plugins, which every plugin is shown. A worker that reaches everything is shown them
    // for every plugin, as inside the shell.
    own: {
        SettingsData: {
            derive: {
                launcherPluginVisibility: (service, context) => _ownEntries(service.launcherPluginVisibility, context),
                desktopWidgetInstances: (service, context) => _ownInstances(service.desktopWidgetInstances, context)
            },
            calls: {
                setPluginAllowWithoutTrigger: ["plugin", "boolean"],
                updateDesktopWidgetInstanceConfig: ["instance", "data"]
            }
        },
        SessionData: {
            calls: {
                updateDesktopWidgetInstancePosition: ["instance", "string", "data"]
            }
        }
    },
    weather: {
        WeatherService: {
            props: ["weather"]
        },
        SettingsData: {
            props: ["weatherEnabled", "useAutoLocation"]
        },
        SessionData: {
            props: ["weatherLocation"]
        }
    }
};

// Shown to every sandboxed plugin, read once when its worker starts: which compositor this
// is, whether it blurs what is behind a window, and what the daemon can do.
const OPEN = {
    BlurService: ["available"],
    CompositorService: ["isHyprland", "isNiri", "isMango", "isSway", "isScroll", "isMiracle", "isLabwc", "isUmbriel", "isKwin", "compositor"],
    DMSService: ["isConnected", "subscribeConnected", "capabilities", "apiVersion"]
};

const PLAYER_ACTIONS = ["play", "pause", "togglePlaying", "stop", "next", "previous", "seek"];

// The services a list of granted names is about.
function services(names) {
    const out = [];
    for (const name of names) {
        for (const service in STATE[name] ?? {}) {
            if (out.indexOf(service) === -1)
                out.push(service);
        }
    }
    return out;
}

function _plain(value) {
    if (value === undefined || value === null || typeof value === "function")
        return null;
    if (typeof value !== "object")
        return value;
    try {
        return JSON.parse(JSON.stringify(value));
    } catch (e) {
        return null;
    }
}

// A signal's arguments as plain data.
function plainArguments(args) {
    const out = [];
    for (let i = 0; i < args.length && i < 8; i++)
        out.push(_plain(args[i]));
    return out;
}

// What the granted names show of one service, as plain data. Read inside a binding, this
// follows every property it copies and every one its functions read. `context` is
// { screens, plugins, open }: the shell's screens, the ids of the worker's plugins, and
// whether the worker reaches everything anyway.
function read(service, object, names, context) {
    const out = {};
    if (!object)
        return out;
    const around = {
        screens: context?.screens ?? [],
        plugins: context?.plugins ?? [],
        open: context?.open === true
    };
    for (const name of names) {
        const entry = (STATE[name] ?? {})[service];
        if (!entry)
            continue;
        for (const prop of entry.props ?? [])
            out[prop] = _plain(object[prop]);
        for (const prop in entry.read ?? {})
            out[prop] = entry.read[prop](object[prop], object, around);
        for (const prop in entry.derive ?? {}) {
            try {
                out[prop] = entry.derive[prop](object, around);
            } catch (e) {
                out[prop] = null;
            }
        }
    }
    return out;
}

// The call that lets go of what `method` holds, if it holds something, and whether `method`
// itself is one that lets go.
function refOf(service, method, names) {
    for (const name of names) {
        const refs = (STATE[name] ?? {})[service]?.refs;
        if (!refs)
            continue;
        if (Object.prototype.hasOwnProperty.call(refs, method))
            return {
                release: refs[method],
                releases: false
            };
        for (const hold in refs) {
            if (refs[hold] === method)
                return {
                    release: method,
                    releases: true
                };
        }
    }
    return null;
}

// The signals of one service the granted names pass on.
function signals(service, names) {
    const out = [];
    for (const name of names) {
        for (const signal of (STATE[name] ?? {})[service]?.signals ?? []) {
            if (out.indexOf(signal) === -1)
                out.push(signal);
        }
    }
    return out;
}

// One argument as the shell passes it on, or undefined if it is not of the type. `resolve`
// knows the worker and the shell: { plugin(id), instance(id), entry(id), image(path) }, each
// the value to pass on or null.
function _resolved(resolve, type, value) {
    const found = resolve && typeof resolve[type] === "function" ? resolve[type](value) : null;
    return found === null || found === undefined ? undefined : found;
}

function _argument(type, value, resolve) {
    if (type && typeof type === "object") {
        if (!Array.isArray(value) || value.length > 16 || value.some(item => typeof item !== "string" || type.list.indexOf(item) === -1))
            return undefined;
        return value.slice();
    }
    switch (type) {
    case "number":
        return typeof value === "number" && isFinite(value) ? value : undefined;
    case "string":
        return typeof value === "string" && value.length <= 256 ? value : undefined;
    case "boolean":
        return typeof value === "boolean" ? value : undefined;
    case "plugin":
    case "instance":
    case "entry":
        return typeof value === "string" && value.length > 0 && value.length <= 256 ? _resolved(resolve, type, value) : undefined;
    case "image":
        if (value === "")
            return "";
        if (typeof value !== "string" || value.length > 4096 || !IMAGE_FILE.test(value))
            return undefined;
        return _resolved(resolve, "image", value);
    case "data":
        {
            if (!value || typeof value !== "object" || Array.isArray(value))
                return undefined;
            try {
                const text = JSON.stringify(value);
                return text.length <= 16384 ? JSON.parse(text) : undefined;
            } catch (e) {
                return undefined;
            }
        }
    }
    return undefined;
}

// The arguments for a call the granted names allow, or null if they do not allow it or the
// arguments are not of the method's types. Arguments left out stay left out.
// What of a desktop widget's configuration says where it is shown and over what. The user
// sets these in the widget's settings; a plugin that could would put itself over the screen.
const PLACEMENT_KEYS = ["showOnOverlay", "showOnOverview", "showOnOverviewOnly", "clickThrough", "displayPreferences", "syncPositionAcrossScreens"];

function callArguments(service, method, args, names, resolve) {
    if (typeof method !== "string")
        return null;
    for (const name of names) {
        const calls = (STATE[name] ?? {})[service]?.calls;
        if (!calls || !Object.prototype.hasOwnProperty.call(calls, method))
            continue;
        const types = calls[method];
        const given = Array.isArray(args) ? args : [];
        if (given.length > types.length)
            return null;
        const out = [];
        for (let i = 0; i < given.length; i++) {
            const value = _argument(types[i], given[i], resolve);
            if (value === undefined)
                return null;
            out.push(value);
        }
        return out;
    }
    return null;
}

// Where the shell finds a file a worker names, or null if the worker cannot have it. A
// worker with a home of its own has it at the path of the user's: its files are in `home`,
// apart from the folders of the user's it was given. `granted` are those; `userHome` is the
// user's home directory. A worker without a home of its own sees the user's files as they are.
function hostPath(path, home, userHome, granted) {
    if (typeof path !== "string" || !path.startsWith("/") || path.split("/").some(part => part === ".." || part === "."))
        return null;
    if (!home)
        return path;
    const beneath = parent => path === parent || path.startsWith(parent + "/");
    if (granted.some(beneath))
        return path;
    return beneath(userHome) && path !== userHome ? home + path.substring(userHome.length) : null;
}

// The state a call is part of, or "".
function stateOf(service, method) {
    return Object.keys(STATE).find(name => STATE[name][service]?.calls?.[method]) ?? "";
}

// Which argument of a call is a picture for the shell to open, or -1.
function pictureArgument(service, method) {
    for (const name in STATE) {
        const types = STATE[name][service]?.calls?.[method];
        if (Array.isArray(types))
            return types.indexOf("image");
    }
    return -1;
}

// Makes an allowed call. `player` is not a method of the shell's: it acts on one media player.
function invoke(service, object, method, args) {
    if (service === "MprisController" && method === "player") {
        const players = object.availablePlayers;
        if (PLAYER_ACTIONS.indexOf(args[1]) === -1)
            return false;
        for (let i = 0; i < (players?.length ?? 0); i++) {
            const player = players[i];
            if (!player || player.dbusName !== args[0])
                continue;
            if (args[1] === "seek") {
                if (player.canSeek)
                    player.position = Math.max(0, Math.min(player.length, player.position + (args[2] ?? 0)));
            } else {
                player[args[1]]();
            }
            return true;
        }
        return false;
    }
    // An action of a desktop entry by its id, as the entry itself.
    if (service === "SessionService" && method === "launchDesktopAction") {
        const actions = args[0].actions ?? [];
        for (let i = 0; i < actions.length; i++) {
            if (actions[i]?.id !== args[1])
                continue;
            object.launchDesktopAction(args[0], actions[i], args[2] === true);
            return true;
        }
        return false;
    }
    // Without the arguments the shell's own launchers add: they would be the plugin's.
    if (service === "SessionService" && method === "launchDesktopEntry") {
        object.launchDesktopEntry(args[0], args[1] === true);
        return true;
    }
    object[method](...args);
    return true;
}
