pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.Modules.DDash

// Texts for a row's disabledReason, "" means not blocked
Singleton {
    readonly property string reduceMotion: {
        if (!Theme.reduceMotion)
            return "";
        if (SettingsData.reduceMotion)
            return disabledBy(path(I18n.tr("Accessibility", "settings page name for accessibility options"), I18n.tr("Reduce motion")));
        return requires(path(I18n.tr("Motion", "settings page name for animation options"), I18n.tr("Duration", "animation duration slider label, also idle inhibitor duration dropdown")));
    }

    readonly property string lyrics: DashRegistry.option("media", "lyrics") === true ? "" : requires(path(I18n.tr("Media player"), I18n.tr("Lyrics", "Media player lyrics button")))

    readonly property string standardPopups: {
        const screens = ShellLayout.realScreens;
        if (screens.length === 0 || !screens.every(screen => SettingsData.dankIslandHandlesNotifications(screen)))
            return "";
        return requires(path(I18n.tr("Bar"), I18n.tr("Use standard popups", "island settings: show arriving notifications as stacked popups instead of in the island")));
    }

    readonly property string standardOsds: {
        const screens = ShellLayout.realScreens;
        if (screens.length === 0 || !screens.every(screen => SettingsData.dankIslandHandlesSystemOsd(screen)))
            return "";
        return requires(path(I18n.tr("Bar"), I18n.tr("Use standard OSDs", "island settings: show volume and brightness changes as the regular on-screen displays instead of in the island")));
    }

    function requires(label) {
        return I18n.tr("Requires %1", "reason a setting is greyed out, %1 is a setting label").arg(label);
    }

    function disabledBy(label) {
        return I18n.tr("Disabled by %1", "reason a setting is greyed out, %1 is a setting label or environment variable name").arg(label);
    }

    function path(...labels) {
        return labels.join(" › ");
    }

    function highContrast(config, ...page) {
        if (!SettingsData.isIslandBarConfig(config) || !SettingsData.islandSetting(config, "islandHighContrast"))
            return "";
        return disabledBy(path(...page, I18n.tr("High contrast", "island settings: high contrast toggle")));
    }
}
