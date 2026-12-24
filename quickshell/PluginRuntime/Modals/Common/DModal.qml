pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common

// The shell's DModal as a plugin has it outside of the shell: the same properties, functions
// and signals, over a window of the worker's own that covers the screen. It has none of the
// shell's frame, blur or stacking with the shell's own modals, and shows only for a plugin
// that may put windows on the screen.
Item {
    id: root

    readonly property bool isFloatingWindowSurface: false
    readonly property bool useHyprlandFocusGrab: false
    property string layerNamespace: "dms:modal"
    property Component content: null
    property url contentSource
    property Item directContent: null
    property real modalWidth: 400
    property real modalHeight: 300
    property var targetScreen
    property bool showBackground: true
    property bool showSurface: true
    property real backgroundOpacity: Theme.scrimAlpha
    property string positioning: "center"
    property point customPosition: Qt.point(0, 0)
    property bool closeOnEscapeKey: true
    property bool closeOnBackgroundClick: true
    property string animationType: "scale"
    property int animationDuration: Theme.modalAnimationDuration
    property real animationScaleCollapsed: Theme.popupEnterScale
    property real animationOffset: Theme.spacingL
    property color backgroundColor: Theme.floatingWindowSurface
    property color borderColor: Theme.outlineVariant
    property real borderWidth: 0
    property real cornerRadius: Theme.windowRadius
    property bool enableShadow: true
    property bool shouldBeVisible: false
    property bool shouldHaveFocus: shouldBeVisible
    property bool allowFocusOverride: false
    property bool allowStacking: false
    property bool keepContentLoaded: false
    property bool keepPopoutsOpen: false
    property var customKeyboardFocus: null
    readonly property var transientSurfaceTracker: null
    property bool useOverlayLayer: false
    property bool dragPassthrough: false

    signal opened
    signal dialogClosed
    signal backgroundClicked

    readonly property alias contentLoader: loader
    readonly property alias modalFocusScope: scope
    readonly property var contentWindow: window
    // The worker's own screen of that name: a plugin is handed its screen as plain data.
    readonly property var effectiveScreen: Quickshell.screens.find(screen => screen.name === (targetScreen?.name ?? "")) ?? Quickshell.screens[0] ?? null
    readonly property real screenWidth: window.width
    readonly property real screenHeight: window.height
    readonly property real dpr: window.devicePixelRatio
    readonly property bool isClosing: false
    readonly property real alignedWidth: Math.min(screenWidth, modalWidth)
    readonly property real alignedHeight: Math.min(screenHeight, modalHeight)
    readonly property real alignedX: {
        switch (positioning) {
        case "center":
            return Math.round((screenWidth - alignedWidth) / 2);
        case "top-right":
            return Math.max(Theme.spacingL, screenWidth - alignedWidth - Theme.spacingL);
        case "custom":
            return customPosition.x;
        }
        return 0;
    }
    readonly property real alignedY: {
        switch (positioning) {
        case "center":
            return Math.round((screenHeight - alignedHeight) / 2);
        case "top-right":
            return Theme.barHeight + Theme.spacingXS;
        case "custom":
            return customPosition.y;
        }
        return 0;
    }

    function open() {
        dragPassthrough = false;
        shouldBeVisible = true;
    }

    function close() {
        shouldBeVisible = false;
    }

    function instantClose() {
        shouldBeVisible = false;
    }

    function toggle() {
        dragPassthrough = false;
        shouldBeVisible = !shouldBeVisible;
    }

    onShouldBeVisibleChanged: {
        if (shouldBeVisible)
            opened();
        else
            dialogClosed();
    }

    PanelWindow {
        id: window

        visible: root.shouldBeVisible
        screen: root.effectiveScreen
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: root.layerNamespace
        WlrLayershell.layer: root.useOverlayLayer ? WlrLayer.Overlay : WlrLayer.Top
        WlrLayershell.keyboardFocus: !root.shouldHaveFocus || root.dragPassthrough ? WlrKeyboardFocus.None : (root.customKeyboardFocus ?? WlrKeyboardFocus.Exclusive)

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: root.showBackground ? root.backgroundOpacity : 0
        }

        MouseArea {
            anchors.fill: parent
            enabled: !root.dragPassthrough
            onClicked: {
                root.backgroundClicked();
                if (root.closeOnBackgroundClick)
                    root.close();
            }
        }

        Rectangle {
            x: root.alignedX
            y: root.alignedY
            width: root.alignedWidth
            height: root.alignedHeight
            radius: root.cornerRadius
            color: root.showSurface ? root.backgroundColor : "transparent"
            border.color: root.borderColor
            border.width: root.showSurface ? root.borderWidth : 0

            // A click on the modal is not one next to it.
            MouseArea {
                anchors.fill: parent
            }

            // Escape closes the modal if what is in it did not take the key first.
            FocusScope {
                anchors.fill: parent
                focus: true

                Keys.onEscapePressed: event => {
                    if (root.closeOnEscapeKey && root.shouldHaveFocus) {
                        root.close();
                        event.accepted = true;
                    }
                }

                FocusScope {
                    id: scope

                    objectName: "modalFocusScope"
                    anchors.fill: parent
                    focus: true

                    Loader {
                        id: loader

                        anchors.fill: parent
                        active: root.shouldBeVisible || root.keepContentLoaded
                        sourceComponent: root.content
                        source: root.content ? "" : root.contentSource
                        focus: true
                    }
                }
            }
        }
    }
}
