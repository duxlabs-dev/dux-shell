.pragma library

// What of the shell's own state a sandboxed plugin is shown. Whatever is not listed here
// reads as its default inside a sandbox.

// Settings every sandboxed plugin sees: how things look and how values are written.
const SETTINGS = ["clockFormat", "use24HourClock", "showSeconds", "padHours12Hour", "showAmPm", "clockDateFormat", "lockDateFormat", "firstDayOfWeek", "showWeekNumber", "useFahrenheit", "windSpeedUnit", "motionDuration", "motionEffect", "reduceMotion", "springBounce", "enableRippleEffects", "scrollbarsEnabled", "scrollShadowsEnabled", "switchStateIcons", "density", "interfaceStyle", "m3ElevationEnabled", "m3ElevationIntensity", "m3ElevationOpacity", "m3ElevationColorMode", "m3ElevationLightDirection", "m3ElevationCustomColor", "modalElevationEnabled", "popoutElevationEnabled", "osdPosition", "barElevationEnabled", "blurEnabled", "blurStrength", "blurForegroundLayers", "foregroundLayerTransparency", "blurLayerOutlineOpacity", "sectionDividerOpacity", "blurBorderEnabled", "blurBorderColor", "blurBorderCustomColor", "blurBorderOpacity", "focusRingEnabled", "focusRingWidth", "focusRingColor", "popupTransparency", "radiusStrength", "radiusMode", "fixedRadius", "fontFamily", "monoFontFamily", "displayFontFamily", "fontScale", "fontWeight", "textRenderType", "textRenderQuality", "soundsEnabled", "widgetColorMode", "buttonColorMode", "iconShape", "iconAppStyle", "iconThemePerMode", "iconThemeLight", "iconThemeDark", "controlCenterIconScale", "keybindsModifierStyle", "notepadUseMonospace", "notepadFontFamily", "notepadFontSize", "notepadShowLineNumbers", "matugenScheme", "muxType"];

// Session values every sandboxed plugin sees.
const SESSION = ["isLightMode", "locale", "timeLocale", "terminalOverride"];

// What a worker's /app is made of, in the order it is mounted: the shell's own files as they
// are, then the runtime's, which stand in for the parts that only work inside the shell.
//
// The files of Common are named one by one. Importing a module loads every singleton in it,
// and most of the shell's are about the shell.
const RUNTIME_COMMON = ["Timing.qml", "Appearance.qml", "PopoutMetrics.qml", "Deprecation.qml", "Site.qml", "Anims.qml", "AnimVariants.qml", "DankAnim.qml", "DankColorAnim.qml", "Ref.qml", "ElevationShadow.qml", "LayerShell.qml", "OpacityMotion.qml", "SpringMotion.qml", "RectSpringMotion.qml", "DeferredAction.qml", "QmlUtils.js", "KeyUtils.js", "Format.js", "DateOnly.js", "htmlElide.js", "markdown2html.js", "IconFolders.js", "GridLayout.js", "WorkspaceModel.js", "PopoutBounds.js", "FluidGeometry.js", "ConnectedSurfaceGeometry.js", "TimezoneData.js", "WallpaperPosition.js"];
// The parts of the plugin module that are for plugins. The rest of it is the shell's side.
const RUNTIME_PLUGINS = ["PluginSettings.qml", "StringSetting.qml", "SliderSetting.qml", "ToggleSetting.qml", "SelectionSetting.qml", "ColorSetting.qml", "ListSetting.qml", "ListSettingWithInput.qml", "ListSettingRemoveButton.qml", "PopoutComponent.qml", "DesktopPluginComponent.qml", "DashTabComponent.qml", "DashCardComponent.qml", "PluginPopout.qml"];
// The rows and cards a settings page is built from. The rest of that module is the shell's
// own settings.
const RUNTIME_SETTINGS = ["SettingsMetrics.qml", "SettingsGroup.qml", "SettingsSectionLabel.qml", "SettingsCard.qml", "SettingsRow.qml", "SettingsToggleRow.qml", "SettingsSliderRow.qml", "SettingsSliderControl.qml", "SettingsSliderValue.qml", "SettingsDropdownRow.qml", "SettingsFontDropdownRow.qml", "SettingsTextFieldRow.qml", "SettingsButtonGroupRow.qml", "SettingsNoteRow.qml", "SettingsNavRow.qml", "SettingsLinkRow.qml", "SettingsFoldRow.qml", "SettingsSplitRow.qml", "SettingsTimeRow.qml", "SettingsToggleCard.qml", "SettingsToggleSliderRow.qml", "SettingsDivider.qml", "SettingsPreviewBox.qml", "SettingsDeleteButton.qml", "SettingsSwatchGrid.qml", "SettingsReorderList.qml", "SettingsReorderRow.qml", "SettingsDisplayPicker.qml", "SettingsColorPicker.qml", "SettingsDeferred.qml", "SettingsSearchRegistration.qml"];
// The rows a control center detail is built from, and their measures.
const RUNTIME_CONTROL_CENTER = ["CcMetrics.qml", "Widgets/CcGroup.qml", "Widgets/CcSectionLabel.qml", "Widgets/CcListRow.qml", "Widgets/CcToggleRow.qml", "Widgets/CcEmptyState.qml", "Widgets/CcTileActions.qml", "Widgets/CcPinChip.qml", "Widgets/CcStatusDot.qml", "Widgets/CcConnectingSpinner.qml"];
// The shell's modals that are built on DModal, which a worker has a stand-in of.
const RUNTIME_MODALS = ["DankModal.qml", "ConfirmModal.qml", "InputModal.qml", "ConfirmDialogContent.qml", "ConfirmDialogOverlay.qml"];
const RUNTIME_SHELL = ["Widgets", "DCommon", "translations/poexports", "Modules/DDash/utils", "Modules/DDash/Overview/Card.qml"].concat(RUNTIME_MODALS.map(name => "Modals/Common/" + name), RUNTIME_COMMON.map(name => "Common/" + name), RUNTIME_PLUGINS.map(name => "Modules/Plugins/" + name), RUNTIME_SETTINGS.map(name => "Modules/Settings/Widgets/" + name), RUNTIME_CONTROL_CENTER.map(name => "Modules/ControlCenter/" + name));
const RUNTIME_OWN = ["shell.qml", "Runtime", "Services", "Modals/FileBrowser/FileBrowserSurfaceModal.qml", "Modals/FileBrowser/FileBrowserModal.qml", "Modals/Common/DModal.qml", "Widgets/DFocusGrab.qml", "Common/KeyboardFocus.qml", "Common/MediaOptions.qml", "Common/ShellLayout.qml", "Common/PopoutManager.qml", "Common/ModalManager.qml", "Common/IslandHostRegistry.qml", "Widgets/DPopout.qml", "Widgets/DTooltip.qml", "Widgets/DOSD.qml", "Widgets/DSlideout.qml", "Widgets/DContextMenu.qml", "Modules/DDash/DashMetrics.qml", "Modules/DDash/DashRegistry.qml", "Modules/DDash/DashWidgetGrid.qml", "Modules/ControlCenter/Widgets/CcTileContent.qml", "Common/Theme.qml", "Common/I18n.qml", "Common/SettingsData.qml", "Common/SessionData.qml", "Common/SettingsTabs.qml", "Common/Paths.qml", "Common/Proc.qml", "Modules/Plugins/PluginComponent.qml"];

function runtimeMounts(shellDir, runtimeDir) {
    const shell = RUNTIME_SHELL.map(name => ({
                source: shellDir + "/" + name,
                target: "/app/" + name
            }));
    const own = RUNTIME_OWN.map(name => ({
                source: runtimeDir + "/" + name,
                target: "/app/" + name
            }));
    // Next to the worker's program, which is where modules are looked for before the runtime's
    // own. The ones in it stand in for those of the runtime that need the user's session.
    return shell.concat(own, [
        {
            source: runtimeDir + "/Quickshell",
            target: "/Quickshell"
        }
    ]);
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
// What of a bar's configuration says where it is and how it looks. The rest is what the user
// put into it, with what each widget is set to.
const BAR_FIELDS = ["id", "name", "enabled", "visible", "position", "screenPreferences", "showOnLastDisplay", "spacing", "innerPadding", "barInsetPadding", "barLengthPadding", "barLengthMode", "barLengthPercent", "bottomGap", "attachToScreenEdge", "followInterfaceStyle", "transparency", "surfaceColor", "surfaceCustomColor", "widgetFollowInterfaceStyle", "widgetTransparency", "squareCorners", "noBackground", "widgetStyle", "maximizeWidgetIcons", "maximizeWidgetText", "widgetPadding", "removeWidgetPadding", "gothCornersEnabled", "gothCornerRadiusOverride", "gothCornerRadiusValue", "borderEnabled", "borderColor", "borderOpacity", "borderThickness", "widgetOutlineEnabled", "widgetOutlineColor", "widgetOutlineOpacity", "widgetOutlineThickness", "fontScale", "iconScale", "autoHide", "showOnWindowsOpen", "openOnOverview", "popupGapsAuto", "popupGapsManual", "useOverlayLayer", "hideOnFullscreen", "island", "dot"];

// The entries of a list of widgets that are the worker's own plugins: "id", or "id:variant".
function _ownWidgets(list, context) {
    return (Array.isArray(list) ? list : []).filter(entry => {
        const id = String((typeof entry === "string" ? entry : entry?.id ?? entry?.widgetId) ?? "");
        return context.plugins.indexOf(id.split(":")[0]) !== -1;
    }).map(_plain);
}

function _bars(configs, context) {
    return (configs ?? []).filter(Boolean).map(config => {
        const out = context.open ? _plain(config) : pick(config, BAR_FIELDS);
        for (const list of context.open ? [] : ["leftWidgets", "centerWidgets", "rightWidgets"])
            out[list] = _ownWidgets(config[list], context);
        return out;
    });
}

// The dash's tabs and cards of the worker's own plugins, with how they are set.
function _dashEntries(service, context) {
    const out = {};
    for (const entry of service.entries ?? []) {
        if (entry?.pluginId && context.plugins.indexOf(entry.pluginId) !== -1)
            out[entry.id] = {
                pluginId: entry.pluginId,
                entryId: entry.id,
                entryText: entry.text ?? "",
                entryIcon: entry.icon ?? "",
                optionSpecs: _plain(service.optionSpecs(entry.id)) ?? [],
                storedOptions: _plain(service.storedOptions(entry.id)) ?? {},
                options: _plain(service.resolvedOptions(entry.id)) ?? {}
            };
    }
    return out;
}

// A deriving function for each of a singleton's colors.
function _colors(names) {
    const out = {};
    for (const name of names)
        out[name] = service => String(service[name] ?? "");
    return out;
}

const DEVICE_STATE = ["address", "name", "deviceName", "dbusPath", "icon", "connected", "paired", "trusted", "blocked", "pairing", "state", "batteryAvailable", "battery"];
const PROCESS_FIELDS = ["pid", "ppid", "cpu", "memoryPercent", "memoryKB", "command", "fullCommand", "username", "childCount", "status", "threads", "nice", "startTime", "gpu", "vramKB"];

function _notification(entry, id, time) {
    return {
        id: String(id ?? ""),
        appName: entry.appName ?? "",
        desktopEntry: entry.desktopEntry ?? "",
        summary: String(entry.summary ?? "").slice(0, 512),
        body: String(entry.body ?? "").slice(0, 2048),
        urgency: Number(entry.urgency ?? 1),
        timestamp: Number(time) || 0
    };
}

const SYSTEM_MODULES = ["cpu", "memory", "network", "net-rate", "disk", "disk-rate", "diskmounts", "system", "hardware", "gpu", "sensors", "memory-modules"];
const IMAGE_FILE = /\.(png|jpe?g|webp|gif|bmp|avif|jxl|svg|tiff?)$/i;

// Not every key a player has: the address of a file it plays says where the user keeps it.
function _metadata(metadata) {
    const out = {};
    for (const key of ["mpris:trackid", "mpris:artUrl"]) {
        if (metadata?.[key])
            out[key] = String(metadata[key]);
    }
    const url = String(metadata?.["xesam:url"] ?? "");
    if (/^https?:\/\//i.test(url))
        out["xesam:url"] = url;
    return out;
}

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
        uniqueId: player.uniqueId ?? 0,
        trackAlbumArtist: player.trackAlbumArtist ?? "",
        metadata: _metadata(player.metadata),
        length: player.length ?? 0,
        lengthSupported: player.lengthSupported === true,
        positionSupported: player.positionSupported === true,
        rate: player.rate ?? 1,
        volume: player.volume ?? 0,
        volumeSupported: player.volumeSupported === true,
        shuffle: player.shuffle === true,
        shuffleSupported: player.shuffleSupported === true,
        loopState: player.loopState ?? 0,
        loopSupported: player.loopSupported === true,
        canControl: player.canControl === true,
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
            id: String(service.windowKey(toplevel) ?? ""),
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

// Properties of an object that are plain values, by name.
function _fields(object, names) {
    const out = {};
    for (const name of names)
        out[name] = _plain(object[name]);
    return out;
}

// What a power menu offers. The ones the user added run commands of the user's.
const POWER_ACTIONS = ["logout", "suspend", "hibernate", "reboot", "softreboot", "poweroff"];
const FILL_MODES = ["Stretch", "Fit", "Fill", "Tile", "TileVertically", "TileHorizontally", "Pad"];

const DEVICE_FIELDS = ["type", "powerSupply", "energy", "energyCapacity", "changeRate", "timeToEmpty", "timeToFull", "percentage", "isPresent", "state", "healthPercentage", "iconName", "isLaptopBattery", "nativePath", "model", "ready"];

// What a node says of itself that tells programs and devices apart. The rest is serial
// numbers and the inside of PipeWire.
const NODE_PROPERTIES = ["application.name", "application.id", "application.icon-name", "application.icon_name", "application.process.id", "application.process.binary", "pipewire.access.portal.app_id", "media.class", "media.name", "media.role", "node.name", "node.description", "node.nick", "node.virtual", "device.api", "device.bus", "device.class", "device.description", "device.form-factor", "device.form_factor", "device.icon-name", "device.icon_name"];

function _nodes(nodes) {
    const out = [];
    for (let i = 0; i < (nodes?.length ?? 0) && out.length < 128; i++) {
        const node = nodes[i];
        if (!node?.audio)
            continue;
        const properties = {};
        for (const name of NODE_PROPERTIES) {
            const value = node.properties?.[name];
            if (value !== undefined && value !== null)
                properties[name] = String(value).slice(0, 256);
        }
        out.push(Object.assign(_fields(node, ["id", "name", "description", "nickname", "isSink", "isStream"]), {
            type: Number(node.type) || 0,
            volume: node.audio.volume ?? 0,
            muted: node.audio.muted === true,
            properties: properties
        }));
    }
    return out;
}

function _values(model) {
    return Array.from(model?.values ?? []).filter(Boolean).slice(0, 128);
}

// What a `state` grant shows a plugin and lets it do, by the grant's name and the shell
// singleton it is about:
//   props    properties that are plain values, copied as they are
//   read     properties that are objects of the shell, each with what makes plain data of it
//   derive   values the shell works out with functions of the singleton, by the name the
//            worker's stand-in reads them under
//   signals  passed on to the plugin as they are emitted, with their arguments
//   calls    methods the plugin may call, each with the types of its arguments. Next to the
//            JavaScript types there are: { list } for a list of the strings named, { oneOf }
//            for one of them; "plugin" for the id of a plugin of the worker; "instance" for
//            the id of a desktop widget of one, "dash" for that of a tab or card of one;
//            "entry" for the id of a desktop entry the shell knows; "screen" and "bar" for
//            the name of a screen and the id of a bar; "image" for the path of a picture the
//            worker can read, or none; and "data" for plain data of a size
//   refs     calls that hold something until their counterpart lets go of it. The shell
//            lets go for a worker that stops without doing so
//   leaves   calls whose effect stays, each with what the shell undoes it with for a worker
//            that stops: the method, and which arguments it takes of the ones that were given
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
        },
        // Every output, input and stream. Its object is AudioService, which has them.
        Pipewire: {
            derive: {
                ready: service => service.pipewireReady === true,
                nodes: service => _nodes(service.allNodes),
                defaultSink: service => service.sink?.id ?? null,
                defaultSource: service => service.source?.id ?? null
            },
            // A node by its id.
            calls: {
                setOutputVolume: ["number", "number"],
                setOutputMuted: ["number", "boolean"],
                setInputVolume: ["number", "number"],
                setInputMuted: ["number", "boolean"]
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
        },
        UPower: {
            derive: {
                onBattery: service => service.onBattery === true,
                displayDevice: service => _fields(service.displayDevice, DEVICE_FIELDS),
                devices: service => _values(service.devices).map(device => _fields(device, DEVICE_FIELDS))
            }
        },
        PowerProfiles: {
            derive: {
                profile: service => service.profile,
                hasPerformanceProfile: service => service.hasPerformanceProfile === true,
                degradationReason: service => service.degradationReason ?? 0
            },
            calls: {
                setProfile: ["number"]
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
            },
            calls: {
                // One of the windows, by its id, and what to do with it.
                window: ["string", "string"]
            }
        },
        // As its own module has it. Not `dispatch`, which starts programs when asked: a worker
        // dispatches with hyprctl, whose commands are held against the plugin's permissions.
        Hyprland: {
            derive: {
                usingLua: service => service.usingLua === true,
                monitors: service => _values(service.monitors).map(monitor => Object.assign(_fields(monitor, ["id", "name", "description", "x", "y", "width", "height", "scale", "focused", "lastIpcObject"]), {
                            activeWorkspace: monitor.activeWorkspace?.id ?? null,
                            specialWorkspace: monitor.specialWorkspace?.id ?? null
                        })),
                workspaces: service => _values(service.workspaces).map(workspace => Object.assign(_fields(workspace, ["id", "address", "name", "type", "active", "focused", "urgent", "hasFullscreen", "lastIpcObject"]), {
                            monitor: workspace.monitor?.name ?? ""
                        })),
                toplevels: (service, context) => _values(service.toplevels).map(toplevel => Object.assign(_fields(toplevel, ["address", "title", "activated", "urgent", "lastIpcObject"]), {
                            window: toplevel.wayland ? String(context.windowKey(toplevel.wayland)) : "",
                            workspace: toplevel.workspace?.id ?? null,
                            monitor: toplevel.monitor?.name ?? ""
                        }))
            },
            signals: ["rawEvent"],
            calls: {
                refreshMonitors: [],
                refreshWorkspaces: [],
                refreshToplevels: []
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
            props: ["nightModeEnabled", "suppressOSD"],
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
            signals: ["positionJumped"],
            calls: {
                play: [],
                pause: [],
                playPause: [],
                stop: [],
                next: [],
                previous: [],
                previousOrRewind: [],
                // One of the players, by its bus name: what to do, and the value for what
                // takes one.
                player: ["string", "string", "number"],
                playerPosition: ["string"]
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
            props: ["idleInhibited", "locked", "preparingForSleep", "idleHint", "sleepRequested"],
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
        BarWidgetService: {
            calls: {
                triggerWidgetPopout: ["plugin"]
            }
        },
        // Only for a plugin that asks, as the rest: whether what it is about to take a picture
        // of is in the way.
        PopoutService: {
            derive: {
                controlCenterShown: service => service.controlCenterPopout?.shouldBeVisible === true,
                controlCenterClosing: service => service.controlCenterPopout?.isClosing === true,
                islandControlCenterOpen: service => service.islandControlCenterOpen === true,
                dashShown: service => service.dankDashPopout?.shouldBeVisible === true || service.dankDashPopout?.dashVisible === true,
                dashClosing: service => service.dankDashPopout?.isClosing === true,
                batteryShown: service => service.batteryPopoutLoader?.item?.shouldBeVisible === true,
                processListShown: service => service.processListPopoutLoader?.item?.shouldBeVisible === true
            }
        },
        // How much of each edge of each screen the bars and docks take.
        ShellLayout: {
            derive: {
                edges: (service, context) => {
                    const out = {};
                    for (const screen of context.screens) {
                        const sides = out[screen.name] = {};
                        for (const side of ["top", "bottom", "left", "right"]) {
                            const edge = service.edge(screen, side);
                            sides[side] = {
                                reservation: edge?.reservation ?? 0,
                                island: !!edge?.island,
                                islandThickness: edge?.islandThickness ?? 0,
                                dock: context.dockReservation(screen, side)
                            };
                        }
                    }
                    return out;
                }
            }
        },
        // The user's bars and frame, for a plugin that puts something next to them. Its object is
        // SettingsData, and a worker is only told for code that reads them.
        BarSettings: {
            props: ["frameEnabled", "frameBarSize", "frameThickness"],
            derive: {
                barConfigs: (service, context) => _bars(service.barConfigs, context),
                controlCenterWidgets: (service, context) => context.open ? _plain(service.controlCenterWidgets) : _ownWidgets(service.controlCenterWidgets, context),
                barScreens: (service, context) => {
                    const out = {};
                    for (const config of (service.barConfigs ?? []).filter(Boolean))
                        out[config.id] = _screenNames(context, screen => service.barConfigCoversScreen(config, screen));
                    return out;
                },
                revealedBars: service => Object.keys(service.barIpcRevealStates ?? {})
            },
            calls: {
                setBarIpcReveal: ["bar", "boolean"]
            },
            leaves: {
                setBarIpcReveal: ["setBarIpcReveal", [0, false]]
            }
        },
        // The outputs and inputs the user hid from the lists. Its object is SessionData.
        HiddenDevices: {
            props: ["hiddenOutputDeviceNames", "hiddenInputDeviceNames"]
        },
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
    // Shown to every plugin whose access is what its permissions come to, and not the name of a
    // state grant either: what a manifest's own list names is no more than what it named.
    more: {
        MediaAccentService: {
            props: ["hasAccent", "artAccent"],
            derive: _colors(["accent", "highlight", "readableAccent", "readableHighlight", "onAccent", "accentContainer", "onAccentContainer", "accentSecondaryContainer", "onAccentSecondaryContainer", "accentHover", "accentPressed", "accentTrack", "accentRail", "accentSubtle"])
        },
        // How loud six bands of what is played are.
        CavaService: {
            props: ["values", "cavaAvailable"],
            calls: {
                hold: [],
                letGo: []
            },
            refs: {
                hold: "letGo"
            }
        },
        // Whether something uses the microphone, a camera or the screen, not what.
        PrivacyService: {
            props: ["microphoneActive", "cameraActive", "screensharingActive"],
            calls: {
                addRef: [],
                removeRef: []
            },
            refs: {
                addRef: "removeRef"
            }
        },
        BatteryService: {
            props: ["peripheralDevices", "bluetoothDevices"],
            calls: {
                addRef: [],
                removeRef: []
            },
            refs: {
                addRef: "removeRef"
            }
        },
        BluetoothService: {
            props: ["available", "enabled", "discovering", "connected"],
            derive: {
                known: service => _values(service.adapter?.devices).map(device => _fields(device, DEVICE_STATE))
            }
        },
        BrightnessService: {
            props: ["brightnessAvailable", "brightnessLevel", "currentDevice", "devices", "deviceBrightness", "brightnessVersion"],
            derive: {
                ranges: service => {
                    const out = {};
                    for (const device of service.devices ?? [])
                        out[device.id] = [service.brightnessMinimum(device), service.brightnessMaximum(device)];
                    return out;
                }
            },
            calls: {
                setBrightness: ["number", "string", "boolean"],
                rescanDevices: []
            }
        },
        DisplayService: {
            props: ["automationAvailable", "gammaControlAvailable", "gammaCurrentTemp", "gammaIsDay", "gammaNextTransition", "gammaSunriseTime", "gammaSunsetTime"]
        },
        NightModeService: {
            props: ["nightModeEnabled", "gammaIsDay"]
        },
        SessionData: {
            props: ["nightModeTemperature", "nightModeHighTemperature", "nightModeAutoEnabled", "nightModeAutoMode"],
            calls: {
                setNightModeTemperature: ["number"],
                setNightModeHighTemperature: ["number"],
                setNightModeAutoEnabled: ["boolean"],
                setNightModeAutoMode: [
                    {
                        oneOf: ["time", "location"]
                    }
                ],
                setMonitorWallpaperFillMode: ["screen",
                    {
                        oneOf: FILL_MODES
                    }
                ]
            }
        },
        SettingsData: {
            calls: {
                setMatugenTargetMonitor: ["screen"],
                updateDesktopWidgetInstance: ["instance", "data"],
                createDesktopWidgetInstance: ["plugin", "string", "data"]
            }
        },
        // The colors for a picture, as the shell makes them for a wallpaper.
        Theme: {
            calls: {
                setDesiredTheme: [
                    {
                        oneOf: ["image"]
                    },
                    "image", "boolean", "string"],
                setLightMode: ["boolean"],
                generateSystemThemesFromCurrentTheme: []
            }
        },
        SessionService: {
            props: ["hibernateSupported", "softRebootSupported"],
            derive: {
                powerActions: service => {
                    const out = {};
                    for (const action of POWER_ACTIONS.concat(["lock", "restart", "switchuser"]))
                        out[action] = _plain(service.getPowerActionData(action));
                    return out;
                }
            },
            calls: {
                executePowerAction: [
                    {
                        oneOf: POWER_ACTIONS
                    }
                ]
            }
        },
        CompositorService: {
            calls: {
                powerOffMonitors: [],
                powerOnMonitors: []
            }
        },
        // mango's windows and tags. Not all of `dispatch`, which starts programs when asked.
        MangoService: {
            props: ["available", "socketPath", "windows", "outputs", "activeOutput", "tagCount", "currentKeyboardLayout"],
            signals: ["stateChanged"],
            calls: {
                dispatch: ["string"]
            }
        },
        DMSNetworkService: {
            props: ["activeNames", "activeUuids", "vpnIsBusy", "connectingVpnUuid", "lastConnectedVpnUuid", "vpnError", "vpnErrorUuid"],
            derive: {
                vpnActive: service => (service.vpnActive ?? []).map(vpn => _fields(vpn, ["uuid", "name", "state", "device"])),
                vpnProfiles: (service, context) => (service.vpnProfiles ?? []).map(profile => Object.assign(_fields(profile, ["uuid", "name", "type", "serviceType"]), {
                            typeLabel: context.vpnType(profile)
                        }))
            },
            calls: {
                connectVpn: ["string", "boolean"],
                disconnectVpn: ["string"],
                disconnectAllVpns: []
            }
        },
        TailscaleService: {
            props: ["available", "connected"],
            derive: {
                selfNode: service => service.selfNode ? _fields(service.selfNode, ["id", "hostname", "dnsName", "tailscaleIp", "online", "os"]) : null
            },
            calls: {
                hold: [],
                letGo: []
            },
            refs: {
                hold: "letGo"
            }
        },
        WlrOutputService: {
            props: ["wlrOutputAvailable", "outputs"],
            signals: ["stateChanged"]
        },
        SystemUpdateService: {
            props: ["sysupdateAvailable", "isChecking", "isUpgrading", "updateCount"]
        },
        TrashService: {
            props: ["count"],
            calls: {
                refreshCount: [],
                openTrash: [],
                emptyTrash: []
            }
        },
        // Which terminal the user has, and what it takes a command after.
        MuxService: {
            props: ["terminal"],
            derive: {
                terminalFlag: service => _plain(service.getTerminalFlag(service.terminal))
            }
        },
        // What a plugin shows in the island, under its own id.
        IslandActivityService: {
            calls: {
                publish: ["plugin", "string", "data"],
                remove: ["plugin", "string"],
                clearSource: ["plugin"]
            },
            leaves: {
                publish: ["clearSource", [0]]
            }
        },
        DesktopWidgetRegistry: {
            props: ["editing"]
        },
        DashRegistry: {
            derive: {
                entries: _dashEntries
            },
            calls: {
                setOptions: ["dash", "data", "string"]
            }
        },
        DgopService: {
            props: ["networkHistory"],
            calls: {
                setSortBy: [
                    {
                        oneOf: ["cpu", "memory", "name", "pid"]
                    }
                ]
            }
        }
    },
    // The ones below are for a plugin with the permission of that name.
    processes: {
        DgopService: {
            derive: {
                allProcesses: service => (service.allProcesses ?? []).slice(0, 1000).map(process => _fields(process, PROCESS_FIELDS))
            },
            calls: {
                holdProcesses: [],
                letGoProcesses: []
            },
            refs: {
                holdProcesses: "letGoProcesses"
            }
        }
    },
    notifications_read: {
        NotificationService: {
            derive: {
                historyList: service => (service.historyList ?? []).slice(0, 100).map(entry => _notification(entry, entry.id, entry.timestamp)),
                shown: service => Array.from(service.allWrappers ?? []).filter(Boolean).slice(0, 100).map(wrapper => _notification(wrapper, wrapper.notification?.id, wrapper.time?.getTime()))
            },
            calls: {
                dismiss: ["string"]
            }
        }
    },
    "use:calendar": {
        CalendarService: {
            props: ["eventsByDate", "calendarAvailable", "isLoading"],
            calls: {
                loadEvents: ["number", "number"]
            }
        }
    },
    weather: {
        WeatherService: {
            props: ["weather"],
            calls: {
                forceRefresh: []
            }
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

const PLAYER_ACTIONS = ["play", "pause", "togglePlaying", "stop", "next", "previous"];

// Calls of STATE that are not methods of the shell's singleton of that name, but made by
// invoke() from an id and what to do.
const OWN_CALLS = {
    MprisController: ["player", "playerPosition"],
    CompositorService: ["window"],
    Pipewire: ["setOutputVolume", "setOutputMuted", "setInputVolume", "setInputMuted"],
    PowerProfiles: ["setProfile"],
    CavaService: ["hold", "letGo"],
    TailscaleService: ["hold", "letGo"],
    DgopService: ["holdProcesses", "letGoProcesses"],
    NotificationService: ["dismiss"],
    BarSettings: ["setBarIpcReveal"]
};

// The permission one of them needs, "" for none. PluginPermissions.guardOf() has the others.
function guardOf(service, method) {
    if (service === "CompositorService" && method === "window")
        return "compositor";
    if (service === "Pipewire" && method.startsWith("setInput"))
        return "microphone";
    if (service === "PowerProfiles" && method === "setProfile")
        return "use:power-profile";
    return "";
}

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
// { screens, plugins, open, windowKey, dockReservation, vpnType }: the shell's screens, the ids
// of the worker's plugins, whether the worker reaches everything anyway, and what tells the id
// of a window, the room a dock takes at the edge of a screen and what kind of VPN one is.
function read(service, object, names, context) {
    const out = {};
    if (!object)
        return out;
    const around = {
        screens: context?.screens ?? [],
        plugins: context?.plugins ?? [],
        open: context?.open === true,
        windowKey: context?.windowKey ?? (() => ""),
        dockReservation: context?.dockReservation ?? (() => 0),
        vpnType: context?.vpnType ?? (() => "VPN")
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

// What undoes a call for a worker that stops, as { method, args }, or null.
function leftBy(service, method, args) {
    for (const name in STATE) {
        const leaves = STATE[name][service]?.leaves;
        if (leaves && Object.prototype.hasOwnProperty.call(leaves, method))
            return {
                method: leaves[method][0],
                args: leaves[method][1].map(arg => typeof arg === "number" ? args[arg] : arg)
            };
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
// knows the worker and the shell: { plugin(id), instance(id), dash(id), entry(id), screen(name),
// bar(id), image(path) }, each the value to pass on or null.
function _resolved(resolve, type, value) {
    const found = resolve && typeof resolve[type] === "function" ? resolve[type](value) : null;
    return found === null || found === undefined ? undefined : found;
}

function _argument(type, value, resolve) {
    if (type && typeof type === "object" && type.oneOf)
        return type.oneOf.indexOf(value) !== -1 ? value : undefined;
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
    case "dash":
    case "screen":
    case "bar":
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
const MAX_INSTANCES = 8;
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

// As many as the runtime opens in a worker for one program, and how much is copied at once: what
// is more waits until the plugin starts again with it.
const MOST_FILES = 16;
const MOST_COPIED = 256 * 1024 * 1024;

// What becomes of files the user chose, each { path, real, folder, size } with "" for `real` if it
// is not one to hand over: { paths, files, late }. `paths` is what the plugin is told, `files` what
// is copied between the user's and the worker's, { from, to }, and `late` is true if there is one
// that the plugin has to start again for. A worker shows its plugins a home directory of their
// own, where a file can be put at the path it has, and nothing can be put outside of that.
function chosenPlan(files, saving, home, read, write, number) {
    const within = (path, folders) => folders.some(folder => path === folder || path.startsWith(folder.replace(/\/$/, "") + "/"));
    const out = {
        paths: [],
        files: [],
        late: false
    };
    let left = MOST_COPIED;
    for (const file of files) {
        const shown = within(file.path, read.concat(write));
        const own = file.path.startsWith(home + "/") && !shown;
        let path = file.path;
        // Gone meanwhile, or not one to hand over: what is written there would not be saved.
        if (!file.real)
            continue;
        if (saving && !within(path, write)) {
            // In the plugin's own home, where it is still there if it cannot be saved.
            if (!own)
                path = home + "/.saved/" + number + "/" + path.substring(path.lastIndexOf("/") + 1);
            out.files.push({
                from: path,
                to: file.real
            });
        } else if (!saving && !shown) {
            if (own && !file.folder && file.size <= left) {
                left -= file.size;
                out.files.push({
                    from: file.real,
                    to: path
                });
            } else {
                out.late = true;
            }
        }
        out.paths.push(path);
    }
    return out;
}

// Both copy only what they were told of, not what a link leads to that a plugin puts in its place
// meanwhile, so what is looked at is the file that was opened.
const _GIVE = `while [ $# -gt 1 ]; do
    {
        [ -f /proc/self/fd/0 ] && [ "$(readlink /proc/self/fd/0)" = "$1" ] || exit 2
        cp --reflink=auto -- /proc/self/fd/0 "$2" 2> /dev/null || cat > "$2" || exit 1
    } < "$1" || exit 2
    shift 2
done`;

const _SAVE = `exec 3<> "$2" || exit 1
[ -f /proc/self/fd/3 ] && [ "$(readlink /proc/self/fd/3)" = "$2" ] || exit 2
cat -- "$1" > /proc/self/fd/3`;

// The command that copies `files` of the user's, { from, to }, into a worker, with those of its
// arguments that are the worker's: { command, files }.
function givesFiles(files) {
    const command = ["sh", "-c", _GIVE, "plugin-give"];
    const inside = [];
    for (const file of files) {
        command.push(file.from, file.to);
        inside.push({
            arg: command.length - 1,
            from: 0,
            mode: "write"
        });
    }
    return {
        command: command,
        files: inside
    };
}

// The same for one file of a worker's, to the user's.
function savesFile(file) {
    return {
        command: ["sh", "-c", _SAVE, "plugin-save", file.from, file.to],
        files: [
            {
                arg: 4,
                from: 0,
                mode: "read"
            }
        ]
    };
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

function _controlPlayer(object, player, action, value) {
    if (PLAYER_ACTIONS.indexOf(action) !== -1) {
        player[action]();
        return true;
    }
    if (action === "activate") {
        object.setActivePlayer(player);
        return true;
    }
    if (typeof value !== "number")
        return false;
    switch (action) {
    case "seek":
    case "position":
        if (player.canSeek)
            player.position = Math.max(0, Math.min(player.length, action === "seek" ? player.position + value : value));
        return true;
    case "volume":
        if (player.volumeSupported)
            player.volume = Math.max(0, Math.min(1, value));
        return true;
    case "shuffle":
        if (player.shuffleSupported)
            player.shuffle = value === 1;
        return true;
    case "loop":
        if (player.loopSupported && [0, 1, 2].indexOf(value) !== -1)
            player.loopState = value;
        return true;
    }
    return false;
}

function _controlWindow(object, toplevel, action) {
    switch (action) {
    case "activate":
        object.activateToplevel(toplevel);
        return true;
    case "toggle":
        object.toggleToplevel(toplevel);
        return true;
    case "close":
        toplevel.close();
        return true;
    case "maximized":
    case "minimized":
    case "fullscreen":
        toplevel[action] = true;
        return true;
    case "unmaximized":
    case "unminimized":
    case "unfullscreen":
        toplevel[action.substring(2)] = false;
        return true;
    }
    return false;
}

// Makes an allowed call: false if there is nothing to make it on, true if it was made, and
// anything else is the answer to it.
// `iconTheme` is the user's, for the colors the shell makes.
function invoke(service, object, method, args, iconTheme) {
    if (!object)
        return false;
    switch (service + "." + method) {
    case "CavaService.hold":
    case "TailscaleService.hold":
        object.refCount++;
        return true;
    case "CavaService.letGo":
    case "TailscaleService.letGo":
        object.refCount = Math.max(0, object.refCount - 1);
        return true;
    case "DgopService.holdProcesses":
        object.addRef(["processes"]);
        return true;
    case "DgopService.letGoProcesses":
        object.removeRef(["processes"]);
        return true;
    case "Theme.setDesiredTheme":
        if (!args[1] || !/^scheme-[a-z-]{1,32}$/.test(args[3]))
            return false;
        object.setDesiredTheme("image", args[1], args[2], iconTheme, args[3], null);
        return true;
    case "Theme.setLightMode":
        object.setLightMode(args[0] === true, true, true);
        return true;
    case "SessionData.setNightModeTemperature":
    case "SessionData.setNightModeHighTemperature":
        object[method](Math.round(Math.max(1000, Math.min(10000, args[0]))));
        return true;
    case "MangoService.dispatch":
        if (!object.available || !/^(minimized|focusid) client,\d{1,20}$/.test(args[0]))
            return false;
        object.dispatch(args[0]);
        return true;
    case "NotificationService.dismiss":
        {
            const wrapper = Array.from(object.allWrappers ?? []).find(candidate => candidate?.notification && String(candidate.notification.id) === args[0]);
            if (!wrapper)
                return false;
            object.dismissNotification(wrapper);
            return true;
        }
    case "CalendarService.loadEvents":
        if (!(args[1] >= args[0] && args[1] - args[0] < 400 * 86400000))
            return false;
        object.loadEvents(new Date(args[0]), new Date(args[1]));
        return true;
    case "IslandActivityService.publish":
        {
            // Without a picture, whose address the shell would open for the plugin, and without
            // what a click calls of other plugins.
            const payload = Object.assign({}, args[2]);
            for (const key of ["image", "clickAction", "clickTarget", "clickMethod"])
                delete payload[key];
            return object.publish(args[0], args[1], payload, true) === true;
        }
    case "SettingsData.updateDesktopWidgetInstance":
        {
            // Not its configuration as a whole, nor which plugin's it is.
            const updates = pick(args[1], ["enabled", "name", "positions"]);
            if (Object.keys(updates).length === 0 || ("enabled" in updates && typeof updates.enabled !== "boolean") || ("name" in updates && typeof updates.name !== "string"))
                return false;
            object.updateDesktopWidgetInstance(args[0], updates);
            return true;
        }
    case "SettingsData.createDesktopWidgetInstance":
        {
            if ((object.desktopWidgetInstances ?? []).filter(instance => instance?.widgetType === args[0]).length >= MAX_INSTANCES)
                return false;
            const config = Object.assign({}, args[2]);
            for (const key of PLACEMENT_KEYS)
                delete config[key];
            object.createDesktopWidgetInstance(args[0], args[1], config);
            return true;
        }
    }
    if (service === "MprisController" && (method === "player" || method === "playerPosition")) {
        const player = Array.from(object.availablePlayers ?? []).find(candidate => candidate?.dbusName === args[0]);
        if (!player)
            return false;
        return method === "playerPosition" ? Number(player.position) || 0 : _controlPlayer(object, player, args[1], args[2]);
    }
    if (service === "CompositorService" && method === "window") {
        const toplevel = Array.from(object.sortedToplevels ?? []).find(candidate => candidate && String(object.windowKey(candidate)) === args[0]);
        return !!toplevel && _controlWindow(object, toplevel, args[1]);
    }
    if (service === "Pipewire") {
        const output = method.startsWith("setOutput");
        const node = Array.from(object.allNodes ?? []).find(candidate => candidate?.audio && candidate.id === args[0]);
        // An input is not to be reached as an output, which needs no permission.
        if (!node || node.isSink !== output || args[1] === undefined)
            return false;
        if (method.endsWith("Muted"))
            node.audio.muted = args[1];
        else
            object.setNodeVolume(node, Math.max(0, Math.min(2, args[1])));
        return true;
    }
    if (service === "PowerProfiles") {
        if ([0, 1, 2].indexOf(args[0]) === -1 || (args[0] === 2 && !object.hasPerformanceProfile))
            return false;
        object.profile = args[0];
        return true;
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
