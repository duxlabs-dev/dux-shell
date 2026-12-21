pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root

    signal captured(var grab)

    color: "transparent"
    mask: Region {}

    WlrLayershell.namespace: "dms:lock-capture"
    WlrLayershell.layer: WlrLayershell.Overlay
    WlrLayershell.exclusiveZone: -1
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
        left: true
        right: true
        top: true
        bottom: true
    }

    ScreencopyView {
        anchors.fill: parent
        captureSource: root.screen
        live: false
        paintCursor: false

        onHasContentChanged: {
            if (hasContent)
                grabToImage(grab => root.captured(grab), Qt.size(width, height));
        }
    }
}
