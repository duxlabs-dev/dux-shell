pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets
import "../../Common/Format.js" as Format

Item {
    id: root

    property var parentModal: null

    readonly property bool matugenSmartCapable: Theme.matugenAvailable && DMSService.matugenSmartSupported && Theme.currentTheme === Theme.dynamic
    readonly property var modes: matugenSmartCapable ? ["manual", "time", "location", "wallpaper"] : ["manual", "time", "location"]
    readonly property var modeLabels: [I18n.tr("Standard", "light and dark mode summary, the mode only changes by hand"), I18n.tr("Schedule", "noun, time based light and dark theme switching mode"), I18n.tr("Location", "noun, automatic mode based on geographic location, also weather location card"), I18n.tr("Wallpaper")].slice(0, modes.length)
    readonly property string mode: {
        if (SettingsData.matugenSmartMode)
            return "wallpaper";
        if (!SessionData.themeModeAutoEnabled)
            return "manual";
        return SessionData.themeModeAutoMode === "location" ? "location" : "time";
    }
    readonly property bool scheduled: mode === "time" || mode === "location"
    readonly property bool ownSchedule: scheduled && !SessionData.themeModeShareGammaSettings
    readonly property bool darkMode: !SessionData.isLightMode
    readonly property bool pureBlack: SettingsData.darkSurfaceStyle === "black"

    function setMode(value) {
        switch (value) {
        case "wallpaper":
            if (SessionData.themeModeAutoEnabled)
                SessionData.setThemeModeAutoEnabled(false);
            SettingsData.setMatugenSmartMode(true);
            return;
        case "time":
        case "location":
            if (SettingsData.matugenSmartMode)
                SettingsData.setMatugenSmartMode(false);
            SessionData.setThemeModeAutoMode(value);
            SessionData.setThemeModeAutoEnabled(true);
            return;
        }
        if (SettingsData.matugenSmartMode)
            SettingsData.setMatugenSmartMode(false);
        SessionData.setThemeModeAutoEnabled(false);
    }

    function setDarkSurfaceStyle(value) {
        if (SettingsData.darkSurfaceStyle === value)
            return;
        Theme.screenTransition();
        SettingsData.set("darkSurfaceStyle", value);
    }

    SettingsPage {
        SettingsDeferred {
            SettingsCard {
                tab: "theme"
                tags: ["light", "dark", "mode"]
                settingKey: "themeMode"
                iconName: "dark_mode"

                SettingsToggleRow {
                    readonly property bool transparentSlot: true

                    tab: "theme"
                    tags: ["light", "dark", "mode"]
                    settingKey: "themeScheduleDarkMode"
                    text: I18n.tr("Use Dark mode", "dark mode page, main switch")
                    paintBackground: true
                    rowColor: Theme.primaryContainer
                    titleColor: Theme.onPrimaryContainer
                    paddingH: SettingsMetrics.rowPaddingH + Theme.spacingM
                    minHeight: SettingsMetrics.rowMinHeightTwoLine
                    topRadius: Theme.pillControls ? Theme.fullRadius(width, height) : Theme.cornerRadiusL
                    bottomRadius: topRadius
                    checked: root.darkMode
                    onToggled: toggled => {
                        if (toggled === root.darkMode)
                            return;
                        Theme.screenTransition();
                        Theme.setLightMode(!toggled);
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "theme"
                tags: ["dark", "black", "pure", "amoled", "oled", "surface", "background"]
                title: I18n.tr("Options")
                settingKey: "darkSurfaceStyle"
                iconName: "contrast"

                SettingsRow {
                    tab: "theme"
                    tags: ["dark", "standard", "gray", "grey", "surface"]
                    settingKey: "darkSurfaceStandard"
                    title: I18n.tr("Standard dark", "dark theme style option")
                    subtitle: I18n.tr("Dark gray surfaces", "dark theme style option: standard dark")
                    iconName: root.pureBlack ? "radio_button_unchecked" : "radio_button_checked"
                    iconColor: root.pureBlack ? Theme.surfaceVariantText : Theme.primary
                    clickable: true
                    enabled: root.darkMode
                    Accessible.role: Accessible.RadioButton
                    Accessible.checkable: true
                    Accessible.checked: !root.pureBlack
                    onClicked: root.setDarkSurfaceStyle("standard")
                }

                SettingsRow {
                    tab: "theme"
                    tags: ["dark", "black", "pure", "amoled", "oled", "true black", "surface", "background"]
                    settingKey: "darkSurfaceBlack"
                    title: I18n.tr("Pure black", "dark theme style option")
                    subtitle: I18n.tr("True black backgrounds for AMOLED screens", "dark theme style option: pure black")
                    iconName: root.pureBlack ? "radio_button_checked" : "radio_button_unchecked"
                    iconColor: root.pureBlack ? Theme.primary : Theme.surfaceVariantText
                    clickable: true
                    enabled: root.darkMode
                    Accessible.role: Accessible.RadioButton
                    Accessible.checkable: true
                    Accessible.checked: root.pureBlack
                    onClicked: root.setDarkSurfaceStyle("black")
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "theme"
                tags: ["light", "dark", "mode", "appearance", "automatic", "schedule", "sunrise", "sunset", "matugen", "smart", "wallpaper", "brightness"]
                title: I18n.tr("Schedule", "noun, time based light and dark theme switching mode")
                settingKey: "themeSchedule"

                SettingsButtonGroupRow {
                    tab: "theme"
                    tags: ["automatic", "schedule", "location", "sunrise", "sunset", "wallpaper", "matugen"]
                    settingKey: "themeModeAutoEnabled"
                    text: I18n.tr("Automatic control")
                    model: root.modeLabels
                    currentIndex: Math.max(0, root.modes.indexOf(root.mode))
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        root.setMode(root.modes[index]);
                    }
                }

                SettingsToggleRow {
                    tab: "theme"
                    tags: ["gamma", "night", "share", "schedule"]
                    settingKey: "themeModeShareGammaSettings"
                    text: I18n.tr("Share gamma control settings")
                    description: SessionData.themeModeShareGammaSettings ? I18n.tr("Using shared settings from Gamma Control") : ""
                    checked: SessionData.themeModeShareGammaSettings
                    onToggled: checked => SessionData.setThemeModeShareGammaSettings(checked)
                }

                SettingsTimeRow {
                    dialogHost: root.parentModal?.dialogHostFor(root) ?? null
                    visible: root.ownSchedule && root.mode === "time"
                    is24Hour: SettingsData.use24HourClock
                    startTitle: I18n.tr("Dark mode starts")
                    startHour: SessionData.themeModeStartHour
                    startMinute: SessionData.themeModeStartMinute
                    endTitle: I18n.tr("Light mode starts")
                    endHour: SessionData.themeModeEndHour
                    endMinute: SessionData.themeModeEndMinute
                    onStartChanged: (hour, minute) => {
                        SessionData.setThemeModeStartHour(hour);
                        SessionData.setThemeModeStartMinute(minute);
                    }
                    onEndChanged: (hour, minute) => {
                        SessionData.setThemeModeEndHour(hour);
                        SessionData.setThemeModeEndMinute(minute);
                    }
                }

                SettingsLocationSection {
                    visible: root.ownSchedule && root.mode === "location"
                }

                SettingsRow {
                    iconName: "schedule"
                    title: I18n.tr("Next Transition")
                    subtitle: Format.formatIsoTime(SessionData.themeModeNextTransition)
                    visible: root.scheduled && SessionData.themeModeNextTransition !== ""
                }
            }
        }
    }
}
