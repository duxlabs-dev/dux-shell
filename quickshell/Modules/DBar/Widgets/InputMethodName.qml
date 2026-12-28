import QtQuick
import qs.Common
import qs.Modules.Plugins
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets

BasePill {
    id: root

    property var widgetData: null
    readonly property bool showName: SettingsData.widgetOption("input_method_name", widgetData, "inputMethodNameShowName")
    readonly property bool shortMode: SettingsData.widgetOption("input_method_name", widgetData, "inputMethodNameShortMode")
    readonly property bool showIcon: SettingsData.widgetOption("input_method_name", widgetData, "inputMethodNameShowIcon")
    readonly property string label: shortMode ? Fcitx5Service.currentIMShort : Fcitx5Service.currentIMLabel

    readonly property real iconSize: Theme.barIconSize(barThickness, undefined, barConfig?.maximizeWidgetIcons, barConfig?.iconScale)
    readonly property string iconSource: TrayMenuManager.iconSourceFor(Fcitx5Service.fcitxItem)

    visible: Fcitx5Service.available && Fcitx5Service.configurable

    Component.onCompleted: Fcitx5Service.consumers++
    Component.onDestruction: Fcitx5Service.consumers--

    content: Component {
        Item {
            implicitWidth: root.isVerticalOrientation ? root.contentThickness : contentRow.implicitWidth
            implicitHeight: root.isVerticalOrientation ? contentColumn.implicitHeight : root.contentThickness

            Column {
                id: contentColumn
                visible: root.isVerticalOrientation
                anchors.centerIn: parent
                spacing: 1

                TrayItemIcon {
                    width: root.iconSize
                    height: root.iconSize
                    iconSize: root.iconSize
                    trayItem: Fcitx5Service.fcitxItem
                    source: root.iconSource
                    iconColor: root.contentColor
                    visible: root.showIcon
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                StyledText {
                    text: root.label
                    font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
                    color: root.contentColor
                    visible: root.showName
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }

            Row {
                id: contentRow
                visible: !root.isVerticalOrientation
                anchors.centerIn: parent
                spacing: Theme.spacingS

                TrayItemIcon {
                    width: root.iconSize
                    height: root.iconSize
                    iconSize: root.iconSize
                    trayItem: Fcitx5Service.fcitxItem
                    source: root.iconSource
                    iconColor: root.contentColor
                    visible: root.showIcon
                    anchors.verticalCenter: parent.verticalCenter
                }

                StyledText {
                    text: root.label
                    font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
                    color: root.contentColor
                    visible: root.showName
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }
}
