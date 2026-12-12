import QtQuick
import qs.Common
import qs.DCommon.Widgets

StyledRect {
    id: root

    property string iconName: "warning"
    property string title: ""
    property string text: ""
    property string actionText: ""
    property bool actionEnabled: true

    readonly property real tintAlpha: 0.15
    readonly property real borderAlpha: 0.3

    signal actionClicked

    width: parent.width
    height: content.implicitHeight + Theme.spacingL * 2
    radius: Theme.cornerRadius
    color: Theme.withAlpha(Theme.primary, tintAlpha)
    border.color: Theme.withAlpha(Theme.primary, borderAlpha)
    border.width: Theme.outlineWidth

    Accessible.role: Accessible.StaticText
    Accessible.name: title !== "" ? title : text
    Accessible.description: title !== "" ? text : ""

    Row {
        id: content
        anchors.fill: parent
        anchors.margins: Theme.spacingL
        spacing: Theme.spacingM

        DIcon {
            name: root.iconName
            size: Theme.iconSize
            color: Theme.primary
            anchors.verticalCenter: parent.verticalCenter
        }

        Column {
            width: parent.width - Theme.iconSize - (root.actionText !== "" ? actionButton.width + Theme.spacingM : 0) - Theme.spacingM
            spacing: Theme.spacingXS
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                visible: root.title !== ""
                text: root.title
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Theme.fontWeightMedium
                color: Theme.primary
                width: parent.width
                horizontalAlignment: Text.AlignLeft
            }

            StyledText {
                text: root.text
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
                width: parent.width
                horizontalAlignment: Text.AlignLeft
            }
        }

        DButton {
            id: actionButton
            visible: root.actionText !== ""
            text: root.actionText
            enabled: root.actionEnabled
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.actionClicked()
        }
    }
}
