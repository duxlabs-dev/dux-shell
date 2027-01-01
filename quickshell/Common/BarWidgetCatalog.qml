pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../Services/SysmonCatalog.js" as SysmonCatalog

Singleton {
    id: root

    readonly property var widgets: [
        {
            "id": "layout",
            "text": I18n.tr("Layout"),
            "description": I18n.tr("Display and switch MangoWC layouts"),
            "icon": "view_quilt",
            "section": "left"
        },
        {
            "id": "launcherButton",
            "text": I18n.tr("App launcher"),
            "description": I18n.tr("Quick access to application launcher"),
            "icon": "apps",
            "section": "left"
        },
        {
            "id": "workspaceSwitcher",
            "text": I18n.tr("Workspace switcher"),
            "description": I18n.tr("Shows current workspace and allows switching"),
            "icon": "view_module",
            "section": "left"
        },
        {
            "id": "focusedWindow",
            "text": I18n.tr("Focused window"),
            "description": I18n.tr("Display currently focused application title"),
            "icon": "window",
            "section": "left"
        },
        {
            "id": "runningApps",
            "text": I18n.tr("Running apps"),
            "description": I18n.tr("Shows all running applications with focus indication"),
            "icon": "apps",
            "section": "left"
        },
        {
            "id": "appsDock",
            "text": I18n.tr("Apps dock"),
            "description": I18n.tr("Pinned and running apps with drag-and-drop"),
            "icon": "dock_to_bottom",
            "section": "left"
        },
        {
            "id": "island",
            "text": I18n.tr("Island"),
            "description": I18n.tr("Live activities that grow out of the bar", "bar widget catalog: island widget description"),
            "icon": "blur_on",
            "section": "center",
            "single": true,
            "barOnly": true
        },
        {
            "id": "clock",
            "text": I18n.tr("Clock"),
            "description": I18n.tr("Current time and date display"),
            "icon": "schedule",
            "section": "center"
        },
        {
            "id": "weather",
            "text": I18n.tr("Weather"),
            "description": I18n.tr("Current weather conditions and temperature"),
            "icon": "wb_sunny",
            "section": "center"
        },
        {
            "id": "music",
            "text": I18n.tr("Media"),
            "description": I18n.tr("Now playing and media controls"),
            "icon": "music_note",
            "section": "center"
        },
        {
            "id": "clipboard",
            "text": I18n.tr("Clipboard manager"),
            "description": I18n.tr("Access clipboard history"),
            "icon": "content_paste",
            "section": "right"
        },
        {
            "id": "sysmon",
            "text": I18n.tr("System Monitor", "system monitor widget name"),
            "description": I18n.tr("CPU, memory, network, and disk monitoring", "system monitor widget description"),
            "icon": "monitoring",
            "section": "right"
        },
        {
            "id": "systemTray",
            "text": I18n.tr("System tray"),
            "description": I18n.tr("System notification area icons"),
            "icon": "notifications",
            "section": "right"
        },
        {
            "id": "privacyIndicator",
            "text": I18n.tr("Privacy indicator"),
            "description": I18n.tr("Shows when microphone, camera, or screen sharing is active"),
            "icon": "privacy_tip",
            "section": "right"
        },
        {
            "id": "controlCenterButton",
            "text": I18n.tr("Control Center"),
            "description": I18n.tr("Access to system controls and settings"),
            "icon": "settings",
            "section": "right"
        },
        {
            "id": "notificationButton",
            "text": I18n.tr("Notification Center"),
            "description": I18n.tr("Access to notifications and do not disturb"),
            "icon": "notifications",
            "section": "right"
        },
        {
            "id": "battery",
            "text": I18n.tr("Battery"),
            "description": I18n.tr("Battery and power management"),
            "icon": "battery_std",
            "section": "right"
        },
        {
            "id": "vpn",
            "text": I18n.tr("VPN", "virtual private network, widget and page title"),
            "description": I18n.tr("VPN status and quick connect"),
            "icon": "vpn_key",
            "section": "right"
        },
        {
            "id": "idleInhibitor",
            "text": I18n.tr("Idle inhibitor", "feature that keeps the session from going idle"),
            "description": I18n.tr("Prevent screen timeout"),
            "icon": "local_cafe",
            "section": "right"
        },
        {
            "id": "capsLockIndicator",
            "text": I18n.tr("Caps Lock indicator"),
            "description": I18n.tr("Shows when caps lock is active"),
            "icon": "shift_lock",
            "section": "right"
        },
        {
            "id": "spacer",
            "text": I18n.tr("Spacer", "bar widget name, empty space between widgets"),
            "description": I18n.tr("Customizable empty space"),
            "icon": "more_horiz",
            "section": "right"
        },
        {
            "id": "separator",
            "text": I18n.tr("Separator", "bar widget name, visual divider between widgets"),
            "description": I18n.tr("Visual divider between widgets"),
            "icon": "remove",
            "section": "right"
        },
        {
            "id": "keyboard_layout_name",
            "text": I18n.tr("Keyboard layout"),
            "description": I18n.tr("Displays the active keyboard layout and allows switching"),
            "icon": "keyboard",
            "section": "right"
        },
        {
            "id": "input_method_name",
            "text": I18n.tr("Input method"),
            "description": I18n.tr("Displays the active fcitx5 input method and opens a menu to change it", "bar widget description"),
            "icon": "language",
            "section": "right"
        },
        {
            "id": "notepadButton",
            "text": I18n.tr("Notepad"),
            "description": I18n.tr("Quick access to notepad"),
            "icon": "assignment",
            "section": "right"
        },
        {
            "id": "colorPicker",
            "text": I18n.tr("Color Picker"),
            "description": I18n.tr("Quick access to color picker"),
            "icon": "palette",
            "section": "right"
        },
        {
            "id": "systemUpdate",
            "text": I18n.tr("System update"),
            "description": I18n.tr("Check for system updates"),
            "icon": "update",
            "section": "right"
        },
        {
            "id": "powerMenuButton",
            "text": I18n.tr("Power", "noun, power menu widget name, shutdown and reboot actions"),
            "description": I18n.tr("Display the power system menu"),
            "icon": "power_settings_new",
            "section": "right"
        }
    ]

    readonly property var optionFiles: ({
            "launcherButton": "LauncherButtonOptions.qml",
            "workspaceSwitcher": "WorkspaceSwitcherOptions.qml",
            "clock": "ClockOptions.qml",
            "music": "MusicOptions.qml",
            "focusedWindow": "FocusedWindowOptions.qml",
            "runningApps": "RunningAppsOptions.qml",
            "appsDock": "AppsDockOptions.qml",
            "systemTray": "SystemTrayOptions.qml",
            "battery": "BatteryOptions.qml",
            "controlCenterButton": "ControlCenterOptions.qml",
            "notificationButton": "NotificationButtonOptions.qml",
            "privacyIndicator": "PrivacyOptions.qml",
            "keyboard_layout_name": "KeyboardLayoutOptions.qml",
            "input_method_name": "InputMethodOptions.qml",
            "sysmon": "SystemMonitorOptions.qml",
            "systemUpdate": "SystemUpdateOptions.qml",
            "island": "IslandOptions.qml"
        })

    function get(id) {
        return widgets.find(widget => widget.id === id) ?? null;
    }

    function optionsFile(id) {
        return optionFiles[id] ?? "";
    }

    // Title and subtitle that tell two system monitor widgets apart; null for every other widget.
    function entryInfo(entry) {
        if (entry?.id !== "sysmon" && entry?.widgetId !== "sysmon")
            return null;
        const shown = SysmonService.widgetMetrics(entry).filter(m => m.on);
        if (shown.length === 0)
            return null;
        if (shown.length === 1) {
            const m = shown[0];
            const type = SysmonCatalog.typeOf(m.device);
            return {
                "text": m.mount ?? SysmonService.displayName(m.device),
                "description": m.vals.map(v => SysmonService.valueLabel(type, v)).join(", ")
            };
        }
        const names = [];
        for (const m of shown) {
            const name = m.mount ?? SysmonService.displayName(m.device);
            if (name && names.indexOf(name) < 0)
                names.push(name);
        }
        return {
            "text": names.join(", "),
            "description": get("sysmon")?.description ?? ""
        };
    }

    function displayInfo(item, base = item) {
        return Object.assign({}, base, entryInfo(item));
    }

    function hasOptions(id) {
        return optionFiles[id] !== undefined;
    }

    function availability() {
        const dgop = {
            "enabled": DgopService.dgopAvailable,
            "warning": DgopService.dgopAvailable ? undefined : I18n.tr("Requires %1", "missing program").arg("dgop")
        };
        return {
            "layout": {
                "enabled": CompositorService.isMango && MangoService.available,
                "warning": !CompositorService.isMango ? I18n.tr("Requires MangoWC compositor") : (!MangoService.available ? I18n.tr("Mango service not available") : undefined)
            },
            "sysmon": dgop,
            "weather": {
                "warning": SettingsData.weatherEnabled ? undefined : I18n.tr("Requires %1", "reason a setting is greyed out, %1 is a setting label").arg(I18n.tr("Weather"))
            },
            "input_method_name": {
                "warning": Fcitx5Service.available && Fcitx5Service.configurable ? undefined : I18n.tr("Requires %1", "missing program").arg("fcitx5")
            },
            "systemUpdate": {
                "enabled": SystemUpdateService.sysupdateAvailable,
                "warning": SystemUpdateService.sysupdateAvailable ? undefined : I18n.tr("Requires DMS server with sysupdate capability")
            }
        };
    }

    function definitions() {
        const available = availability();
        const core = widgets.map(widget => Object.assign({
                "enabled": true
            }, widget, available[widget.id] ?? {}));
        const plugins = PluginService.getAllPluginVariants().map(variant => ({
                    "id": variant.fullId,
                    "pluginId": variant.pluginId,
                    "text": variant.name,
                    "description": variant.description,
                    "icon": variant.icon,
                    "enabled": variant.loaded,
                    "warning": !variant.loaded ? I18n.tr("Plugin is disabled - enable in Plugins settings to use") : undefined
                }));
        return core.concat(plugins);
    }

    function addable(config, all) {
        return (all ?? definitions()).filter(widget => widget.enabled !== false && !(widget.single && SettingsData.barWidgetEntry(config, widget.id))).map(widget => {
            if (widget.id !== "island")
                return widget;
            if (SettingsData.isIslandBarConfig(config))
                return Object.assign({}, widget, {
                    "disabled": true,
                    "description": I18n.tr("This bar is the Island", "bar widget picker: island widget unavailable on an island-layout bar")
                });
            if (!SettingsData.islandWidgetBlocked(config))
                return widget;
            return Object.assign({}, widget, {
                "disabled": true,
                "description": I18n.tr("An Island bar already covers a display this bar is on", "bar widget picker: island widget blocked by an island-layout bar sharing a display")
            });
        });
    }

    // Every widget reaches the general options page (placement); spacers and separators configure inline on their row.
    readonly property var islandGroups: [
        {
            "id": "workspaces",
            "icon": "view_module",
            "text": I18n.tr("Workspace switcher"),
            "description": "",
            "settings": {
                "tab": "dankbar_appearance",
                "section": "islandWorkspaces"
            }
        },
        {
            "id": "media",
            "icon": "music_note",
            "text": I18n.tr("Media / Launcher", "island settings: media or launcher slot row"),
            "description": "",
            "settings": {
                "tab": "dankbar_settings",
                "section": "islandMediaClockVisible"
            }
        },
        {
            "id": "clock",
            "icon": "schedule",
            "text": I18n.tr("Clock", "island settings: pinned clock row in the home layout"),
            "description": I18n.tr("Current time and date display"),
            "locked": true,
            "settings": {
                "tab": "dankbar_appearance",
                "section": "islandHomeClockDisplay"
            }
        },
        {
            "id": "weather",
            "icon": "wb_sunny",
            "text": I18n.tr("Weather", "island settings: weather slot row"),
            "description": SettingsData.weatherEnabled ? "" : I18n.tr("Enable weather in Weather to show this shortcut", "island settings: weather slot disabled hint"),
            "settings": {
                "tab": "weather",
                "section": "weatherEnabled"
            }
        },
        {
            "id": "status",
            "icon": "settings",
            "text": I18n.tr("Control Center", "island settings: battery or control center slot row"),
            "description": "",
            "settings": {
                "tab": "dankbar_appearance",
                "section": "islandHomeStatusContent"
            }
        },
        {
            "id": "volume",
            "icon": "volume_up",
            "text": I18n.tr("Volume", "island settings: volume slot row"),
            "description": "",
            "settings": {
                "tab": "dankbar_appearance",
                "section": "islandHomeVolumeDisplay"
            }
        },
        {
            "id": "brightness",
            "icon": "brightness_6",
            "text": I18n.tr("Brightness", "island settings: brightness slot row"),
            "description": "",
            "settings": {
                "tab": "dankbar_appearance",
                "section": "islandActivities"
            }
        },
        {
            "id": "notifications",
            "icon": "notifications",
            "text": I18n.tr("Notifications", "island settings: notification badge slot row"),
            "description": "",
            "settings": {
                "tab": "dankbar_settings",
                "section": "islandNotifications"
            }
        },
        {
            "id": "privacy",
            "icon": "privacy_tip",
            "text": I18n.tr("Privacy", "island settings: microphone, camera and screen share indicator slot row"),
            "description": I18n.tr("Shown only while the microphone, camera or screen sharing is in use", "island settings: privacy slot hint")
        },
        {
            "id": "keyboardLayout",
            "icon": "keyboard",
            "text": I18n.tr("Keyboard layout"),
            "description": I18n.tr("Displays the active keyboard layout and allows switching")
        },
        {
            "id": "tray",
            "icon": "density_medium",
            "text": I18n.tr("System tray"),
            "description": "",
            "settings": {
                "tab": "dankbar_appearance",
                "section": "islandTray"
            }
        }
    ]

    function islandGroup(id) {
        return root.islandGroups.find(group => group.id === id) ?? null;
    }

    function configurable(item) {
        if (item?.islandGroup)
            return !!item.settings;
        return !!item?.pluginId || !["spacer", "separator"].includes(item?.id);
    }
}
