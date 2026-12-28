import QtQuick
import qs.Common
import qs.DCommon.Widgets

SettingsRow {
    id: root

    property string text: ""
    property string emptyIconName: ""

    body: Column {
        width: parent.width
        spacing: Theme.spacingXS

        DIcon {
            visible: root.emptyIconName !== ""
            name: root.emptyIconName
            size: Theme.iconSizeLarge
            color: Theme.surfaceVariantText
            anchors.horizontalCenter: parent.horizontalCenter
        }

        StyledText {
            width: parent.width
            text: root.text
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }
    }
}
