pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window
import qs.Common
import qs.Modules.Plugins

// The real lock widgets scaled down, inert in demo mode rather than disabled, which would grey them out.
Item {
    id: root

    required property var screen
    property bool active: true
    property real scrimAlpha: Theme.lockScreenScrimAlpha
    property var widgetTypes: []

    readonly property real screenWidth: screen?.width ?? 1
    readonly property real screenHeight: screen?.height ?? 1
    readonly property real focusX: (layerLoader.item?.shownCenterX ?? screenWidth / 2) * width / screenWidth

    Rectangle {
        anchors.fill: parent
        color: Theme.screenOffColor
        opacity: root.scrimAlpha
    }

    Loader {
        id: layerLoader
        active: root.active && root.screen !== null && root.width > 0

        sourceComponent: Item {
            id: host

            readonly property bool demoMode: true
            readonly property bool greeterPreview: false
            readonly property var pam: null
            readonly property bool unlocking: false
            readonly property string pamState: ""
            readonly property string passwordBuffer: ""
            readonly property bool inputRevealed: false
            property Item authWidget: null
            readonly property real shownCenterX: editLayer.shownCenterX

            signal authFailed

            function contentColor(mode, custom) {
                switch (mode) {
                case "primary":
                    return Theme.primary;
                case "secondary":
                    return Theme.secondary;
                case "custom":
                    return custom;
                }
                return Theme.lockScreenContentColor;
            }

            function setInputRevealed(revealed) {
            }

            function passwordEdited(text) {
            }

            function showPowerMenu() {
            }

            width: root.screenWidth
            height: root.screenHeight
            scale: root.width / root.screenWidth
            transformOrigin: Item.TopLeft

            // Render into a thumbnail-sized texture instead of a screen-sized one.
            layer.enabled: true
            layer.smooth: true
            layer.textureSize: Qt.size(Math.ceil(root.width * Screen.devicePixelRatio), Math.ceil(root.height * Screen.devicePixelRatio))

            WidgetEditLayer {
                id: editLayer
                anchors.fill: parent
                focus: false
                screenName: root.screen.name
                lockScreen: true
                lockHost: host
                preview: true
                shownTypes: root.widgetTypes
            }
        }
    }
}
