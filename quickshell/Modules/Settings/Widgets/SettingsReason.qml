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

    readonly property string matugen: {
        if (Theme.matugenAvailable)
            return "";
        if (Theme.envDisableMatugen)
            return disabledBy("DMS_DISABLE_MATUGEN");
        return requires("matugen");
    }

    readonly property string matugenInstall: Theme.envDisableMatugen ? matugen : I18n.tr("Install the %1 package for dynamic theming", "matugen installation hint, %1 is the package name").arg("matugen")

    readonly property string externalWallpaper: {
        const prefs = SettingsData.screenPreferences?.wallpaper;
        return Array.isArray(prefs) && prefs.length === 0 ? disabledBy(I18n.tr("Use external manager")) : "";
    }

    // For pages other than Appearance, which has the switch
    readonly property string externalWallpaperElsewhere: externalWallpaper && disabledBy(path(I18n.tr("Appearance", "settings page and section title for visual options"), I18n.tr("Use external manager")))

    function requires(label) {
        return I18n.tr("Requires %1", "reason a setting is greyed out, %1 is a setting label").arg(label);
    }

    function disabledBy(label) {
        return I18n.tr("Disabled by %1", "reason a setting is greyed out, %1 is a setting label or environment variable name").arg(label);
    }

    function path(...labels) {
        return labels.join(" › ");
    }

    // Cycling that is already on gets no reason, so it can always be turned off
    function wallpaperCycling(screenName) {
        const on = SessionData.perMonitorWallpaper ? SessionData.getMonitorCyclingSettings(screenName).enabled : SessionData.wallpaperCyclingEnabled;
        if (on)
            return "";
        const wallpaper = SessionData.getMonitorWallpaper(screenName);
        if (!wallpaper || wallpaper.startsWith("#") || wallpaper.startsWith("we"))
            return I18n.tr("No wallpaper selected");
        return "";
    }

    function highContrast(config, ...page) {
        if (!SettingsData.isIslandBarConfig(config) || !SettingsData.islandSetting(config, "islandHighContrast"))
            return "";
        return disabledBy(path(...page, I18n.tr("High contrast", "island settings: high contrast toggle")));
    }
}
