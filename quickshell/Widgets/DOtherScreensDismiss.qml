pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common

// An open popout or modal only sees clicks on its own screen.
// While active, this maps an invisible click catcher on every other screen.
Variants {
    id: root

    property bool active: false
    property var hostScreen: null
    property int layer: WlrLayer.Top

    readonly property var windows: instances

    signal backgroundClicked

    model: root.active && root.hostScreen && !PopoutManager.screenshotActive ? ShellLayout.realScreens.filter(screen => screen.name !== root.hostScreen.name) : []

    // Bars (auto-hide ones included) and the dock stay clickable so they can switch or reveal.
    function edgeInset(screen, side) {
        const band = ShellLayout.forScreen(screen)?.edges[side];
        return Math.max(band?.occupancy ?? 0, band?.reservation ?? 0) + SettingsData.dockConfiguredReservationForEdge(screen, side);
    }

    PanelWindow {
        id: catcher

        required property var modelData

        screen: modelData
        color: "transparent"
        inputOnly: true
        exclusiveZone: -1
        WlrLayershell.namespace: "dms:dismiss-other-screens"
        WlrLayershell.layer: root.layer
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            left: true
            top: true
            right: true
            bottom: true
        }

        mask: Region {
            x: root.edgeInset(catcher.screen, "left")
            y: root.edgeInset(catcher.screen, "top")
            width: Math.max(0, catcher.width - x - root.edgeInset(catcher.screen, "right"))
            height: Math.max(0, catcher.height - y - root.edgeInset(catcher.screen, "bottom"))
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.backgroundClicked()
        }
    }
}
