import QtQuick

MouseArea {
    id: root

    required property Item pill

    x: -pill.leftMargin
    y: -pill.topMargin
    width: pill.width + pill.leftMargin + pill.rightMargin
    height: pill.height + pill.topMargin + pill.bottomMargin
    cursorShape: Qt.PointingHandCursor
    onPressed: mouse => pill.triggerRipple(root, mouse.x, mouse.y)
}
