pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.Common
import "../../Common/NotchMenubar.js" as NotchMenubar

Item {
    id: root

    property real radius: 14
    property real bleed: NotchMenubar.CORNER_BLEED
    property color color: Theme.notchSurface

    readonly property real extent: radius > 0 ? radius + bleed : 0

    Shape {
        id: bottomLeftCorner
        visible: root.radius > 0
        x: -root.bleed
        y: root.height - root.radius
        width: root.extent
        height: root.extent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.color
            strokeColor: "transparent"
            strokeWidth: 0

            PathSvg {
                path: NotchMenubar.cornerSvgPath("bottomLeft", root.radius, root.bleed)
            }
        }
    }

    Shape {
        id: bottomRightCorner
        visible: root.radius > 0
        x: root.width - root.radius
        y: root.height - root.radius
        width: root.extent
        height: root.extent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: root.color
            strokeColor: "transparent"
            strokeWidth: 0

            PathSvg {
                path: NotchMenubar.cornerSvgPath("bottomRight", root.radius, root.bleed)
            }
        }
    }
}
