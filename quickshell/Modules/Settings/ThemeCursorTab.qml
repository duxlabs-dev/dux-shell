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
    readonly property string activeCursorTheme: SettingsData.cursorSettings.theme === "System Default" ? SettingsData.systemDefaultCursorTheme : SettingsData.cursorSettings.theme
    readonly property var cursorSizes: themePacks.cursorLibrary[activeCursorTheme]?.sizes ?? []

    Component.onCompleted: themePacks.refresh()

    ConfigInclude {
        id: cursorInclude
        includeKind: "cursor"
        onFixed: {
            SettingsData.updateCompositorCursor();
            UmbrielService.refreshShadowState();
        }
    }

    onVisibleChanged: {
        if (visible && CompositorService.isUmbriel)
            cursorInclude.check();
    }

    function setCursorHideTimeout(value) {
        const updated = JSON.parse(JSON.stringify(SettingsData.cursorSettings));
        if (CompositorService.isNiri) {
            updated.niri = updated.niri || {};
            updated.niri.hideAfterInactiveMs = value;
        } else if (CompositorService.isHyprland) {
            updated.hyprland = updated.hyprland || {};
            updated.hyprland.inactiveTimeout = value;
        } else if (CompositorService.isUmbriel) {
            updated.umbriel = updated.umbriel || {};
            updated.umbriel.hideTimeoutMs = value;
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
        } else if (CompositorService.isUmbriel) {
            updated.umbriel = updated.umbriel || {};
            updated.umbriel.hideWhenTyping = hide;
        } else {
            updated.hyprland = updated.hyprland || {};
            updated.hyprland.hideOnKeyPress = hide;
        }
        SettingsData.set("cursorSettings", updated);
    }

    function setCursorHideOnTouch(hide) {
        const updated = JSON.parse(JSON.stringify(SettingsData.cursorSettings));
        if (CompositorService.isUmbriel) {
            updated.umbriel = updated.umbriel || {};
            updated.umbriel.hideOnTouch = hide;
        } else {
            updated.hyprland = updated.hyprland || {};
            updated.hyprland.hideOnTouch = hide;
        }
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
        loading: !themePacks.loaded

        SettingsNoteRow {
            visible: !CompositorService.supportsCursorConfig
            text: I18n.tr("Unavailable", "cursor settings page note when the compositor has no cursor config support")
        }

        IncludeSetupBanner {
            include: cursorInclude
            visibleCondition: CompositorService.supportsCursorConfig
        }

        SettingsCard {
            visible: CompositorService.supportsCursorConfig
            tab: "theme"
            tags: ["cursor", "mouse", "pointer", "theme", "size", "hide", "typing", "touch", "timeout"]
            title: I18n.tr("Cursor", "settings card title for mouse cursor theme")

            SettingsNoteRow {
                visible: CompositorService.isUmbriel && UmbrielService.cursorShadowed.length > 0
                text: I18n.tr("Your config.toml overrides DMS cursor settings: %1", "warning listing keys from Umbriel's config.toml that override DMS-generated cursor settings").arg(UmbrielService.cursorShadowed.join(", "))
            }

            ThemePackPicker {
                tab: "theme"
                tags: ["cursor", "mouse", "pointer", "theme", "install", "remove", "delete", "preview", "archive", "manage"]
                settingKey: "cursorTheme"
                title: I18n.tr("Theme")
                packs: themePacks
                themes: root.cachedCursorThemes || []
                currentValue: SettingsData.cursorSettings.theme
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
                    if (CompositorService.isUmbriel)
                        return SettingsData.cursorSettings.umbriel?.hideTimeoutMs || 0;
                    return SettingsData.cursorSettings.mango?.cursorHideTimeout || 0;
                }
                readonly property bool milliseconds: CompositorService.isNiri || CompositorService.isUmbriel
                readonly property int enabledTimeout: milliseconds ? 1000 : 3

                tab: "theme"
                tags: ["cursor", "hide", "timeout", "inactive"]
                settingKey: "cursorHideAfterInactive"
                text: I18n.tr("Cursor auto-hide timeout")
                sliderText: I18n.tr("Hide delay")
                checked: timeout > 0
                value: timeout
                // Timeout 0 means off, so the slider starts above it.
                minimum: milliseconds ? 100 : 1
                maximum: milliseconds ? 5000 : 10
                unit: milliseconds ? "ms" : "s"
                modified: checked
                onResetRequested: root.setCursorHideTimeout(0)
                onToggled: checked => root.setCursorHideTimeout(checked ? enabledTimeout : 0)
                onSliderDragFinished: finalValue => root.setCursorHideTimeout(finalValue)
            }

            SettingsToggleRow {
                tab: "theme"
                tags: ["cursor", "hide", "typing", "keyboard"]
                settingKey: "cursorHideWhenTyping"
                text: I18n.tr("Hide cursor when typing")
                visible: CompositorService.isNiri || CompositorService.isHyprland || CompositorService.isUmbriel
                modified: checked
                checked: {
                    if (CompositorService.isNiri)
                        return SettingsData.cursorSettings.niri?.hideWhenTyping || false;
                    if (CompositorService.isUmbriel)
                        return SettingsData.cursorSettings.umbriel?.hideWhenTyping || false;
                    return SettingsData.cursorSettings.hyprland?.hideOnKeyPress || false;
                }
                onResetRequested: root.setCursorHideWhenTyping(false)
                onToggled: checked => root.setCursorHideWhenTyping(checked)
            }

            SettingsToggleRow {
                tab: "theme"
                tags: ["cursor", "hide", "touch"]
                settingKey: "cursorHideOnTouch"
                text: I18n.tr("Hide cursor on touch")
                visible: CompositorService.isHyprland || CompositorService.isUmbriel
                modified: CompositorService.isUmbriel ? !checked : checked
                checked: CompositorService.isUmbriel ? (SettingsData.cursorSettings.umbriel?.hideOnTouch !== false) : (SettingsData.cursorSettings.hyprland?.hideOnTouch || false)
                onResetRequested: root.setCursorHideOnTouch(CompositorService.isUmbriel)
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
