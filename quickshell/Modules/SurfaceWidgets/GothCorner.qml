pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell
import qs.Services

Item {
    id: root

    property real radius: 0
    property real radiusX: radius
    property real radiusY: radius
    property color color: "transparent"
    property string corner: "topLeft"
    property bool maskSafe: false
    // Strongest alpha of a shadow painted under the edge.
    property real shadowAlpha: 0
    // That shadow is another shape's and reaches all the way under the edge.
    property bool outerShadow: false

    readonly property real maskCut: maskSafe ? BlurService.maskCut(QsWindow.window) : 0
    readonly property bool masked: BlurService.maskable(maskCut) && color.a > maskCut + 0.03

    readonly property rect discRect: {
        const rx = radiusX;
        const ry = radiusY;
        switch (corner) {
        case "topRight":
            return Qt.rect(0, -ry, rx * 2, ry * 2);
        case "bottomRight":
            return Qt.rect(0, 0, rx * 2, ry * 2);
        case "bottomLeft":
            return Qt.rect(-rx, 0, rx * 2, ry * 2);
        default:
            return Qt.rect(-rx, -ry, rx * 2, ry * 2);
        }
    }
    readonly property string path: {
        const rx = radiusX;
        const ry = radiusY;
        if (rx <= 0 || ry <= 0)
            return "";
        switch (corner) {
        case "topRight":
            return `M 0 0 L 0 ${ry} L ${rx} ${ry} A ${rx} ${ry} 0 0 1 0 0 Z`;
        case "bottomRight":
            return `M 0 ${ry} L 0 0 L ${rx} 0 A ${rx} ${ry} 0 0 0 0 ${ry} Z`;
        case "bottomLeft":
            return `M ${rx} ${ry} L ${rx} 0 L 0 0 A ${rx} ${ry} 0 0 1 ${rx} ${ry} Z`;
        default:
            return `M ${rx} 0 L ${rx} ${ry} L 0 ${ry} A ${rx} ${ry} 0 0 0 ${rx} 0 Z`;
        }
    }

    width: Math.max(0, radiusX)
    height: Math.max(0, radiusY)
    visible: radiusX > 0 && radiusY > 0

    Shape {
        anchors.fill: parent
        visible: !effect.item || (effect.item as ShaderEffect).status === ShaderEffect.Error
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.color
            strokeColor: "transparent"
            strokeWidth: 0

            PathSvg {
                path: root.path
            }
        }
    }

    Loader {
        id: effect

        anchors.fill: parent
        anchors.margins: -1
        active: root.masked
        sourceComponent: MaskSafeEffect {
            fill: root.color
            disc: Qt.vector4d(root.discRect.x + root.radiusX, root.discRect.y + root.radiusY, root.radiusX, root.radiusY)
            cut: root.maskCut
            // A blurred, offset shadow reaches about 0.8 of its peak at the edge.
            shadow: 0.8 * root.shadowAlpha
            outerShadow: root.outerShadow ? 1 : 0
        }
    }
}
