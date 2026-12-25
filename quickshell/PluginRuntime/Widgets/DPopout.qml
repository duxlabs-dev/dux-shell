pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common

// The shell's DPopout as a plugin has it outside of the shell: a surface next to where a bar's
// widget is, in a window of the worker's own over the whole screen. It opens and closes
// at once: what joins it to the bar and moves it there is the shell's.
Item {
    id: root

    property string layerNamespace: "dms:popout"
    property Component content: null
    property Component overlayContent: null
    property real popupWidth: 400
    property real popupHeight: 300
    property real triggerX: 0
    property real triggerY: 0
    property real triggerWidth: 40
    property string triggerSection: ""
    property bool triggerKnown: false
    property string positioning: "center"
    property int animationDuration: 0
    property bool shouldBeVisible: false
    readonly property bool isClosing: false
    property bool hoverDismissEnabled: false
    property bool hoverDismissSuspended: false
    property var customKeyboardFocus: null
    property bool backgroundInteractive: true
    property bool contentHandlesKeys: false
    property real storedBarThickness: 48
    property real storedBarSpacing: 4
    property var storedBarConfig: null
    property var screen: null
    property int effectiveBarPosition: 0
    property real effectiveBarBottomGap: 0
    property bool _primed: false

    signal opened
    signal popoutClosed
    signal closeAnimationFinished
    signal backgroundClicked

    readonly property alias contentLoader: contentArea
    readonly property alias overlayLoader: overlayArea
    readonly property var contentWindow: window
    readonly property var transientSurfaceTracker: null
    readonly property color surfaceColor: Theme.readableSurface
    readonly property real screenWidth: screen?.width ?? 0
    readonly property real screenHeight: screen?.height ?? 0
    readonly property real _gap: Math.max(4, storedBarSpacing)
    readonly property real alignedWidth: popupWidth
    readonly property real alignedHeight: popupHeight
    readonly property real alignedX: {
        const x = effectiveBarPosition === 2 ? triggerX : effectiveBarPosition === 3 ? triggerX - popupWidth : triggerX + triggerWidth / 2 - popupWidth / 2;
        return Math.round(Math.max(_gap, Math.min(screenWidth - popupWidth - _gap, x)));
    }
    readonly property real alignedY: {
        const y = effectiveBarPosition === 0 ? triggerY : effectiveBarPosition === 1 ? triggerY - popupHeight : triggerY - popupHeight / 2;
        return Math.round(Math.max(_gap, Math.min(screenHeight - popupHeight - _gap, y)));
    }

    visible: false
    width: 0
    height: 0

    function open() {
        if (shouldBeVisible)
            return;
        shouldBeVisible = true;
        opened();
    }

    function close() {
        _primed = false;
        if (!shouldBeVisible)
            return;
        shouldBeVisible = false;
        popoutClosed();
        closeAnimationFinished();
    }

    function instantClose() {
        close();
    }

    function toggle() {
        shouldBeVisible ? close() : open();
    }

    function primeContent() {
        _primed = true;
    }

    function clearPrimedContent() {
        _primed = false;
    }

    function cancelHoverDismiss() {
    }

    function closeFromHoverDismiss() {
        if (!hoverDismissSuspended)
            close();
    }

    function focusInitial() {
        contentArea.item?.forceActiveFocus();
    }

    function setBarContext(position, bottomGap) {
        effectiveBarPosition = position ?? 0;
        effectiveBarBottomGap = bottomGap ?? 0;
    }

    function setTriggerPosition(x, y, width, section, targetScreen, barPosition, barThickness, barSpacing, barConfig) {
        triggerX = x;
        triggerY = y;
        triggerWidth = width;
        triggerSection = section ?? "";
        triggerKnown = true;
        screen = targetScreen;
        storedBarThickness = barThickness ?? 48;
        storedBarSpacing = barSpacing ?? 4;
        storedBarConfig = barConfig ?? null;
        setBarContext(barPosition, barConfig?.bottomGap);
    }

    PanelWindow {
        id: window

        visible: root.shouldBeVisible
        screen: Quickshell.screens.find(screen => screen.name === (root.screen?.name ?? "")) ?? Quickshell.screens[0] ?? null
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        mask: root.backgroundInteractive ? null : body
        WlrLayershell.namespace: root.layerNamespace
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: KeyboardFocus.keyboardFocus(root.shouldBeVisible, root.customKeyboardFocus)

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        Region {
            id: body

            item: surface
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.backgroundInteractive
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onClicked: root.backgroundClicked()
        }

        Rectangle {
            id: surface

            x: root.alignedX
            y: root.alignedY
            width: root.alignedWidth
            height: root.alignedHeight
            radius: Theme.windowRadius
            color: root.surfaceColor
            border.color: Theme.outlineMedium
            border.width: Theme.layerOutlineWidth

            // A click between the content's own is not one next to it.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            }

            FocusScope {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: event => {
                    event.accepted = !root.contentHandlesKeys;
                    if (event.accepted)
                        root.close();
                }

                Loader {
                    id: contentArea

                    anchors.fill: parent
                    active: root.shouldBeVisible || root._primed
                    focus: true
                    sourceComponent: root.content
                }
            }
        }

        Loader {
            id: overlayArea

            anchors.fill: parent
            active: root.shouldBeVisible && root.overlayContent !== null
            sourceComponent: root.overlayContent
        }
    }
}
