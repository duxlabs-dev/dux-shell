import QtQuick
import qs.Common
import qs.Modules.Sysmon

Rectangle {
    id: root

    property real fraction: 0
    property color fillColor: Theme.primary
    property bool primary: true
    property bool vertical: false

    radius: Theme.fullRadius(width, height)

    Rectangle {
        // A fill shorter than the track is thick would lose its rounding, so small values show as a dot
        readonly property real minLength: root.fraction > 0 ? Math.min(parent.width, parent.height) : 0

        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: root.vertical ? parent.width : Math.max(minLength, parent.width * root.fraction)
        height: root.vertical ? Math.max(minLength, parent.height * root.fraction) : parent.height
        radius: parent.radius
        color: root.fillColor
        opacity: root.primary ? 1 : MonitorMetrics.secondaryFillOpacity

        MeterBehavior on width {}
        MeterBehavior on height {}
    }
}
