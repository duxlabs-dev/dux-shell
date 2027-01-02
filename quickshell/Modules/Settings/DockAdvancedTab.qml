import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null

    DockSelectionState {
        id: dock
    }

    // A dock that never hides is already there in the overview, unless fullscreen can hide it
    readonly property string overviewReason: {
        if (!dock.config?.enabled || dock.autoHides)
            return "";
        const onOverlay = dock.config.useOverlayLayer || dock.assignedScreens.some(screen => CompositorService.framePeerSurfacesUseOverlayForScreen(screen));
        if (onOverlay && !dock.config.showOnFullscreen)
            return "";
        return SettingsReason.requires(SettingsReason.path(I18n.tr("General"), I18n.tr("Auto-hide")));
    }

    SettingsPage {
        SettingsDeferred {
            when: dock.hasConfig

            SettingsCard {
                width: parent.width
                iconName: "layers"
                title: I18n.tr("Layers", "noun plural, dock settings card for overlay layer and fullscreen options")
                settingKey: "dockAdvanced"
                tags: ["dock", "advanced", "overlay", "fullscreen", "overview", "exclusive"]

                SettingsToggleRow {
                    settingKey: "dockUseOverlayLayer"
                    tags: ["dock", "fullscreen", "overlay", "layer"]
                    text: I18n.tr("Use overlay layer")
                    disabledReason: dock.offReason
                    visible: !dock.separatelyFramed
                    checked: dock.config?.useOverlayLayer ?? false
                    onToggled: checked => dock.setOption("useOverlayLayer", checked)
                }

                SettingsToggleRow {
                    settingKey: "dockShowOnFullscreen"
                    tags: ["dock", "fullscreen", "overlay", "show", "visibility"]
                    text: I18n.tr("Over fullscreen")
                    description: I18n.tr("Keeps the dock showing over fullscreen windows", "dock over fullscreen toggle description")
                    disabledReason: dock.needsEnabledReason || ((dock.config?.useOverlayLayer ?? false) || dock.separatelyFramed || Quickshell.screens.some(screen => CompositorService.framePeerSurfacesUseOverlayForScreen(screen) && SettingsData.dockConfigsForScreen(screen).some(config => config.id === dock.config?.id)) ? "" : SettingsReason.requires(I18n.tr("Use overlay layer")))
                    checked: dock.config?.showOnFullscreen ?? false
                    onToggled: checked => dock.setOption("showOnFullscreen", checked)
                }

                SettingsToggleRow {
                    settingKey: "dockOpenOnOverview"
                    tags: ["dock", "overview", "niri", "umbriel"]
                    text: I18n.tr("Show on overview")
                    visible: CompositorService.supportsNativeOverview
                    disabledReason: root.overviewReason
                    checked: dock.config?.openOnOverview ?? false
                    onToggled: checked => dock.setOption("openOnOverview", checked)
                }

                SettingsSliderRow {
                    settingKey: "dockExclusiveZone"
                    tags: ["exclusive", "zone", "reserved", "offset"]
                    resetStore: dock
                    resetKeys: ["bottomGap"]
                    text: I18n.tr("Exclusive zone offset")
                    description: I18n.tr("Grows or shrinks the space windows keep clear", "bar and dock exclusive zone offset slider description")
                    visible: !dock.taskbar && dock.paintsOwnSurface
                    disabledReason: dock.needsEnabledReason || (dock.autoHides ? SettingsReason.disabledBy(SettingsReason.path(I18n.tr("General"), dock.config.autoHide ? I18n.tr("Auto-hide") : I18n.tr("Smart auto-hide"))) : "")
                    value: dock.config?.bottomGap ?? 0
                    minimum: -100
                    maximum: 100
                    unit: "px"
                    onSliderValueChanged: value => dock.setOption("bottomGap", value)
                }
            }
        }

        SettingsDeferred {
            when: dock.hasConfig

            SettingsCard {
                width: parent.width
                iconName: "monitor"
                title: I18n.tr("Displays")
                settingKey: "dockAdvancedDisplays"
                tags: ["dock", "isolate", "monitor", "multi-monitor"]

                SettingsToggleRow {
                    settingKey: "dockIsolateDisplays"
                    tags: ["dock", "isolate", "monitor", "multi-monitor"]
                    text: I18n.tr("Isolate displays")
                    disabledReason: dock.appsReason
                    description: I18n.tr("Shows only windows from the dock's own display", "dock isolate displays toggle description")
                    checked: dock.config?.isolateDisplays ?? false
                    onToggled: checked => dock.setOption("isolateDisplays", checked)
                }

                SettingsToggleRow {
                    settingKey: "dockRestoreSpecialWorkspaceOnClick"
                    tags: ["dock", "hyprland", "special", "workspace", "restore"]
                    text: I18n.tr("Restore special workspace")
                    disabledReason: dock.appsReason
                    description: I18n.tr("Clicking a window in a special workspace opens that workspace", "dock restore special workspace toggle description")
                    visible: CompositorService.isHyprland
                    checked: dock.config?.restoreSpecialWorkspaceOnClick ?? false
                    onToggled: checked => dock.setOption("restoreSpecialWorkspaceOnClick", checked)
                }
            }
        }
    }
}
