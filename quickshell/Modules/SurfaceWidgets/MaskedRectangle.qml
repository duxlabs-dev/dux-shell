pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Services

// A Rectangle whose antialiased edge can stay clear of the cut-off of Hyprland's blur mask.
Item {
    id: root

    component Border: QtObject {
        property real width: 0
        property color color: "transparent"
    }

    property color color: "white"
    readonly property Border border: Border {}
    property real radius: 0
    property real topLeftRadius: radius
    property real topRightRadius: radius
    property real bottomLeftRadius: radius
    property real bottomRightRadius: radius
    property bool maskSafe: false
    // Strongest alpha of a shadow painted under the edge.
    property real shadowAlpha: 0
    property int layers: 1

    readonly property real maskCut: maskSafe ? BlurService.maskCut(QsWindow.window) : 0
    readonly property real paintedAlpha: 1 - Math.pow(1 - Math.max(color.a, border.width > 0 ? border.color.a : 0), layers)
    readonly property bool masked: BlurService.maskable(maskCut) && paintedAlpha > maskCut + 0.03

    Rectangle {
        anchors.fill: parent
        visible: !effect.item || (effect.item as ShaderEffect).status === ShaderEffect.Error
        color: root.color
        border.width: root.border.width
        border.color: root.border.color
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
    }

    Loader {
        id: effect

        anchors.fill: parent
        anchors.margins: -1
        active: root.masked
        visible: root.width > 0 && root.height > 0
        sourceComponent: MaskSafeEffect {
            fill: root.color
            stroke: root.border.color
            borderWidth: root.border.width
            cornerRadius: Qt.vector4d(root.topLeftRadius, root.topRightRadius, root.bottomRightRadius, root.bottomLeftRadius)
            cut: root.maskCut
            // A blurred, offset shadow reaches about 0.8 of its peak at the edge.
            shadow: 0.8 * root.shadowAlpha
            layers: root.layers
        }
    }
}
