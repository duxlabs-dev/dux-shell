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
            implicitWidth: root.isVerticalOrientation ? root.contentThickness : contentGrid.implicitWidth
            implicitHeight: root.isVerticalOrientation ? contentGrid.implicitHeight : root.contentThickness

            Grid {
                id: contentGrid
                anchors.centerIn: parent
                columns: root.isVerticalOrientation ? 1 : 2
                spacing: root.isVerticalOrientation ? 1 : Theme.spacingS
                horizontalItemAlignment: Grid.AlignHCenter
                verticalItemAlignment: Grid.AlignVCenter

                TrayItemIcon {
                    width: root.iconSize
                    height: root.iconSize
                    iconSize: root.iconSize
                    trayItem: Fcitx5Service.fcitxItem
                    source: root.iconSource
                    visible: root.showIcon
                }

                StyledText {
                    text: root.label
                    visible: root.showName
                    font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
                    color: root.contentColor
                }
            }
        }
    }
}
