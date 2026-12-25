pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Widgets

// The shell's DSlideout as a plugin has it outside of the shell: the same properties,
// functions and signals, over a window of the worker's own at the side of the screen, without
// the shell's frame and blur.
PanelWindow {
    id: root

    property string layerNamespace: "dms:slideout"
    property bool isVisible: false
    property bool hoverDismissEnabled: false
    property bool hoverDismissSuspended: false
    property var targetScreen: null
    property var modelData: null
    property bool triggerUsesOverlayLayer: false
    property bool suppressOverlayLayer: false
    property real slideoutWidth: 480
    property bool expandable: false
    property bool expandedWidth: false
    property real expandedWidthValue: 960
    property real edgeGap: 0
    property string slideEdge: "right"
    readonly property bool slideFromLeft: slideEdge === "left"
    property bool frameSurfaceEnabled: false
    readonly property bool frameOwnsConnectedChrome: false
    property Component content: null
    property url contentSource
    property var contentProperties: ({})
    property bool contentRequested: false
    property string title: ""
    property alias container: contentContainer
    property alias loadedItem: contentLoader.item
    property real customTransparency: -1
    property bool mappedVisible: false
    readonly property real dpr: devicePixelRatio
    readonly property real alignedWidth: Theme.px(expandable && expandedWidth ? expandedWidthValue : slideoutWidth, dpr)
    readonly property real alignedHeight: height

    signal aboutToHide
    signal revealed

    function show() {
        contentRequested = true;
        mappedVisible = true;
        Qt.callLater(() => {
            isVisible = true;
            revealed();
        });
    }

    function hide() {
        aboutToHide();
        isVisible = false;
        if (!slide.running)
            mappedVisible = false;
    }

    function toggle() {
        if (isVisible)
            hide();
        else
            show();
    }

    function hideFromHoverDismiss() {
        if (!hoverDismissSuspended)
            hide();
    }

    function cancelHoverDismiss() {
    }

    visible: mappedVisible
    // The worker's own screen of that name: a plugin is handed its screen as plain data.
    screen: Quickshell.screens.find(candidate => candidate.name === (modelData?.name ?? "")) ?? Quickshell.screens[0] ?? null
    color: "transparent"
    implicitWidth: expandable ? expandedWidthValue : slideoutWidth
    WlrLayershell.namespace: layerNamespace
    WlrLayershell.layer: triggerUsesOverlayLayer && !suppressOverlayLayer ? WlrLayer.Overlay : WlrLayer.Top
    WlrLayershell.exclusiveZone: 0
    WlrLayershell.keyboardFocus: isVisible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    anchors {
        top: true
        bottom: true
        left: slideFromLeft
        right: !slideFromLeft
    }

    mask: Region {
        item: body
    }

    Rectangle {
        id: body

        width: root.alignedWidth
        height: parent.height - root.edgeGap * 2
        x: (root.slideFromLeft ? root.edgeGap : parent.width - width - root.edgeGap) + offset
        y: root.edgeGap
        radius: Theme.windowRadius
        color: root.customTransparency >= 0 ? Theme.withAlpha(Theme.hostSurface, root.customTransparency) : Theme.readableSurface
        border.color: Theme.outlineMedium
        border.width: Theme.layerOutlineWidth

        property real offset: root.isVisible ? 0 : (root.slideFromLeft ? -1 : 1) * (width + root.edgeGap)

        Behavior on offset {
            NumberAnimation {
                id: slide

                duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveDefaultSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                onRunningChanged: {
                    if (!running && !root.isVisible)
                        root.mappedVisible = false;
                }
            }
        }

        Item {
            id: header

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.margins: Theme.spacingL
            height: root.title !== "" ? Math.max(titleText.implicitHeight, buttons.implicitHeight) : 0
            visible: root.title !== ""

            StyledText {
                id: titleText

                anchors.left: parent.left
                anchors.right: buttons.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.title
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceText
                elide: Text.ElideRight
            }

            Row {
                id: buttons

                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.spacingXS

                DActionButton {
                    iconName: root.expandedWidth ? "unfold_less" : "unfold_more"
                    tooltipText: root.expandedWidth ? I18n.tr("Collapse") : I18n.tr("Expand")
                    rotation: 90
                    visible: root.expandable
                    onClicked: root.expandedWidth = !root.expandedWidth
                }

                DActionButton {
                    iconName: "close"
                    Accessible.name: I18n.tr("Close")
                    onClicked: root.hide()
                }
            }
        }

        Item {
            id: contentContainer

            anchors.top: header.visible ? header.bottom : parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.spacingL

            Loader {
                id: contentLoader

                anchors.fill: parent
                active: root.contentRequested
                sourceComponent: root.content
                Component.onCompleted: {
                    if (root.contentSource.toString() !== "")
                        setSource(root.contentSource, root.contentProperties);
                }
            }
        }
    }
}
