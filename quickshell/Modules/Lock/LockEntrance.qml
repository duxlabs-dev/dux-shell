pragma ComponentBehavior: Bound

import QtQuick
import qs.Widgets

Item {
    id: root

    required property url picture
    readonly property bool covering: picture.toString() !== ""

    signal finished

    visible: covering

    Image {
        anchors.fill: parent
        source: root.picture
        cache: false
        opacity: fade.cover
    }

    SurfaceFrameGate {
        id: frameGate
        surfaceVisible: root.covering

        // The frame this asks for only renders once the compositor shows the surface, so the fade starts on screen.
        onReadyChanged: {
            if (ready)
                Window.window.update();
        }
    }

    SurfaceFrameGate {
        id: presentGate
        surfaceVisible: frameGate.ready
    }

    LockFade {
        id: fade
        running: presentGate.ready
        onFinished: root.finished()
    }
}
