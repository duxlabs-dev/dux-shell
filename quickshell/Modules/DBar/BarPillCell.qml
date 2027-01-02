import QtQuick
import qs.Common
import qs.DCommon.Widgets

BarPillSurface {
    id: root

    required property MouseArea area
    property color stateColor: Theme.onSurface

    pressed: area.pressed
    color: "transparent"

    StateLayer {
        z: 1
        acceptedButtons: Qt.NoButton
        hoverEnabled: false
        hovered: root.area.containsMouse
        isPressed: root.area.pressed
        stateColor: root.stateColor
        onIsPressedChanged: {
            if (!isPressed) {
                releaseRipple();
                return;
            }
            const point = mapFromItem(root.area, root.area.mouseX, root.area.mouseY);
            pressRipple(point.x, point.y);
        }
    }
}
