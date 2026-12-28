import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

DCard {
    id: action

    property string iconName: ""
    property string text: ""
    property real labelSize: Theme.fontSizeSmall
    property real iconSize: Theme.iconSize
    property color iconColor: Theme.primary
    signal activated

    clickable: true
    pad: Theme.spacingS
    color: SettingsMetrics.controlColor
    border.width: 0
    Accessible.name: text
    onClicked: activated()

    Column {
        anchors.centerIn: parent
        width: parent.width
        spacing: Theme.spacingXS

        DIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: action.iconName
            size: action.iconSize
            color: action.iconColor
        }

        StyledText {
            width: parent.width
            text: action.text
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: Theme.surfaceText
            font.pixelSize: action.labelSize
            font.weight: Theme.fontWeightMedium
        }
    }
}
