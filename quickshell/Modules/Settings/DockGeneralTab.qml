import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/settings/DockConfig.js" as DockConfig

Item {
    id: root

    property var parentModal: null

    DockSelectionState {
        id: dock
    }

    // A filling spacer takes all free space, so there is nothing left to align
    readonly property string alignmentReason: (dock.config?.widgets ?? []).some(DockConfig.isFillSpacer) ? SettingsReason.disabledBy(SettingsReason.path(I18n.tr("Apps & widgets"), I18n.tr("Fill", "dock spacer option: take up all free space in the taskbar"))) : ""

    readonly property string arrangeReason: {
        if (!dock.hasConfig || dock.needsEnabledReason)
            return dock.needsEnabledReason;
        if (dock.drawn)
            return "";
        if (dock.currentEdgeBlockedBy)
            return SettingsReason.disabledBy(dock.currentEdgeBlockedBy);
        return SettingsReason.requires(I18n.tr("Displays"));
    }

    SettingsPage {
        SettingsDeferred {
            when: dock.hasConfig

            SettingsCard {
                width: parent.width
                iconName: "display_settings"
                title: I18n.tr("Displays")
                settingKey: "dockDisplays"
                tags: ["dock", "display", "monitor", "screen"]

                SettingsDisplayPicker {
                    displayPreferences: dock.screenPreferences
                    emptyMeansAll: false
                    disabledReason: dock.offReason
                    preferencesHandler: preferences => dock.setOption("screenPreferences", preferences)
                    showLastDisplay: true
                    showOnLastDisplay: dock.config?.showOnLastDisplay ?? true
                    onLastDisplayToggled: checked => dock.setOption("showOnLastDisplay", checked)
                }
            }
        }

        SettingsDeferred {
            when: dock.hasConfig

            SettingsCard {
                width: parent.width
                iconName: "view_compact"
                title: I18n.tr("Layout")
                settingKey: "dockLayout"
                tags: ["dock", "layout", "compact", "taskbar", "alignment"]

                SettingsButtonGroupRow {
                    resetStore: dock
                    resetKeys: ["mode"]
                    disabledReason: dock.offReason
                    text: I18n.tr("Style")
                    model: [I18n.tr("Compact", "adjective, dock style option, also notification compact mode toggle"), I18n.tr("Taskbar", "dock style option, alternative to compact")]
                    currentIndex: dock.config?.mode === "taskbar" ? 1 : 0
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        dock.setOption("mode", index === 1 ? "taskbar" : "compact");
                    }
                }

                SettingsButtonGroupRow {
                    resetStore: dock
                    resetKeys: ["taskbarAlign"]
                    readonly property var alignments: ["start", "center", "end"]

                    text: I18n.tr("Alignment", "row label, where taskbar dock items align")
                    visible: dock.taskbar
                    disabledReason: dock.offReason || root.alignmentReason
                    model: dock.isVertical ? [I18n.tr("Top"), I18n.tr("Center", "noun, taskbar dock alignment option between start and end"), I18n.tr("Bottom")] : [I18n.tr("Left"), I18n.tr("Center"), I18n.tr("Right")]
                    currentIndex: Math.max(0, alignments.indexOf(dock.config?.taskbarAlign ?? "center"))
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        dock.setOption("taskbarAlign", alignments[index]);
                    }
                }
            }
        }

        SettingsDeferred {
            when: dock.hasConfig

            SettingsCard {
                width: parent.width
                iconName: "visibility_off"
                title: I18n.tr("Visibility")
                settingKey: "dockAutoHideCard"
                tags: ["dock", "autohide", "hide", "hover"]

                SettingsToggleRow {
                    settingKey: "dockAutoHide"
                    tags: ["dock", "autohide", "hide", "hover"]
                    text: I18n.tr("Auto-hide")
                    disabledReason: dock.needsEnabledReason
                    checked: dock.config?.autoHide ?? false
                    onToggled: checked => {
                        if (checked && dock.config.smartAutoHide)
                            dock.setOption("smartAutoHide", false);
                        dock.setOption("autoHide", checked);
                    }
                }

                SettingsToggleRow {
                    settingKey: "dockSmartAutoHide"
                    tags: ["dock", "smart", "autohide", "windows", "overlap", "intelligent", "floating"]
                    text: I18n.tr("Smart auto-hide")
                    disabledReason: dock.needsEnabledReason
                    description: I18n.tr("Hides only while a window overlaps the dock", "dock smart auto-hide toggle description")
                    visible: CompositorService.supportsSmartDock
                    checked: dock.config?.smartAutoHide ?? false
                    onToggled: checked => {
                        if (checked && dock.config.autoHide)
                            dock.setOption("autoHide", false);
                        dock.setOption("smartAutoHide", checked);
                    }
                }
            }
        }

        SettingsDeferred {
            when: dock.hasConfig

            SettingsCard {
                width: parent.width
                iconName: "mouse"
                title: I18n.tr("Mouse behavior", "dock mouse settings card title")
                settingKey: "dockMouseBehavior"
                tags: ["dock", "mouse", "middle-click", "close", "launch", "instance"]

                SettingsButtonGroupRow {
                    settingKey: "dockMiddleClickAction"
                    tags: ["dock", "middle-click", "close", "launch", "instance"]
                    resetStore: dock
                    resetKeys: ["middleClickAction"]
                    text: I18n.tr("Middle-click action", "dock middle-click behavior setting")
                    disabledReason: dock.appsReason
                    values: ["close", "launch"]
                    model: [I18n.tr("Close Window", "dock middle-click action option"), I18n.tr("Launch new instance", "dock middle-click action option")]
                    value: dock.config?.middleClickAction ?? "close"
                    fallbackValue: "close"
                    onValueSelected: value => dock.setOption("middleClickAction", value)
                }
            }
        }

        SettingsDeferred {
            when: dock.hasConfig

            SettingsCard {
                width: parent.width
                iconName: "edit"
                title: I18n.tr("Edit mode")
                settingKey: "dockEditMode"
                tags: ["dock", "edit", "widgets", "right-click", "arrange"]

                SettingsRow {
                    title: I18n.tr("Arrange dock items", "dock settings row title for entering dock edit mode")
                    subtitle: root.arrangeReason || I18n.tr("Enter edit mode on the dock to rearrange or remove items", "dock settings row description for the edit mode button")
                    enabled: root.arrangeReason === ""
                    clickable: true
                    onClicked: BarWidgetService.dockEditRequested(dock.selectedDockId)

                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "edit"
                        size: Theme.iconSize
                        color: Theme.surfaceVariantText
                        opacity: enabled ? 1 : SettingsMetrics.disabledOpacity
                    }
                }

                SettingsToggleRow {
                    settingKey: "dockShowEditWidgetsInContextMenu"
                    resetStore: dock
                    resetKeys: ["showEditWidgetsInContextMenu"]
                    tags: ["dock", "edit", "widgets", "context", "menu"]
                    text: I18n.tr("Show Edit widgets in app context menu", "dock setting to show or hide the Edit widgets action in an app's context menu")
                    disabledReason: dock.appsReason
                    checked: dock.config?.showEditWidgetsInContextMenu ?? true
                    onToggled: checked => dock.setOption("showEditWidgetsInContextMenu", checked)
                }

                SettingsToggleRow {
                    settingKey: "dockEditOnRightClick"
                    tags: ["dock", "edit", "right-click", "context"]
                    text: I18n.tr("Right-click empty space to edit")
                    disabledReason: dock.offReason
                    checked: dock.config?.editOnRightClick ?? false
                    onToggled: checked => dock.setOption("editOnRightClick", checked)
                }
            }
        }
    }
}
