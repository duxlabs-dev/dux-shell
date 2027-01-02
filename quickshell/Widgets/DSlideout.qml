pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets

PanelWindow {
    id: root

    property string layerNamespace: "dms:slideout"
    WlrLayershell.namespace: layerNamespace

    property bool isVisible: false
    property bool hoverDismissEnabled: false
    property bool hoverDismissSuspended: false
    property var targetScreen: null
    property var modelData: null
    property bool preferOverlayLayer: false
    property bool triggerUsesOverlayLayer: false
    // Drop off the Overlay layer (back to Top) while an overlay modal
    property bool suppressOverlayLayer: false
    property real slideoutWidth: 480
    property bool expandable: false
    property bool expandedWidth: false
    property real expandedWidthValue: 960
    property real edgeGap: 0
    property string slideEdge: "right"
    readonly property bool slideFromLeft: slideEdge === "left"
    // Opt-in: the frame has a single slideout slot per screen.
    property bool frameSurfaceEnabled: false
    readonly property Toplevel _activeOtherFullscreenToplevel: (!CompositorService.isHyprland && !CompositorService.isNiri) ? CompositorService.activeFullscreenToplevelOnScreen(modelData) : null
    readonly property Toplevel _activeToplevelOnScreen: {
        const active = ToplevelManager.activeToplevel;
        const screenName = modelData?.name ?? "";
        if (!active || !screenName || CompositorService.isHyprland || CompositorService.isNiri)
            return null;
        return active.screens?.some(s => s.name === screenName) ? active : null;
    }
    property Toplevel _latchedFullscreenToplevel: null
    on_ActiveOtherFullscreenToplevelChanged: {
        if (mappedVisible && _activeOtherFullscreenToplevel)
            _latchedFullscreenToplevel = _activeOtherFullscreenToplevel;
    }
    on_ActiveToplevelOnScreenChanged: {
        if (_activeToplevelOnScreen && _activeToplevelOnScreen !== _latchedFullscreenToplevel)
            _latchedFullscreenToplevel = null;
    }
    readonly property bool _fullscreenCoversTop: {
        if (CompositorService.isHyprland)
            return CompositorService.fullscreenCoversTopLayer(modelData);
        if (CompositorService.isNiri)
            return CompositorService.visibleNiriFullscreenToplevelOnScreen(modelData);
        const screenName = modelData?.name ?? "";
        const latchedValid = Boolean(_latchedFullscreenToplevel?.fullscreen) && Boolean(_latchedFullscreenToplevel?.screens?.some(s => s.name === screenName));
        return latchedValid || Boolean(_activeOtherFullscreenToplevel);
    }
    readonly property bool inFrameMode: frameSurfaceEnabled && CompositorService.usesConnectedFrameChromeForScreen(modelData)
    readonly property bool frameOwnsConnectedChrome: inFrameMode && mappedVisible && !_fullscreenCoversTop
    readonly property int frameInsetTop: _frameInset("top")
    readonly property int frameInsetBottom: _frameInset("bottom")
    readonly property int frameInsetEdge: _frameInset(slideEdge)
    readonly property real surfaceOriginX: slideFromLeft ? frameInsetEdge : Math.max(0, (modelData?.width ?? width) - width - frameInsetEdge)
    readonly property real surfaceOriginY: frameInsetTop
    property Component content: null
    property url contentSource
    property var contentProperties: ({})
    property bool contentRequested: false
    property string title: ""
    property alias container: contentContainer
    property alias loadedItem: contentLoader.item
    property real customTransparency: -1
    property bool mappedVisible: false
    onMappedVisibleChanged: {
        _latchedFullscreenToplevel = mappedVisible ? _activeOtherFullscreenToplevel : null;
    }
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
    }

    function hideFromHoverDismiss() {
        if (hoverDismissSuspended)
            return;
        hoverDismissEnabled = false;
        hide();
    }

    function cancelHoverDismiss() {
        hoverDismissTracker.cancelPending();
    }

    function containsGlobalPoint(gx, gy) {
        if (!isVisible || !modelData)
            return false;
        const padding = 24;
        const topLeft = slideContainer.mapToItem(null, 0, 0);
        const globalX = surfaceOriginX + topLeft.x;
        const globalY = surfaceOriginY + topLeft.y;
        return gx >= globalX - padding && gx < globalX + slideContainer.width + padding && gy >= globalY - padding && gy < globalY + slideContainer.height + padding;
    }

    function _frameInset(edge) {
        if (!inFrameMode || !mappedVisible)
            return 0;
        return Math.max(0, Math.round(Theme.px(SettingsData.frameEdgeReservation(modelData, edge) + SettingsData.dockReservationForEdge(modelData, edge), dpr)));
    }

    readonly property string _frameSlot: ConnectedModeState.surfaceSlot("slideout")
    readonly property bool _frameClaimActive: frameOwnsConnectedChrome && mappedVisible && _slideoutScreenName !== ""
    readonly property real _frameSurfaceOpacity: Theme.connectedSurfaceColor.a
    readonly property var _frameMotion: ({
            "bodyX": surfaceOriginX + slideContainer.x,
            "bodyY": surfaceOriginY + slideContainer.y,
            "bodyW": slideContainer.width,
            "bodyH": slideContainer.height,
            "animX": slideoutSlideSnapX
        })
    property string _claimedScreen: ""
    property string _claimedOwner: ""

    function _releaseFrameClaim() {
        if (!_claimedScreen)
            return;
        ConnectedModeState.releaseSurface(_claimedScreen, _frameSlot, _claimedOwner);
        _claimedScreen = "";
        _claimedOwner = "";
    }

    function _syncFrameClaim() {
        const owner = layerNamespace + ":" + _slideoutScreenName;
        if (!_frameClaimActive || _claimedScreen !== _slideoutScreenName || _claimedOwner !== owner)
            _releaseFrameClaim();
        if (!_frameClaimActive)
            return;
        if (ConnectedModeState.claimSurface(_slideoutScreenName, _frameSlot, Object.assign({
            "kind": "slideout",
            "visible": true,
            "presented": true,
            "phase": "open",
            "barSide": slideEdge,
            "omitStartConnector": true,
            "omitEndConnector": true,
            "opacity": _frameSurfaceOpacity
        }, _frameMotion), owner)) {
            _claimedScreen = _slideoutScreenName;
            _claimedOwner = owner;
        }
    }

    on_FrameClaimActiveChanged: _syncFrameClaim()
    on_SlideoutScreenNameChanged: _syncFrameClaim()
    onSlideEdgeChanged: _syncFrameClaim()
    on_FrameSurfaceOpacityChanged: _syncFrameClaim()
    on_FrameMotionChanged: {
        if (_claimedScreen)
            ConnectedModeState.setSurfaceMotion(_claimedScreen, _frameSlot, _claimedOwner, _frameMotion);
    }
    Component.onDestruction: _releaseFrameClaim()

    function toggle() {
        if (isVisible) {
            hide();
        } else {
            show();
        }
    }

    visible: root.mappedVisible
    screen: modelData

    anchors.top: true
    anchors.bottom: true
    anchors.right: !root.slideFromLeft
    anchors.left: root.slideFromLeft

    implicitWidth: expandable ? expandedWidthValue : slideoutWidth
    implicitHeight: modelData ? modelData.height : 800

    color: "transparent"

    HoverDismissTracker {
        id: hoverDismissTracker
        parent: root.contentItem
        enabled: root.hoverDismissEnabled && !root.hoverDismissSuspended && root.isVisible
        shouldDismiss: function () {
            return !PopoutManager.cursorOverBar(PopoutManager.hoverCursorGlobalX, PopoutManager.hoverCursorGlobalY);
        }
        onDismissRequested: root.hideFromHoverDismiss()
        onHoverMoved: (sceneX, sceneY) => PopoutManager.updateHoverCursor(root.surfaceOriginX + sceneX, root.surfaceOriginY + sceneY)
    }

    readonly property bool slideoutBlurActive: root.visible && !root.frameOwnsConnectedChrome && BlurService.enabled && Theme.connectedSurfaceBlurEnabled

    readonly property string _slideoutScreenName: modelData?.name ?? ""

    WlrLayershell.layer: (!suppressOverlayLayer && (preferOverlayLayer || triggerUsesOverlayLayer || (CompositorService.framePeerSurfacesUseOverlayForScreen(modelData) && !_fullscreenCoversTop))) ? WlrLayershell.Overlay : WlrLayershell.Top
    // Frame-owned: sit exactly in the frame cutout so the claimed body matches the frame's own geometry.
    WlrLayershell.exclusiveZone: (frameOwnsConnectedChrome || (inFrameMode && _fullscreenCoversTop)) ? -1 : 0

    margins {
        top: root.frameInsetTop
        bottom: root.frameInsetBottom
        left: root.slideFromLeft ? root.frameInsetEdge : 0
        right: root.slideFromLeft ? 0 : root.frameInsetEdge
    }
    // mango never focuses an on-demand layer when it maps.
    WlrLayershell.keyboardFocus: !isVisible || ModalManager.currentModalsByScreen[_slideoutScreenName] ? WlrKeyboardFocus.None : CompositorService.isMango ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand

    readonly property real dpr: CompositorService.getScreenScale(root.screen)
    readonly property real alignedWidth: Theme.px(expandable && expandedWidth ? expandedWidthValue : slideoutWidth, dpr)
    onAlignedWidthChanged: widthSpring.retarget(alignedWidth)
    readonly property real alignedHeight: Theme.px(modelData ? modelData.height : 800, dpr)
    readonly property real alignedEdgeGap: inFrameMode ? 0 : Theme.px(edgeGap, dpr)
    readonly property real frameDockInset: inFrameMode ? Math.max(0, Math.round(Theme.px(SettingsData.dockReservationForEdge(modelData, slideEdge), dpr))) : 0
    readonly property real slideHideDistance: slideContainer.width + alignedEdgeGap + frameDockInset
    readonly property real slideoutSlideSnapX: Theme.snap(slideContainer.slideOffset, dpr)
    readonly property real targetClearance: frameInsetEdge + alignedEdgeGap + alignedWidth
    readonly property real currentClearance: {
        if (!mappedVisible)
            return 0;
        const shown = Math.max(0, slideContainer.width - (slideFromLeft ? -slideoutSlideSnapX : slideoutSlideSnapX));
        return shown > 0 ? frameInsetEdge + alignedEdgeGap + shown : 0;
    }

    onSlideHideDistanceChanged: {
        if (!isVisible && !slideSpring.running)
            slideSpring.snapTo(slideFromLeft ? -slideHideDistance : slideHideDistance);
    }

    onIsVisibleChanged: {
        slideSpring.retarget(isVisible ? 0 : (slideFromLeft ? -slideHideDistance : slideHideDistance));
        if (isVisible || slideSpring.running)
            return;
        mappedVisible = false;
    }

    mask: Region {
        item: Rectangle {
            x: root.slideFromLeft ? root.alignedEdgeGap : (root.width - slideContainer.width - root.alignedEdgeGap)
            y: root.alignedEdgeGap
            width: root.isVisible ? slideContainer.width : 0
            height: root.isVisible ? root.height - root.alignedEdgeGap * 2 : 0
        }
    }

    Item {
        id: slideContainer
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.topMargin: root.alignedEdgeGap
        anchors.bottomMargin: root.alignedEdgeGap
        x: root.slideFromLeft ? root.alignedEdgeGap : parent.width - width - root.alignedEdgeGap

        readonly property var slideSpringParams: Theme.springPreset("defaultSpatial")
        readonly property var widthSpringParams: Theme.springPreset("defaultSpatial")

        SpringMotion {
            id: slideSpring
            reducedMotion: false
            positionEpsilon: 0.05
            velocityEpsilon: 0.05
            stiffness: slideContainer.slideSpringParams.stiffness
            damping: slideContainer.slideSpringParams.damping
            value: root.slideFromLeft ? -root.slideHideDistance : root.slideHideDistance

            Component.onCompleted: snapTo(root.slideFromLeft ? -root.slideHideDistance : root.slideHideDistance)

            onRunningChanged: {
                if (running)
                    return;
                if (!root.isVisible)
                    root.mappedVisible = false;
            }
        }

        SpringMotion {
            id: widthSpring
            enabled: root.expandable
            positionEpsilon: 0.05
            velocityEpsilon: 0.05
            stiffness: slideContainer.widthSpringParams.stiffness
            damping: slideContainer.widthSpringParams.damping
            value: root.alignedWidth

            Component.onCompleted: snapTo(root.alignedWidth)
        }

        property real slideOffset: slideSpring.value

        width: widthSpring.value
        height: root.alignedHeight - root.alignedEdgeGap * 2

        Item {
            id: contentRect
            clip: true

            readonly property bool standaloneFallback: !root.frameOwnsConnectedChrome && root._fullscreenCoversTop

            readonly property color slideoutSurfaceColor: {
                if (Theme.isConnectedEffect && !standaloneFallback)
                    return Theme.connectedSurfaceColor;
                if (root.customTransparency >= 0)
                    return Theme.withAlpha(Theme.hostSurface, root.customTransparency);
                return Theme.readableSurface;
            }

            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width
            x: root.slideoutSlideSnapX

            ElevationShadow {
                anchors.fill: parent
                visible: !Theme.isConnectedEffect || contentRect.standaloneFallback
                level: Theme.elevationLevel2
                targetRadius: Theme.windowRadius
                targetColor: contentRect.slideoutSurfaceColor
                shadowEnabled: Theme.elevationEnabled && SettingsData.popoutElevationEnabled
            }

            Rectangle {
                anchors.fill: parent
                color: Theme.isConnectedEffect && !root.frameOwnsConnectedChrome && !contentRect.standaloneFallback ? contentRect.slideoutSurfaceColor : "transparent"
                radius: (Theme.isConnectedEffect && !contentRect.standaloneFallback) ? Theme.connectedSurfaceRadius : Theme.windowRadius
                border.color: (Theme.isConnectedEffect && !contentRect.standaloneFallback) ? Theme.withAlpha(BlurService.borderColor, 0) : BlurService.borderColor
                border.width: (Theme.isConnectedEffect && !contentRect.standaloneFallback) ? 0 : BlurService.borderWidth
            }

            Item {
                id: contentBody
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                x: root.slideFromLeft ? 0 : parent.width - width
                width: root.alignedWidth

                Column {
                    id: headerColumn
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: Theme.spacingL
                    spacing: Theme.spacingM
                    visible: root.title !== ""

                    Row {
                        width: parent.width
                        height: 32

                        Column {
                            width: parent.width - buttonRow.width
                            spacing: Theme.spacingXS
                            anchors.verticalCenter: parent.verticalCenter

                            StyledText {
                                text: root.title
                                font.pixelSize: Theme.fontSizeLarge
                                color: Theme.surfaceText
                                font.weight: Theme.fontWeightMedium
                            }
                        }

                        Row {
                            id: buttonRow
                            spacing: Theme.spacingXS

                            DActionButton {
                                id: expandButton
                                iconName: root.expandedWidth ? "unfold_less" : "unfold_more"
                                Accessible.name: root.expandedWidth ? I18n.tr("Collapse") : I18n.tr("Expand")
                                iconSize: Theme.iconSize - 4
                                iconColor: Theme.surfaceText
                                visible: root.expandable
                                onClicked: root.expandedWidth = !root.expandedWidth

                                transform: Rotation {
                                    angle: 90
                                    origin.x: expandButton.width / 2
                                    origin.y: expandButton.height / 2
                                }
                            }

                            DActionButton {
                                id: closeButton
                                iconName: "close"
                                Accessible.name: I18n.tr("Close")
                                iconSize: Theme.iconSize - 4
                                iconColor: Theme.surfaceText
                                onClicked: root.hide()
                            }
                        }
                    }
                }

                Item {
                    id: contentContainer
                    anchors.top: root.title !== "" ? headerColumn.bottom : parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.topMargin: root.title !== "" ? 0 : Theme.spacingL
                    anchors.leftMargin: Theme.spacingL
                    anchors.rightMargin: Theme.spacingL
                    anchors.bottomMargin: Theme.spacingL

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
    }

    WindowBlur {
        targetWindow: root
        blurEnabled: root.slideoutBlurActive
        surfaceColor: contentRect.slideoutSurfaceColor
        blurX: root.slideoutBlurActive ? slideContainer.x + root.slideoutSlideSnapX : 0
        blurY: root.slideoutBlurActive ? slideContainer.y : 0
        blurWidth: root.slideoutBlurActive ? slideContainer.width : 0
        blurHeight: root.slideoutBlurActive ? slideContainer.height : 0
        blurRadius: (Theme.isConnectedEffect && !contentRect.standaloneFallback) ? Theme.connectedSurfaceRadius : Theme.windowRadius
    }
}
