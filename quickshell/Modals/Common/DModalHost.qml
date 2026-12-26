pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets
import "../../Common/FluidGeometry.js" as FluidGeometry

Item {
    id: root
    readonly property bool isFloatingWindowSurface: !frameOwnsConnectedChrome
    readonly property var log: Log.scoped("DModalHost")

    required property var modalHandle
    property bool connected: true
    property bool _fluidMotionActive: false
    readonly property rect fluidTarget: Qt.rect(0, 0, alignedWidth, alignedHeight)
    readonly property string fluidSide: frameOwnsConnectedChrome ? resolvedConnectedBarSide : ""
    readonly property rect fluidCollapsedRect: !_fluidMotionActive ? fluidTarget : FluidGeometry.collapsed(fluidTarget, fluidSide, fluidSide === "left" || fluidSide === "right" ? alignedHeight / 2 : alignedWidth / 2, Theme.barHeight)
    readonly property rect fluidBody: _fluidMotionActive ? FluidGeometry.limitOvershoot(FluidGeometry.interpolate(fluidCollapsedRect, fluidTarget, morph.value), fluidTarget, Theme.fluidOvershootLimit) : fluidTarget

    property string layerNamespace: modalHandle.layerNamespace
    property alias content: contentLoader.sourceComponent
    property alias contentLoader: contentLoader
    property Item directContent: modalHandle.directContent
    property real modalWidth: modalHandle.modalWidth
    property real modalHeight: modalHandle.modalHeight
    property var targetScreen: modalHandle.targetScreen
    readonly property var effectiveScreen: contentWindow.screen ?? targetScreen
    // A window reused on another screen can report its previous screen after it maps.
    property var _requestedScreen: null
    readonly property real screenWidth: effectiveScreen?.width ?? 1920
    readonly property real screenHeight: effectiveScreen?.height ?? 1080
    readonly property real dpr: effectiveScreen ? CompositorService.getScreenScale(effectiveScreen) : 1
    property bool showBackground: modalHandle.showBackground
    property bool showSurface: modalHandle.showSurface
    property real backgroundOpacity: modalHandle.backgroundOpacity
    property string positioning: modalHandle.positioning
    property point customPosition: modalHandle.customPosition
    property bool closeOnEscapeKey: modalHandle.closeOnEscapeKey
    property bool closeOnBackgroundClick: modalHandle.closeOnBackgroundClick
    property string animationType: modalHandle.animationType
    readonly property bool dragPassthrough: modalHandle?.dragPassthrough ?? false
    onDragPassthroughChanged: {
        if (connected)
            _queueFullSync();
    }

    property string preferredConnectedBarSide: SettingsData.frameModalEmergeSide

    readonly property bool frameConnectedMode: connected && FrameTransitionState.effectiveFrameEnabled && Theme.isConnectedEffect && !!effectiveScreen && SettingsData.isScreenInPreferences(effectiveScreen, SettingsData.frameScreenPreferences)

    readonly property string resolvedConnectedBarSide: frameConnectedMode ? preferredConnectedBarSide : ""

    property bool _overStackedModal: false
    readonly property bool frameOwnsConnectedChrome: frameConnectedMode && showSurface && resolvedConnectedBarSide !== "" && !allowStacking && !_overStackedModal && effectiveModalLayer === WlrLayer.Top && CompositorService.canShareConnectedFrameChromeForScreen(effectiveScreen)

    function _dockOccupiesSide(side) {
        return SettingsData.dockOccupiesSide(root.effectiveScreen, side);
    }

    readonly property bool _dockBlocksEmergence: frameOwnsConnectedChrome && _dockOccupiesSide(resolvedConnectedBarSide)

    property int animationDuration: modalHandle.animationDuration
    property real animationScaleCollapsed: modalHandle.animationScaleCollapsed
    property real animationOffset: modalHandle.animationOffset
    property color backgroundColor: modalHandle.backgroundColor
    property color borderColor: modalHandle.borderColor
    property real borderWidth: modalHandle.borderWidth
    property real cornerRadius: modalHandle.cornerRadius
    readonly property color effectiveBackgroundColor: frameOwnsConnectedChrome ? Theme.connectedSurfaceColor : showSurface ? backgroundColor : "transparent"
    readonly property color effectiveBorderColor: frameOwnsConnectedChrome ? Theme.withAlpha(borderColor, 0) : borderColor
    readonly property real effectiveBorderWidth: frameOwnsConnectedChrome || !showSurface ? 0 : borderWidth
    readonly property real effectiveCornerRadius: frameOwnsConnectedChrome ? Theme.connectedSurfaceRadius : cornerRadius
    property bool enableShadow: modalHandle.enableShadow
    property alias modalFocusScope: focusScope
    property Item handleFocusScope: null
    property bool shouldBeVisible: false
    property bool isClosing: false
    property bool shouldHaveFocus: shouldBeVisible
    property bool allowFocusOverride: modalHandle.allowFocusOverride
    property bool allowStacking: modalHandle.allowStacking
    property bool keepContentLoaded: modalHandle.keepContentLoaded
    property bool keepPopoutsOpen: modalHandle.keepPopoutsOpen
    property var customKeyboardFocus: modalHandle.customKeyboardFocus
    property bool useOverlayLayer: modalHandle.useOverlayLayer
    readonly property var effectiveModalLayer: root.useOverlayLayer ? WlrLayer.Overlay : LayerShell.fromEnv("DMS_MODAL_LAYER", WlrLayer.Top, {
        "allow": ["top", "overlay"],
        "invalidLayer": WlrLayer.Top,
        "label": "modals",
        "error": true
    })
    property real frozenMotionOffsetX: 0
    property real frozenMotionOffsetY: 0
    readonly property alias contentWindow: contentWindow
    readonly property bool useHyprlandFocusGrab: CompositorService.useHyprlandFocusGrab
    readonly property bool useBackground: showBackground && (!showSurface || (!connected && !FrameTransitionState.effectiveFrameEnabled && SettingsData.modalDarkenBackground))

    signal opened
    signal dialogClosed
    signal backgroundClicked
    signal surfaceUnmapping

    Timer {
        id: _syncTimer
        interval: 0
        onTriggered: root._flushSync()
    }

    property bool animationsEnabled: true
    property bool _presentPending: false

    property bool _fullSyncPending: false

    function _currentScreenName() {
        return effectiveScreen ? effectiveScreen.name : "";
    }

    KeyboardFocusState {
        id: keyboardFocusState
        active: !root.dragPassthrough && root.shouldHaveFocus
        customFocus: root.customKeyboardFocus
        windowItem: contentWindow.contentItem
    }

    Loader {
        id: modalChrome
        active: root.connected
        sourceComponent: ConnectedModalChrome {
            modalHandle: root.modalHandle
            claimPrefix: root.layerNamespace + ":modal"
            surfaceKind: "modal"
            screenName: root._currentScreenName()
            enabled: root.frameOwnsConnectedChrome
            active: root.shouldBeVisible && !root.dragPassthrough
            presented: (root.shouldBeVisible || contentWindow.visible) && !root.dragPassthrough
            dockBlocked: root._dockBlocksEmergence
            dockSide: root.resolvedConnectedBarSide
            onRecoveryRequested: root._queueFullSync()
        }
    }

    function _publishModalChromeState() {
        if (!connected)
            return false;
        const presented = (shouldBeVisible || contentWindow.visible) && !dragPassthrough;
        const phase = !presented ? "hidden" : (!shouldBeVisible && contentWindow.visible ? "closing" : (!contentWindow.visible ? "opening" : "open"));
        const bodyRect = {
            "x": alignedX + fluidBody.x,
            "y": alignedY + fluidBody.y,
            "width": fluidBody.width,
            "height": fluidBody.height
        };
        const animationOffset = {
            "x": modalContainer.animX,
            "y": modalContainer.animY
        };
        const state = {
            "kind": "modal",
            "screenName": root._currentScreenName(),
            "phase": phase,
            "visible": presented,
            "presented": presented,
            "layer": root.effectiveModalLayer === WlrLayer.Overlay ? "overlay" : "top",
            "barSide": resolvedConnectedBarSide,
            "bodyRect": bodyRect,
            "animationOffset": animationOffset,
            "scale": 1,
            "opacity": Theme.connectedSurfaceColor.a,
            "bodyX": bodyRect.x,
            "bodyY": bodyRect.y,
            "bodyW": bodyRect.width,
            "bodyH": bodyRect.height,
            "animX": animationOffset.x,
            "animY": animationOffset.y,
            "omitStartConnector": false,
            "omitEndConnector": false,
            "dockRetractSide": root._dockBlocksEmergence ? resolvedConnectedBarSide : ""
        };
        return modalChrome.item?.publish(state) ?? false;
    }

    function _queueFullSync() {
        if (!connected)
            return;
        _fullSyncPending = true;
        if (!_syncTimer.running)
            _syncTimer.restart();
    }
    function _flushSync() {
        if (!_fullSyncPending)
            return;
        _fullSyncPending = false;
        _publishModalChromeState();
    }

    function _syncModalAnim() {
        if (!frameOwnsConnectedChrome)
            return;
        modalChrome.item?.updateAnim(modalContainer.animX, modalContainer.animY);
    }

    function _syncModalBody() {
        if (!frameOwnsConnectedChrome)
            return;
        modalChrome.item?.updateBody(alignedX + fluidBody.x, alignedY + fluidBody.y, fluidBody.width, fluidBody.height);
    }

    function _releaseModalChrome() {
        if (!connected)
            return;
        modalChrome.item?.release();
    }

    onShouldBeVisibleChanged: {
        morph.retarget(shouldBeVisible ? 1 : 0);
        if (connected)
            _queueFullSync();
    }
    onFrameOwnsConnectedChromeChanged: {
        if (!connected)
            return;
        _publishModalChromeState();
    }
    onResolvedConnectedBarSideChanged: {
        if (!connected)
            return;
        _queueFullSync();
    }
    onFluidBodyChanged: {
        if (!connected || !_fluidMotionActive)
            return;
        _syncModalBody();
    }
    onAlignedXChanged: _syncModalBody()
    onAlignedYChanged: _syncModalBody()
    onAlignedWidthChanged: _syncModalBody()
    onAlignedHeightChanged: _syncModalBody()

    function open() {
        if (!contentWindow.visible)
            _fluidMotionActive = Theme.isFluidEffect;
        closeTimer.stop();
        isClosing = false;
        if (connected) {
            _openConnected();
            return;
        }
        _openStandalone();
    }

    function _openConnected() {
        if (!contentWindow.visible)
            animationsEnabled = false;
        const focusedScreen = root.targetScreen ?? CompositorService.getFocusedScreen();
        if (!contentWindow.visible)
            _overStackedModal = ModalManager.hasStackedModal((focusedScreen ?? effectiveScreen)?.name ?? "");
        frozenMotionOffsetX = modalContainer.offsetX;
        frozenMotionOffsetY = modalContainer.offsetY;

        if (focusedScreen)
            contentWindow.screen = focusedScreen;
        _requestedScreen = focusedScreen;

        ModalManager.openModal(modalHandle);
        if (Theme.isDirectionalEffect)
            contentWindow.visible = true;

        Qt.callLater(() => {
            root.animationsEnabled = true;
            root._present();
        });
    }

    function _openStandalone() {
        const focusedScreen = root.targetScreen ?? CompositorService.getFocusedScreen();
        const screenChanged = focusedScreen && contentWindow.screen !== focusedScreen;
        _requestedScreen = focusedScreen;
        if (focusedScreen) {
            if (screenChanged)
                contentWindow.visible = false;
            contentWindow.screen = focusedScreen;
        }
        if (screenChanged) {
            Qt.callLater(() => root._finishStandaloneOpen());
            return;
        }
        _finishStandaloneOpen();
    }

    function _finishStandaloneOpen() {
        ModalManager.openModal(modalHandle);
        _present();
    }

    function _present() {
        if (connected) {
            _reveal();
            return;
        }
        contentWindow.visible = true;
        if (!frameGate.ready) {
            _presentPending = true;
            return;
        }
        _reveal();
    }

    function _reveal() {
        _presentPending = false;
        shouldBeVisible = true;
        contentWindow.visible = true;
        opened();
        shouldHaveFocus = Qt.binding(() => shouldBeVisible);
    }

    function close() {
        if (_presentPending || (_fluidMotionActive && (Theme.reduceMotion || animationDuration <= 0))) {
            instantClose();
            return;
        }
        frozenMotionOffsetX = modalContainer.offsetX;
        frozenMotionOffsetY = modalContainer.offsetY;
        isClosing = !connected;
        shouldBeVisible = false;
        shouldHaveFocus = false;
        ModalManager.closeModal(modalHandle);
        closeTimer.restart();
        _finishCloseIfSettled();
    }

    function instantClose() {
        _presentPending = false;
        animationsEnabled = false;
        isClosing = false;
        shouldBeVisible = false;
        shouldHaveFocus = false;
        ModalManager.closeModal(modalHandle);
        closeTimer.stop();
        _unmapWindow();
        _fluidMotionActive = false;
        dialogClosed();
        Qt.callLater(() => animationsEnabled = true);
    }

    function toggle() {
        shouldBeVisible ? close() : open();
    }

    Connections {
        target: ModalManager
        function onCloseAllModalsExcept(excludedModal) {
            if (excludedModal !== modalHandle && !allowStacking && shouldBeVisible)
                close();
        }
    }

    readonly property var quickshellScreens: Quickshell.screens

    onQuickshellScreensChanged: {
        if (!contentWindow.screen)
            return;
        const currentScreenName = contentWindow.screen.name;
        let screenStillExists = false;
        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i].name === currentScreenName) {
                screenStillExists = true;
                break;
            }
        }
        if (screenStillExists) {
            if (shouldBeVisible)
                _queueFullSync();
            return;
        }
        _releaseModalChrome();
        const newScreen = CompositorService.getFocusedScreen();
        if (newScreen) {
            contentWindow.screen = newScreen;
            _requestedScreen = newScreen;
        }
    }

    OpacityMotion {
        id: contentFade
        enabled: root.animationsEnabled && (!root._fluidMotionActive || root.useBackground)
        duration: root.animationDuration
        target: root.shouldBeVisible ? 1 : 0
        onRunningChanged: root._finishCloseIfSettled()
    }

    function _finishCloseIfSettled() {
        if (shouldBeVisible || _presentPending || !contentWindow.visible || contentFade.running || contentFade.value > 0)
            return;
        if ((_fluidMotionActive || (connected && Theme.isDirectionalEffect)) && morph.running)
            return;
        _finishClose();
    }

    function _unmapWindow() {
        surfaceUnmapping();
        contentWindow.visible = false;
    }

    function _finishClose() {
        if (shouldBeVisible)
            return;
        closeTimer.stop();
        isClosing = false;
        _unmapWindow();
        morph.snapTo(0);
        _fluidMotionActive = false;
        dialogClosed();
    }

    Timer {
        id: closeTimer
        interval: root.connected ? Math.max(Theme.variantCloseInterval(root.animationDuration), morph.settleDurationMs + 32) : Math.max(root.animationDuration + 50, morph.settleDurationMs + 50)
        onTriggered: root._finishClose()
    }

    readonly property bool _standardMotion: !connected && !Theme.isDirectionalEffect && !Theme.isDepthEffect && !_fluidMotionActive
    readonly property var _morphSpringParams: Theme.springPreset(_standardMotion ? "fastSpatial" : "defaultSpatial")

    readonly property var shadowLevel: Theme.elevationLevel3
    readonly property real shadowFallbackOffset: Theme.spacingS
    readonly property real alignedWidth: Theme.px(modalWidth, dpr)
    readonly property real alignedHeight: Theme.px(modalHeight, dpr)

    readonly property real _connectedAlignedX: {
        switch (resolvedConnectedBarSide) {
        case "top":
        case "bottom":
            {
                const insetL = SettingsData.frameEdgeInsetForSide(effectiveScreen, "left");
                const insetR = SettingsData.frameEdgeInsetForSide(effectiveScreen, "right");
                const usable = Math.max(0, screenWidth - insetL - insetR);
                return insetL + Math.max(0, (usable - alignedWidth) / 2);
            }
        case "left":
            return SettingsData.frameEdgeInsetForSide(effectiveScreen, "left");
        case "right":
            return screenWidth - alignedWidth - SettingsData.frameEdgeInsetForSide(effectiveScreen, "right");
        }
        return 0;
    }

    readonly property real _connectedAlignedY: {
        switch (resolvedConnectedBarSide) {
        case "top":
            return SettingsData.frameEdgeInsetForSide(effectiveScreen, "top");
        case "bottom":
            return screenHeight - alignedHeight - SettingsData.frameEdgeInsetForSide(effectiveScreen, "bottom");
        case "left":
        case "right":
            {
                const insetT = SettingsData.frameEdgeInsetForSide(effectiveScreen, "top");
                const insetB = SettingsData.frameEdgeInsetForSide(effectiveScreen, "bottom");
                const usable = Math.max(0, screenHeight - insetT - insetB);
                return insetT + Math.max(0, (usable - alignedHeight) / 2);
            }
        }
        return 0;
    }

    readonly property real alignedX: Theme.snap(frameOwnsConnectedChrome ? _connectedAlignedX : (() => {
            switch (positioning) {
            case "center":
                return (screenWidth - alignedWidth) / 2;
            case "top-right":
                return Math.max(Theme.spacingL, screenWidth - alignedWidth - Theme.spacingL);
            case "custom":
                return customPosition.x;
            default:
                return 0;
            }
        })(), dpr)

    readonly property real alignedY: Theme.snap(frameOwnsConnectedChrome ? _connectedAlignedY : (() => {
            switch (positioning) {
            case "center":
                return (screenHeight - alignedHeight) / 2;
            case "top-right":
                return Theme.barHeight + Theme.spacingXS;
            case "custom":
                return customPosition.y;
            default:
                return 0;
            }
        })(), dpr)

    readonly property var dismissWindows: otherScreens.windows

    DOtherScreensDismiss {
        id: otherScreens
        hostScreen: root._requestedScreen ?? root.effectiveScreen
        layer: root.effectiveModalLayer
        active: root.closeOnBackgroundClick && root.shouldBeVisible && !root.dragPassthrough
        onBackgroundClicked: root.backgroundClicked()
    }

    PanelWindow {
        id: contentWindow
        visible: false
        color: "transparent"

        Item {
            id: fullWindowMask
            anchors.fill: parent
            visible: false
        }

        mask: Region {
            item: root.dragPassthrough ? null : fullWindowMask
        }

        WindowBlur {
            targetWindow: contentWindow
            blurEnabled: root.showSurface && !root.frameOwnsConnectedChrome && !root.dragPassthrough
            surfaceColor: root.effectiveBackgroundColor
            readonly property real s: Math.min(1, modalContainer.scaleValue)
            readonly property real op: Math.max(0, Math.min(1, (morph.value - 0.06) * 2))
            readonly property real visibleScale: root.connected ? s : s * op
            blurX: root._fluidMotionActive ? (modalReveal.x + modalContainer.x + root.fluidBody.x) : modalReveal.x + modalContainer.x + modalContainer.width * (1 - visibleScale) * 0.5 + Theme.snap(modalContainer.animX, root.dpr)
            blurY: root._fluidMotionActive ? (modalReveal.y + modalContainer.y + root.fluidBody.y) : modalReveal.y + modalContainer.y + modalContainer.height * (1 - visibleScale) * 0.5 + Theme.snap(modalContainer.animY, root.dpr)
            blurWidth: root.dragPassthrough ? 0 : (root._fluidMotionActive ? (root.shouldBeVisible ? root.fluidBody.width : 0) : (root.shouldBeVisible && !root.frameOwnsConnectedChrome) ? modalContainer.width * visibleScale : 0)
            blurHeight: root.dragPassthrough ? 0 : (root._fluidMotionActive ? (root.shouldBeVisible ? root.fluidBody.height : 0) : (root.shouldBeVisible && !root.frameOwnsConnectedChrome) ? modalContainer.height * visibleScale : 0)
            blurRadius: root.effectiveCornerRadius
        }

        WlrLayershell.namespace: root.layerNamespace
        WlrLayershell.layer: root.effectiveModalLayer
        WlrLayershell.exclusiveZone: -1
        WlrLayershell.keyboardFocus: keyboardFocusState.focus

        anchors {
            left: true
            top: true
            right: true
            bottom: true
        }

        onVisibleChanged: {
            if (!visible && Qt.inputMethod) {
                Qt.inputMethod.hide();
                Qt.inputMethod.reset();
            }
            if (!root.connected)
                return;
            if (visible)
                root._publishModalChromeState();
            else
                root._releaseModalChrome();
        }

        SurfaceFrameGate {
            id: frameGate
            surfaceVisible: contentWindow.visible
            onReadyChanged: {
                if (ready && root._presentPending)
                    root._reveal();
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: root.closeOnBackgroundClick && root.shouldBeVisible && !root.dragPassthrough
            z: -2
            onClicked: root.backgroundClicked()
        }

        Rectangle {
            anchors.fill: parent
            z: -1
            color: Theme.backdropColor
            opacity: (!root.dragPassthrough && root.useBackground) ? root.backgroundOpacity * contentFade.value : 0
            visible: root.useBackground
        }

        Item {
            id: modalReveal
            // Clip to final footprint while frame-owned chrome grows from the bar edge.
            x: root.alignedX
            y: root.alignedY
            width: root.alignedWidth
            height: root.alignedHeight
            clip: root.frameOwnsConnectedChrome
            opacity: root.dragPassthrough ? 0 : 1

            Item {
                id: modalContainer
                readonly property bool isFloatingWindowSurface: root.isFloatingWindowSurface
                x: root.connected ? Theme.snap(animX, root.dpr) : 0
                y: root.connected ? Theme.snap(animY, root.dpr) : 0

                width: root.alignedWidth
                height: root.alignedHeight

                MouseArea {
                    anchors.fill: parent
                    enabled: root.shouldBeVisible && !root.dragPassthrough
                    hoverEnabled: false
                    acceptedButtons: Qt.AllButtons
                    onPressed: mouse => mouse.accepted = true
                    onClicked: mouse => mouse.accepted = true
                    z: -1
                }

                readonly property bool slide: root.animationType === "slide"
                readonly property bool directionalEffect: Theme.isDirectionalEffect
                readonly property bool depthEffect: Theme.isDepthEffect
                // A surface-less modal spans most of the screen, so travel by its size would start it off-screen.
                readonly property real directionalTravel: root.showSurface ? Math.max(root.animationOffset, Math.max(root.alignedWidth, root.alignedHeight) * 0.8) : root.animationOffset
                readonly property real depthTravel: Math.max(root.animationOffset * 0.8, 36)
                readonly property real customAnchorX: root.alignedX + root.alignedWidth * 0.5
                readonly property real customAnchorY: root.alignedY + root.alignedHeight * 0.5
                readonly property real customDistLeft: customAnchorX
                readonly property real customDistRight: root.screenWidth - customAnchorX
                readonly property real customDistTop: customAnchorY
                readonly property real customDistBottom: root.screenHeight - customAnchorY
                readonly property real connectedEmergenceTravelX: Math.max(root.animationOffset, root.alignedWidth + Theme.spacingL)
                readonly property real connectedEmergenceTravelY: Math.max(root.animationOffset, root.alignedHeight + Theme.spacingL)
                readonly property real offsetX: {
                    if (!root.connected)
                        return slide ? 15 : 0;
                    if (root.frameOwnsConnectedChrome) {
                        switch (root.resolvedConnectedBarSide) {
                        case "left":
                            return -connectedEmergenceTravelX;
                        case "right":
                            return connectedEmergenceTravelX;
                        }
                        return 0;
                    }
                    if (slide && !directionalEffect && !depthEffect)
                        return 15;
                    if (directionalEffect) {
                        switch (root.positioning) {
                        case "top-right":
                            return 0;
                        case "custom":
                            if (customDistLeft <= customDistRight && customDistLeft <= customDistTop && customDistLeft <= customDistBottom)
                                return -directionalTravel;
                            if (customDistRight <= customDistTop && customDistRight <= customDistBottom)
                                return directionalTravel;
                            return 0;
                        default:
                            return 0;
                        }
                    }
                    if (depthEffect) {
                        switch (root.positioning) {
                        case "top-right":
                            return 0;
                        case "custom":
                            if (customDistLeft <= customDistRight && customDistLeft <= customDistTop && customDistLeft <= customDistBottom)
                                return -depthTravel;
                            if (customDistRight <= customDistTop && customDistRight <= customDistBottom)
                                return depthTravel;
                            return 0;
                        default:
                            return 0;
                        }
                    }
                    return 0;
                }
                readonly property real offsetY: {
                    if (!root.connected)
                        return slide ? -30 : root.animationOffset;
                    if (root.frameOwnsConnectedChrome) {
                        switch (root.resolvedConnectedBarSide) {
                        case "top":
                            return -connectedEmergenceTravelY;
                        case "bottom":
                            return connectedEmergenceTravelY;
                        }
                        return 0;
                    }
                    if (slide && !directionalEffect && !depthEffect)
                        return -30;
                    if (directionalEffect) {
                        switch (root.positioning) {
                        case "top-right":
                            return -Math.max(directionalTravel * 0.65, 96);
                        case "custom":
                            if (customDistTop <= customDistBottom && customDistTop <= customDistLeft && customDistTop <= customDistRight)
                                return -directionalTravel;
                            if (customDistBottom <= customDistLeft && customDistBottom <= customDistRight)
                                return directionalTravel;
                            return 0;
                        default:
                            return -Math.max(directionalTravel, root.screenHeight * 0.24);
                        }
                    }
                    if (depthEffect) {
                        switch (root.positioning) {
                        case "top-right":
                            return -depthTravel * 0.75;
                        case "custom":
                            if (customDistTop <= customDistBottom && customDistTop <= customDistLeft && customDistTop <= customDistRight)
                                return -depthTravel;
                            if (customDistBottom <= customDistLeft && customDistBottom <= customDistRight)
                                return depthTravel;
                            return depthTravel * 0.45;
                        default:
                            return -depthTravel;
                        }
                    }
                    return root.animationOffset;
                }

                SpringMotion {
                    id: morph
                    onRunningChanged: {
                        if (!running)
                            root._finishCloseIfSettled();
                    }
                    enabled: root.animationsEnabled
                    reducedMotion: root.animationDuration <= 0
                    positionEpsilon: Math.max(0.001, 0.25 / root.dpr / modalContainer.morphTravelPx)
                    velocityEpsilon: positionEpsilon * damping / Math.max(0.001, 2 * mass)
                    stiffness: root._morphSpringParams.stiffness
                    damping: root._morphSpringParams.damping

                    Component.onCompleted: snapTo(root.shouldBeVisible ? 1 : 0)
                }

                readonly property real animX: root._fluidMotionActive ? 0 : (root.connected ? root.frozenMotionOffsetX : offsetX) * (1 - morph.value)
                readonly property real animY: root._fluidMotionActive ? 0 : (root.connected ? root.frozenMotionOffsetY : offsetY) * (1 - morph.value)
                onAnimXChanged: {
                    if (!root.connected)
                        return;
                    root._syncModalAnim();
                }
                onAnimYChanged: {
                    if (!root.connected)
                        return;
                    root._syncModalAnim();
                }
                readonly property real scaleValue: root._fluidMotionActive ? 1 : root.animationScaleCollapsed + (1.0 - root.animationScaleCollapsed) * morph.value
                readonly property real morphTravelPx: Math.max(1, Math.abs(offsetX), Math.abs(root.frozenMotionOffsetX), Math.abs(offsetY), Math.abs(root.frozenMotionOffsetY), (1 - root.animationScaleCollapsed) * Math.max(root.alignedWidth, root.alignedHeight), root._fluidMotionActive ? Math.max(root.alignedWidth, root.alignedHeight) : 0)

                SurfaceContentClip {
                    id: contentClip

                    active: root._fluidMotionActive
                    body: root.fluidBody
                    targetRect: root.fluidTarget

                    Item {
                        id: animatedContent
                        width: root.alignedWidth
                        height: root.alignedHeight
                        x: root.connected ? 0 : Theme.snap(modalContainer.animX, root.dpr)
                        y: root.connected ? 0 : Theme.snap(modalContainer.animY, root.dpr)
                        clip: false

                        opacity: root._fluidMotionActive || (root.connected && Theme.isDirectionalEffect && !Theme.isConnectedEffect) ? 1 : contentFade.value
                        scale: modalContainer.scaleValue

                        ElevationShadow {
                            parent: root._fluidMotionActive ? modalContainer : animatedContent
                            anchors.fill: root._fluidMotionActive ? undefined : parent
                            x: root._fluidMotionActive ? root.fluidBody.x : 0
                            y: root._fluidMotionActive ? root.fluidBody.y : 0
                            width: root._fluidMotionActive ? root.fluidBody.width : animatedContent.width
                            height: root._fluidMotionActive ? root.fluidBody.height : animatedContent.height
                            z: root._fluidMotionActive ? -1 : 0
                            opacity: root._fluidMotionActive ? FluidGeometry.chromeOpacity(morph.value) : 1
                            level: root.shadowLevel
                            fallbackOffset: root.shadowFallbackOffset
                            targetRadius: root.effectiveCornerRadius
                            targetColor: root.frameOwnsConnectedChrome ? Theme.withAlpha(root.effectiveBackgroundColor, 0) : root.effectiveBackgroundColor
                            borderColor: root.frameOwnsConnectedChrome ? Theme.withAlpha(root.effectiveBorderColor, 0) : root.effectiveBorderColor
                            borderWidth: root.frameOwnsConnectedChrome ? 0 : root.effectiveBorderWidth
                            shadowEnabled: root.showSurface && !root.frameOwnsConnectedChrome && root.enableShadow && Theme.elevationEnabled && SettingsData.modalElevationEnabled && Quickshell.env("DMS_DISABLE_LAYER") !== "true" && Quickshell.env("DMS_DISABLE_LAYER") !== "1"
                        }

                        Rectangle {
                            parent: root._fluidMotionActive ? modalContainer : animatedContent
                            anchors.fill: root._fluidMotionActive ? undefined : parent
                            x: root._fluidMotionActive ? root.fluidBody.x : 0
                            y: root._fluidMotionActive ? root.fluidBody.y : 0
                            width: root._fluidMotionActive ? root.fluidBody.width : animatedContent.width
                            height: root._fluidMotionActive ? root.fluidBody.height : animatedContent.height
                            opacity: root._fluidMotionActive ? FluidGeometry.chromeOpacity(morph.value) : 1
                            radius: root.effectiveCornerRadius
                            color: "transparent"
                            border.color: root.frameOwnsConnectedChrome ? Theme.withAlpha(BlurService.borderColor, 0) : BlurService.borderColor
                            border.width: root.frameOwnsConnectedChrome || !root.showSurface ? 0 : BlurService.borderWidth
                            z: 100
                        }

                        FocusScope {
                            anchors.fill: parent
                            focus: root.shouldBeVisible
                            clip: false
                            Keys.forwardTo: root.handleFocusScope ? [root.handleFocusScope, focusScope] : [focusScope]

                            Item {
                                id: directContentWrapper
                                anchors.fill: parent
                                visible: root.directContent !== null
                                focus: true
                                clip: false

                                Component.onCompleted: {
                                    if (root.directContent) {
                                        root.directContent.parent = directContentWrapper;
                                        root.directContent.anchors.fill = directContentWrapper;
                                        Qt.callLater(() => root.directContent.forceActiveFocus());
                                    }
                                }

                                readonly property Item rootDirectContent: root.directContent

                                onRootDirectContentChanged: {
                                    if (rootDirectContent) {
                                        rootDirectContent.parent = directContentWrapper;
                                        rootDirectContent.anchors.fill = directContentWrapper;
                                        Qt.callLater(() => root.directContent.forceActiveFocus());
                                    }
                                }
                            }

                            Loader {
                                id: contentLoader

                                readonly property bool wanted: root.directContent === null && (root.shouldBeVisible || contentWindow.visible)

                                sourceComponent: root.modalHandle.content
                                anchors.fill: parent
                                active: false
                                Component.onCompleted: {
                                    if (root.modalHandle.contentSource.toString() !== "")
                                        setSource(root.modalHandle.contentSource, {
                                            modal: root.modalHandle
                                        });
                                }
                                asynchronous: false
                                focus: true
                                clip: false
                                visible: root.directContent === null

                                // A close can run under one of the content's own handlers, so unload a turn later.
                                onWantedChanged: {
                                    if (wanted) {
                                        active = true;
                                        return;
                                    }
                                    if (root.keepContentLoaded && root.directContent === null)
                                        return;
                                    Qt.callLater(() => contentLoader.active = contentLoader.wanted);
                                }

                                onLoaded: {
                                    if (item) {
                                        Qt.callLater(() => item.forceActiveFocus());
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        FocusScope {
            id: focusScope
            objectName: "modalFocusScope"
            anchors.fill: parent
            visible: root.shouldBeVisible || contentWindow.visible
            focus: root.shouldBeVisible
            Keys.onEscapePressed: event => {
                if (root.closeOnEscapeKey && root.shouldHaveFocus) {
                    root.close();
                    event.accepted = true;
                }
            }
        }
    }
}
