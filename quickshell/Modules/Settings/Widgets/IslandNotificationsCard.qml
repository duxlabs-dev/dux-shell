import QtQuick
import qs.Common
import qs.Services

SettingsCard {
    id: root

    required property var store
    property string keyPrefix: "island"
    // A dot has no home layout editor, so its badge row must not follow the notifications group.
    property bool badgeGated: true

    // An island on the same display takes a feed before the Dot does.
    function dotReason(hostFor) {
        const config = root.store.config;
        if (!SettingsData.isDotBarConfig(config))
            return "";
        const screens = ShellLayout.assignedScreens(config);
        const taken = screens.length > 0 && screens.every(screen => (hostFor(screen)?.id ?? config.id) !== config.id);
        return taken ? SettingsReason.disabledBy(I18n.tr("Island")) : "";
    }

    iconName: "notifications"
    title: I18n.tr("Notifications", "island settings: notifications card title")
    settingKey: root.keyPrefix + "Notifications"
    tags: ["island", "notifications", "popup", "badge", "expand", "osd"]

    SettingsToggleRow {
        settingKey: root.keyPrefix + "NotificationPopups"
        tags: ["island", "notifications", "popup", "standard", "bar", "stack", "arrival"]
        text: I18n.tr("Use standard popups", "island settings: show arriving notifications as stacked popups instead of in the island")
        description: I18n.tr("New notifications show as regular popups", "island standard popups toggle description")
        disabledReason: root.dotReason(SettingsData.islandNotificationHost)
        checked: root.store.setting("islandNotificationPopups")
        onToggled: checked => root.store.apply("islandNotificationPopups", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "SystemOsd"
        tags: ["island", "volume", "brightness", "microphone", "caps lock", "power profile", "idle inhibitor", "osd", "level", "standard"]
        text: I18n.tr("Use standard OSDs", "island settings: show volume and brightness changes as the regular on-screen displays instead of in the island")
        disabledReason: root.dotReason(SettingsData.islandSystemOsdHost)
        checked: !root.store.setting("islandSystemOsd")
        onToggled: checked => root.store.apply("islandSystemOsd", !checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "WorkspaceOsd"
        tags: ["island", "workspace", "switch", "osd"]
        text: I18n.tr("Workspace Switch", "toggle label for workspace change OSD")
        description: I18n.tr("Show workspace changes in the island instead of the regular OSD", "island settings: workspace OSD toggle description")
        // The switch rides the live activity queue as source "workspace"; without it the regular OSD shows.
        disabledReason: {
            const taken = root.dotReason(SettingsData.islandWorkspaceHost);
            if (taken !== "")
                return taken;
            if (!SettingsData.osdWorkspaceEnabled)
                return SettingsReason.requires(SettingsReason.path(I18n.tr("On-screen displays"), I18n.tr("Workspace Switch", "toggle label for workspace change OSD")));
            if (!root.store.setting("islandActivitiesEnabled"))
                return SettingsReason.requires(I18n.tr("Plugin activities", "island activity settings"));
            if ((root.store.setting("islandExcludedSources") || []).includes("workspace"))
                return SettingsReason.disabledBy(I18n.tr("Hidden activity sources", "island activity settings"));
            return "";
        }
        checked: disabledReason === "" && root.store.setting("islandWorkspaceOsd")
        onToggled: checked => root.store.apply("islandWorkspaceOsd", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "ChargingPulse"
        tags: ["island", "battery", "charging", "plugged", "power", "pulse"]
        text: I18n.tr("Charging", "island settings: pulse the island when power is connected or removed")
        description: I18n.tr("Show the battery briefly when power is connected or removed", "island settings: charging pulse toggle description")
        visible: BatteryService.batteryAvailable
        disabledReason: root.dotReason(SettingsData.islandSystemOsdHost) || (root.store.setting("islandSystemOsd") ? "" : SettingsReason.disabledBy(I18n.tr("Use standard OSDs", "island settings: show volume and brightness changes as the regular on-screen displays instead of in the island")))
        checked: root.store.setting("islandChargingPulse")
        onToggled: checked => root.store.apply("islandChargingPulse", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "NotificationExpand"
        tags: ["island", "notifications", "expand", "arrival", "size"]
        text: I18n.tr("Expand by default", "island settings: expanded notification toggle")
        disabledReason: root.dotReason(SettingsData.islandNotificationHost) || (root.store.setting("islandNotificationPopups") ? SettingsReason.disabledBy(I18n.tr("Use standard popups", "island settings: show arriving notifications as stacked popups instead of in the island")) : "")
        checked: root.store.setting("islandNotificationExpand")
        onToggled: checked => root.store.apply("islandNotificationExpand", checked)
    }

    SettingsToggleRow {
        settingKey: root.keyPrefix + "NotificationBadgeClearOnOpen"
        tags: ["island", "home", "notifications", "badge", "unread", "clear", "dismiss", "open"]
        text: I18n.tr("Clear badge on open", "island settings: clear the notification badge when the center opens")
        checked: root.store.setting("islandNotificationBadgeClearOnOpen")
        disabledReason: !root.badgeGated || SettingsData.islandHomeGroupEnabled(root.store.config, "notifications") ? "" : SettingsReason.requires(SettingsReason.path(SettingsData.isIslandBarConfig(root.store.config) ? I18n.tr("Island widgets", "bar widget settings: widgets in the collapsed island") : I18n.tr("Home compact", "island settings: home face card title"), I18n.tr("Notifications", "island settings: notification badge slot row")))
        onToggled: checked => root.store.apply("islandNotificationBadgeClearOnOpen", checked)
    }
}
