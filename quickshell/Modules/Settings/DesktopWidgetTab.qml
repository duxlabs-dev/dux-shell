pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import qs.Modules.Settings.DesktopWidgetSettings as DWS

Item {
    id: root

    property var parentModal: null

    readonly property string instanceId: SettingsUiState.selectedDesktopWidgetId
    readonly property string listKey: SettingsData.widgetInstanceListKey(instanceId)
    readonly property bool lockScreenInstance: listKey !== "desktopWidgetInstances"
    readonly property bool greeterInstance: listKey === "greeterWidgetInstances"
    readonly property var instanceData: SettingsData.getDesktopWidgetInstance(instanceId)
    readonly property string widgetType: instanceData?.widgetType ?? ""
    readonly property var widgetDef: DesktopWidgetRegistry.getWidget(widgetType)
    readonly property string widgetName: instanceData?.name || widgetDef?.name || widgetType
    readonly property bool fixed: widgetType === "lockAuth"
    readonly property string overlayCommand: "dms ipc call desktopWidget toggleOverlay " + instanceId
    readonly property var groupOptions: [
        {
            "value": "",
            "label": I18n.tr("None")
        }
    ].concat((SettingsData.desktopWidgetGroups || []).map(group => ({
                "value": group.id,
                "label": group.name
            })))

    onWidgetNameChanged: SettingsUiState.selectedWidgetTitle = widgetName

    SettingsPage {
        visible: root.instanceData !== null

        SettingsDeferred {
            SettingsCard {
                SettingsRow {
                    visible: root.fixed
                    iconName: root.widgetDef?.icon ?? "widgets"
                    title: root.widgetDef?.name ?? root.widgetType
                }

                SettingsToggleRow {
                    visible: !root.fixed
                    iconName: root.widgetDef?.icon ?? "widgets"
                    text: root.widgetDef?.name ?? root.widgetType
                    description: root.widgetDef?.description ?? ""
                    checked: root.instanceData?.enabled ?? true
                    onToggled: checked => SettingsData.updateDesktopWidgetInstance(root.instanceId, {
                            "enabled": checked
                        })
                }

                SettingsTextFieldRow {
                    leftIconName: "badge"
                    text: I18n.tr("Name")
                    value: root.widgetName
                    onEditingFinished: value => SettingsData.updateDesktopWidgetInstance(root.instanceId, {
                            "name": value
                        })
                }

                SettingsDropdownRow {
                    visible: root.groupOptions.length > 1
                    text: I18n.tr("Group", "noun, dropdown label for a desktop widget group")
                    options: root.groupOptions.map(group => group.label)
                    currentValue: root.groupOptions.find(group => group.value === (root.instanceData?.group ?? ""))?.label ?? I18n.tr("None")
                    onValueChanged: value => SettingsData.updateDesktopWidgetInstance(root.instanceId, {
                            "group": root.groupOptions.find(group => group.label === value)?.value || null
                        })
                }
            }
        }

        DWS.DesktopWidgetTypeSettings {
            width: parent.width
            instanceId: root.instanceId
            instanceData: root.instanceData
            widgetDef: root.widgetDef
            parentModal: root.parentModal
        }

        SettingsDeferred {
            when: !root.lockScreenInstance

            SettingsCard {
                title: I18n.tr("Command")

                SettingsRow {
                    body: Row {
                        width: parent.width
                        spacing: Theme.spacingS

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - copyButton.width - parent.spacing
                            text: root.overlayCommand
                            font.pixelSize: Theme.fontSizeSmall
                            font.family: Theme.monoFontFamily
                            color: Theme.surfaceVariantText
                            elide: Text.ElideMiddle
                        }

                        DActionButton {
                            id: copyButton
                            anchors.verticalCenter: parent.verticalCenter
                            iconName: "content_copy"
                            Accessible.name: I18n.tr("Copy")
                            onClicked: {
                                Quickshell.execDetached(["dms", "cl", "copy", root.overlayCommand]);
                                ToastService.showInfo(I18n.tr("Copied to clipboard"));
                            }
                        }
                    }
                }
            }
        }
    }
}
