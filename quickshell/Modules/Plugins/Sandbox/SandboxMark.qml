import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

// Whose windows these are, drawn by the shell on every window of a plugin's while one of them
// can take the keyboard. A plugin draws what it likes in its windows, a prompt that looks like
// the shell's included. It cannot draw over this, so what is typed there is known to go to a
// plugin.
Item {
    id: root

    // Set by the window's host: whether a window of the worker's can take the keyboard, and
    // whether the top of this one may be off the screen.
    property bool keyboard: false
    property bool atBottom: false
    property string text: ""

    anchors.fill: parent
    visible: keyboard

    Repeater {
        model: root.atBottom ? 2 : 1

        Rectangle {
            required property int index

            anchors.horizontalCenter: parent?.horizontalCenter
            y: index === 0 ? Math.min(Theme.spacingS, Math.max(0, root.height - height)) : root.height - height - Theme.spacingS
            width: Math.min(row.implicitWidth + Theme.spacingM * 2, root.width)
            height: row.implicitHeight + Theme.spacingXS * 2
            radius: height / 2
            color: Theme.surfaceContainerHigh
            border.width: Theme.outlineWidth
            border.color: Theme.outlineMedium

            Row {
                id: row

                anchors.centerIn: parent
                spacing: Theme.spacingXS

                DIcon {
                    id: icon

                    name: "extension"
                    size: Theme.iconSizeSmall
                    color: Theme.surfaceText
                    anchors.verticalCenter: parent.verticalCenter
                }

                StyledText {
                    // The name is cut short and never what comes before it.
                    width: Math.min(implicitWidth, Math.max(0, root.width - icon.width - row.spacing - Theme.spacingM * 2))
                    text: root.text
                    elide: Text.ElideRight
                    wrapMode: Text.NoWrap
                    maximumLineCount: 1
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceText
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }
}
