pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets
import "../../Common/IconFolders.js" as IconFolders

Item {
    id: root

    property var parentModal: null
    property var cachedCursorThemes: SettingsData.availableCursorThemes
    property bool pageActive: false
    // Previews build the first time the page is on screen, not while it waits in the page cache.
    property bool previewsBuilt: false
    readonly property string activeCursorTheme: SettingsData.cursorSettings.theme === "System Default" ? SettingsData.systemDefaultCursorTheme : SettingsData.cursorSettings.theme
    // The sizes the selected cursor theme comes in, empty when it scales freely or is unknown.
    readonly property var cursorSizes: themePacks.cursorLibrary[activeCursorTheme]?.sizes ?? []

    onPageActiveChanged: {
        if (!pageActive || previewsBuilt)
            return;
        previewsBuilt = true;
        themePacks.refresh();
    }

    ConfigInclude {
        id: cursorInclude
        includeKind: "cursor"
        onFixed: SettingsData.updateCompositorCursor()
    }

    function setCursorHideTimeout(value) {
        const updated = JSON.parse(JSON.stringify(SettingsData.cursorSettings));
        if (CompositorService.isNiri) {
            updated.niri = updated.niri || {};
            updated.niri.hideAfterInactiveMs = value;
        } else if (CompositorService.isHyprland) {
            updated.hyprland = updated.hyprland || {};
            updated.hyprland.inactiveTimeout = value;
        } else {
            updated.mango = updated.mango || {};
            updated.mango.cursorHideTimeout = value;
        }
        SettingsData.set("cursorSettings", updated);
    }

    function setCursorHideWhenTyping(hide) {
        const updated = JSON.parse(JSON.stringify(SettingsData.cursorSettings));
        if (CompositorService.isNiri) {
            updated.niri = updated.niri || {};
            updated.niri.hideWhenTyping = hide;
        } else {
            updated.hyprland = updated.hyprland || {};
            updated.hyprland.hideOnKeyPress = hide;
        }
        SettingsData.set("cursorSettings", updated);
    }

    function setCursorHideOnTouch(hide) {
        const updated = JSON.parse(JSON.stringify(SettingsData.cursorSettings));
        updated.hyprland = updated.hyprland || {};
        updated.hyprland.hideOnTouch = hide;
        SettingsData.set("cursorSettings", updated);
    }

    function setHyprlandCursorWarp(mode) {
        const updated = JSON.parse(JSON.stringify(SettingsData.cursorSettings));
        updated.hyprland = updated.hyprland || {};
        updated.hyprland.warpOnMonitorChange = mode;
        SettingsData.set("cursorSettings", updated);
    }

    ThemePackManager {
        id: themePacks
        kind: "cursor"
        parentModal: root.parentModal
    }

    SettingsPage {
        SettingsNoteRow {
            visible: !CompositorService.supportsCursorConfig
            text: I18n.tr("This compositor does not take cursor settings from DMS", "cursor settings page note when the compositor has no cursor config support")
        }

        SettingsCard {
            visible: CompositorService.supportsCursorConfig
            tab: "theme"
            tags: ["cursor", "mouse", "pointer", "theme", "size", "hide", "typing", "touch", "timeout"]
            title: I18n.tr("Cursor", "settings card title for mouse cursor theme")

            IncludeSetupBanner {
                include: cursorInclude
            }

            ThemePackPicker {
                tab: "theme"
                tags: ["cursor", "mouse", "pointer", "theme", "install", "remove", "delete", "preview", "archive", "manage"]
                settingKey: "cursorTheme"
                title: I18n.tr("Theme")
                packs: themePacks
                themes: root.cachedCursorThemes || []
                currentValue: SettingsData.cursorSettings.theme
                previewsActive: root.previewsBuilt
                fallbackIcon: "arrow_selector_tool"
                detailOf: name => name === "System Default" ? SettingsData.systemDefaultCursorTheme : ""
                previewsOf: name => themePacks.cursorLibrary[name === "System Default" ? SettingsData.systemDefaultCursorTheme : name]?.cursors ?? []
                removableOf: name => (themePacks.cursorLibrary[name]?.removable ?? false) && name !== root.activeCursorTheme && name !== SettingsData.systemDefaultCursorTheme
                modified: SettingsData.cursorSettings.theme !== SettingsData.specDefault("cursorSettings").theme
                onResetRequested: SettingsData.setCursorTheme(SettingsData.specDefault("cursorSettings").theme)
                onPicked: name => SettingsData.setCursorTheme(name)
            }

            SettingsSliderRow {
                id: cursorSizeRow
                tab: "theme"
                tags: ["cursor", "mouse", "pointer", "size"]
                settingKey: "cursorSize"
                text: I18n.tr("Size")
                description: root.cursorSizes.length > 1 ? I18n.tr("This theme comes in %1 px", "cursor size description, %1 is a list of sizes").arg(root.cursorSizes.join(", ")) : ""
                value: SettingsData.cursorSettings.size
                minimum: 12
                maximum: 128
                unit: "px"
                modified: SettingsData.cursorSettings.size !== SettingsData.specDefault("cursorSettings").size
                onResetRequested: SettingsData.setCursorSize(SettingsData.specDefault("cursorSettings").size)
                // A single step from the buttons or arrow keys goes to the next size the theme has, anything else to the nearest one.
                onSliderValueChanged: newValue => {
                    const current = SettingsData.cursorSettings.size;
                    const single = !dragging && Math.abs(newValue - current) === 1;
                    SettingsData.setCursorSize(single ? IconFolders.stepCursorSize(root.cursorSizes, current, newValue - current) : IconFolders.nearestCursorSize(root.cursorSizes, newValue));
                }
                // The saved size can be the one from before, so the slider is put back on it once the change is done.
                onSliderDragFinished: cursorSizeRow.resync()
            }

            SettingsToggleSliderRow {
                readonly property int timeout: {
                    if (CompositorService.isNiri)
                        return SettingsData.cursorSettings.niri?.hideAfterInactiveMs || 0;
                    if (CompositorService.isHyprland)
                        return SettingsData.cursorSettings.hyprland?.inactiveTimeout || 0;
                    return SettingsData.cursorSettings.mango?.cursorHideTimeout || 0;
                }

                tab: "theme"
                tags: ["cursor", "hide", "timeout", "inactive"]
                settingKey: "cursorHideAfterInactive"
                text: I18n.tr("Cursor auto-hide timeout")
                sliderText: I18n.tr("Hide delay")
                checked: timeout > 0
                value: timeout
                // Timeout 0 means off, so the slider starts above it.
                minimum: CompositorService.isNiri ? 100 : 1
                maximum: CompositorService.isNiri ? 5000 : 10
                unit: CompositorService.isNiri ? "ms" : "s"
                modified: checked
                onResetRequested: root.setCursorHideTimeout(0)
                onToggled: checked => root.setCursorHideTimeout(checked ? (CompositorService.isNiri ? 1000 : 3) : 0)
                onSliderDragFinished: finalValue => root.setCursorHideTimeout(finalValue)
            }

            SettingsToggleRow {
                tab: "theme"
                tags: ["cursor", "hide", "typing", "keyboard"]
                settingKey: "cursorHideWhenTyping"
                text: I18n.tr("Hide cursor when typing")
                visible: CompositorService.isNiri || CompositorService.isHyprland
                modified: checked
                checked: CompositorService.isNiri ? (SettingsData.cursorSettings.niri?.hideWhenTyping || false) : (SettingsData.cursorSettings.hyprland?.hideOnKeyPress || false)
                onResetRequested: root.setCursorHideWhenTyping(false)
                onToggled: checked => root.setCursorHideWhenTyping(checked)
            }

            SettingsToggleRow {
                tab: "theme"
                tags: ["cursor", "hide", "touch"]
                settingKey: "cursorHideOnTouch"
                text: I18n.tr("Hide cursor on touch")
                visible: CompositorService.isHyprland
                modified: checked
                checked: SettingsData.cursorSettings.hyprland?.hideOnTouch || false
                onResetRequested: root.setCursorHideOnTouch(false)
                onToggled: checked => root.setCursorHideOnTouch(checked)
            }

            SettingsDropdownRow {
                readonly property var modes: [-1, 0, 1, 2]
                tab: "theme"
                tags: ["cursor", "warp", "monitor", "display", "focus", "warp_on_monitor_change"]
                settingKey: "cursorWarpOnMonitorChange"
                text: I18n.tr("Warp on display change", "Hyprland cursor option, move the pointer to the last focused window when focus moves to another display")
                visible: CompositorService.isHyprland && HyprlandService.hyprSupports("cursor:warp_on_monitor_change")
                options: [I18n.tr("Same as workspace change", "Hyprland cursor warp option, follow the workspace change warp setting"), I18n.tr("Off"), I18n.tr("On"), I18n.tr("Force", "Hyprland cursor warp option, warp even when cursor warps are disabled")]
                currentValue: options[Math.max(0, modes.indexOf(SettingsData.cursorSettings.hyprland?.warpOnMonitorChange ?? -1))]
                modified: (SettingsData.cursorSettings.hyprland?.warpOnMonitorChange ?? -1) !== -1
                onResetRequested: root.setHyprlandCursorWarp(-1)
                onValueChanged: value => {
                    const index = options.indexOf(value);
                    if (index < 0)
                        return;
                    root.setHyprlandCursorWarp(modes[index]);
                }
            }
        }
    }
}
