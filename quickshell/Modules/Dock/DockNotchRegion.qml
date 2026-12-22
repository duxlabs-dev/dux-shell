pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

Region {
    id: root

    property string edge: "bottom"
    property rect bodyRect
    property real bodyRadius: 0
    property real joinRadius: 0

    readonly property bool shown: bodyRect.width > 0 && bodyRect.height > 0
    readonly property bool vertical: edge === "left" || edge === "right"
    readonly property bool farEdge: edge === "bottom" || edge === "right"
    readonly property int alongStart: Math.ceil(vertical ? bodyRect.y : bodyRect.x)
    readonly property int alongEnd: Math.floor(vertical ? bodyRect.y + bodyRect.height : bodyRect.x + bodyRect.width)
    readonly property int edgeCross: Math.round(vertical ? bodyRect.x + (farEdge ? bodyRect.width : 0) : bodyRect.y + (farEdge ? bodyRect.height : 0))
    readonly property int squareDepth: shown ? Math.ceil(Math.min(bodyRadius, bodyRect.width / 2, bodyRect.height / 2)) : 0
    readonly property int joinSize: shown ? Math.floor(joinRadius) : 0
    readonly property int squareCross: farEdge ? edgeCross - squareDepth : edgeCross
    readonly property int joinCross: farEdge ? edgeCross - joinSize : edgeCross
    readonly property int discCross: farEdge ? edgeCross - joinSize * 2 : edgeCross

    x: vertical ? squareCross : alongStart
    y: vertical ? alongStart : squareCross
    width: vertical ? squareDepth : Math.max(0, alongEnd - alongStart)
    height: vertical ? Math.max(0, alongEnd - alongStart) : squareDepth

    // Each join overlaps the body by a pixel so its inward rounding leaves no unblurred seam.
    Region {
        x: root.vertical ? root.joinCross : root.alongStart - root.joinSize
        y: root.vertical ? root.alongStart - root.joinSize : root.joinCross
        width: root.vertical ? root.joinSize : root.joinSize + 1
        height: root.vertical ? root.joinSize + 1 : root.joinSize

        Region {
            intersection: Intersection.Subtract
            shape: RegionShape.Ellipse
            x: root.vertical ? root.discCross : root.alongStart - root.joinSize * 2
            y: root.vertical ? root.alongStart - root.joinSize * 2 : root.discCross
            width: root.joinSize * 2
            height: root.joinSize * 2
        }
    }

    Region {
        x: root.vertical ? root.joinCross : root.alongEnd - 1
        y: root.vertical ? root.alongEnd - 1 : root.joinCross
        width: root.vertical ? root.joinSize : root.joinSize + 1
        height: root.vertical ? root.joinSize + 1 : root.joinSize

        Region {
            intersection: Intersection.Subtract
            shape: RegionShape.Ellipse
            x: root.vertical ? root.discCross : root.alongEnd
            y: root.vertical ? root.alongEnd : root.discCross
            width: root.joinSize * 2
            height: root.joinSize * 2
        }
    }
}
