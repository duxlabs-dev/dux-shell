pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common

// The shell's DOSD as a plugin has it outside of the shell: a window of the worker's own for
// as long as it is shown, where the shell shows its own. It does not take turns with them.
Item {
    id: root

    property alias content: contentLoader.sourceComponent
    property alias contentLoader: contentLoader
    property var modelData
    readonly property var screen: modelData
    property string osdKind: ""
    readonly property int osdPosition: SettingsData.osdPosition
    readonly property bool isVerticalLayout: osdPosition === SettingsData.Position.LeftCenter || osdPosition === SettingsData.Position.RightCenter
    property bool shouldBeVisible: false
    readonly property bool presented: shouldBeVisible
    readonly property bool attached: window.visible
    property int autoHideInterval: 2000
    property bool enableMouseInteraction: false
    property real osdWidth: Theme.osdHeight
    property real osdHeight: Theme.osdHeight
    property color surfaceColor: Theme.standaloneSurface
    property real surfaceRadius: Theme.fullRadius(alignedWidth, alignedHeight)
    property int animationDuration: Theme.expressiveDurations.expressiveEffects
    readonly property var effectiveScreen: Quickshell.screens.find(candidate => candidate.name === (screen?.name ?? "")) ?? Quickshell.screens[0] ?? null
    readonly property real screenWidth: effectiveScreen?.width ?? 0
    readonly property real screenHeight: effectiveScreen?.height ?? 0
    readonly property real dpr: window.devicePixelRatio
    readonly property real alignedWidth: Theme.px(osdWidth, dpr)
    readonly property real alignedHeight: Theme.px(osdHeight, dpr)
    readonly property bool atLeft: [SettingsData.Position.Left, SettingsData.Position.Bottom, SettingsData.Position.LeftCenter].includes(osdPosition)
    readonly property bool atRight: [SettingsData.Position.Top, SettingsData.Position.Right, SettingsData.Position.RightCenter].includes(osdPosition)
    readonly property bool atTop: [SettingsData.Position.Top, SettingsData.Position.Left, SettingsData.Position.TopCenter].includes(osdPosition)
    readonly property bool atBottom: [SettingsData.Position.Right, SettingsData.Position.Bottom, SettingsData.Position.BottomCenter].includes(osdPosition)

    signal osdShown
    signal osdHidden

    function show() {
        if (shouldBeVisible) {
            hideTimer.restart();
            return;
        }
        shouldBeVisible = true;
        hideTimer.restart();
        osdShown();
    }

    function hide() {
        if (!shouldBeVisible)
            return;
        shouldBeVisible = false;
        hideTimer.stop();
        osdHidden();
    }

    function resetHideTimer() {
        if (shouldBeVisible)
            hideTimer.restart();
    }

    function updateHoverState() {
        if (!enableMouseInteraction || !shouldBeVisible)
            return;
        if (mouseArea.containsMouse || body.childHovered)
            hideTimer.stop();
        else
            hideTimer.restart();
    }

    function setChildHovered(hovered) {
        body.childHovered = hovered;
        updateHoverState();
    }

    Timer {
        id: hideTimer

        interval: root.autoHideInterval
        onTriggered: root.hide()
    }

    PanelWindow {
        id: window

        visible: root.shouldBeVisible || body.opacity > 0
        screen: root.effectiveScreen
        color: "transparent"
        implicitWidth: root.alignedWidth
        implicitHeight: root.alignedHeight
        WlrLayershell.namespace: "dms:osd"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: 0
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            top: root.atTop
            bottom: root.atBottom
            left: root.atLeft
            right: root.atRight
        }

        margins {
            top: Theme.spacingM
            bottom: Theme.spacingM
            left: Theme.spacingM
            right: Theme.spacingM
        }

        Rectangle {
            id: body

            property bool childHovered: false

            anchors.fill: parent
            radius: root.surfaceRadius
            color: Theme.withAlpha(root.surfaceColor, Theme.popupTransparency)
            border.color: Theme.outlineMedium
            border.width: Theme.layerOutlineWidth
            opacity: root.shouldBeVisible ? 1 : 0

            MouseArea {
                id: mouseArea

                anchors.fill: parent
                hoverEnabled: root.enableMouseInteraction
                acceptedButtons: Qt.NoButton
                onContainsMouseChanged: root.updateHoverState()
            }

            Loader {
                id: contentLoader

                anchors.fill: parent
                active: window.visible
            }

            Behavior on opacity {
                NumberAnimation {
                    duration: root.animationDuration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                }
            }
        }
    }
}
