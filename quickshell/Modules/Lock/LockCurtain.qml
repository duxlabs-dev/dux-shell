pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Widgets

PanelWindow {
    id: root

    required property url frameSource
    required property color fill
    required property bool lifted
    readonly property bool presented: frameGate.ready

    // The frame this asks for only renders once the compositor shows the surface, so the fade starts on screen.
    onLiftedChanged: {
        if (lifted)
            frame.Window.window.update();
    }

    color: "transparent"
    mask: Region {}

    WlrLayershell.namespace: "dms:lock-curtain"
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.exclusiveZone: -1
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    Item {
        anchors.fill: parent
        opacity: liftGate.ready ? 0 : 1

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveSlowEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
            }
        }

        Rectangle {
            anchors.fill: parent
            color: root.fill
        }

        Image {
            id: frame
            anchors.fill: parent
            source: root.frameSource
            cache: false
        }

        SurfaceFrameGate {
            id: frameGate
            surfaceVisible: frame.status === Image.Ready
        }

        SurfaceFrameGate {
            id: liftGate
            surfaceVisible: root.lifted
        }
    }
}
