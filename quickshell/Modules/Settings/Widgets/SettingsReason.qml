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
