pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import "../Common/ConnectedSurfaceGeometry.js" as SurfaceGeometry
import "../Common/FluidGeometry.js" as FluidGeometry
import "../Common/PopoutBounds.js" as PopoutBounds

Item {
    id: root
    readonly property var log: Log.scoped("DPopoutHost")

    required property var popoutHandle
    property bool connected: true
    readonly property bool fluidMotionEnabled: Theme.isFluidEffect && (!connected || frameOwnsConnectedChrome)
    property bool _fluidMotionActive: false
    property string layerNamespace: popoutHandle.layerNamespace
    property alias content: contentLoader.sourceComponent
    property alias contentLoader: contentLoader
    property Component overlayContent: popoutHandle.overlayContent
    property alias overlayLoader: overlayLoader
    property string _attachedScreenName: ""
    readonly property var surface: IdleSurfaces.surfaceFor("popout", _attachedScreenName)
    readonly property bool attached: _attachedScreenName !== ""
    readonly property var contentWindow: attached ? surface : null
    readonly property bool dragPassthrough: popoutHandle?.dragPassthrough ?? false
    onDragPassthroughChanged: {
        if (frameOwnsConnectedChrome)
            _publishConnectedChromeState(false);
    }
    readonly property Item maskItem: dragPassthrough ? null : ((shouldBeVisible && backgroundInteractive) ? backgroundDismissalMask : contentMaskRect)
    KeyboardFocusState {
        id: keyboardFocusState
        active: !root.dragPassthrough && root.shouldBeVisible && (root._keyboardReady || !root.connected)
        customFocus: root.customKeyboardFocus
        windowItem: root.surface?.contentItem ?? null
    }
    readonly property int surfaceKeyboardFocus: keyboardFocusState.focus
    readonly property var blurRegion: dragPassthrough ? null : (chromeLoader.item?.blur?.effectiveRegion ?? null)
    // The frame blurs what it owns from below; this window's own blur does not show above the frame.
    readonly property bool frameBlursSide: frameOwnsConnectedChrome && !joinsBar
    readonly property Item sideBlurShown: blurShown && !frameBlursSide ? sideBlurItem : null
    readonly property rect sideBodyRect: sideBlurItem ? Qt.rect(sideBlurItem.x, sideBlurItem.y, sideBlurItem.width, sideBlurItem.height) : Qt.rect(0, 0, 0, 0)
    property real popupWidth: popoutHandle.popupWidth
    property real popupHeight: popoutHandle.popupHeight
    property bool resizeMotion: popoutHandle.resizeMotion
    property bool resizing: popoutHandle.resizing
    property real bottomOverflow: popoutHandle.bottomOverflow
    property real topOverflow: popoutHandle.topOverflow
    property real leftOverflow: popoutHandle.leftOverflow
    property real rightOverflow: popoutHandle.rightOverflow
    property real sideTopOverflow: popoutHandle.sideTopOverflow
    property real sideBottomOverflow: popoutHandle.sideBottomOverflow
    property Item sideBlurItem: popoutHandle.sideBlurItem
    property real sideBlurRadius: popoutHandle.sideBlurRadius
    property real inputMargin: popoutHandle.inputMargin
    property real minimumSurfaceWidth: popoutHandle.minimumSurfaceWidth
    property real minimumSurfaceHeight: popoutHandle.minimumSurfaceHeight
    property bool _surfaceFitOwed: false
    property real triggerX: popoutHandle.triggerX
    property real triggerY: popoutHandle.triggerY
    property real triggerWidth: popoutHandle.triggerWidth
    property string triggerSection: popoutHandle.triggerSection
    property string positioning: popoutHandle.positioning
    property int animationDuration: popoutHandle.animationDuration
    property real animationScaleCollapsed: popoutHandle.animationScaleCollapsed
    property real animationOffset: popoutHandle.animationOffset
    property bool suspendShadowWhileResizing: popoutHandle.suspendShadowWhileResizing
    property bool shouldBeVisible: false
    property bool _presentPending: false
    property var customKeyboardFocus: popoutHandle.customKeyboardFocus
    property bool backgroundInteractive: popoutHandle.backgroundInteractive
    property bool contentHandlesKeys: popoutHandle.contentHandlesKeys
    property rect _surfaceMotionOrigin: Qt.rect(0, 0, 0, 0)
    readonly property rect renderBounds: {
        if (_travelFromHandoff)
            return Qt.rect(0, 0, screenWidth, screenHeight);
        const padding = Theme.elevationRenderPadding(shadowLevel, effectiveShadowDirection, shadowFallbackOffset, Theme.connectedCornerRadius + inputMargin, Theme.spacingL) + Theme.fluidOvershootLimit;
        const reservedWidth = Theme.px(Math.min(minimumSurfaceWidth, screenWidth), dpr);
        const reserved = reservedWidth > alignedWidth;
        const posWidth = reserved ? reservedWidth : popupWidth;
        const bodyWidth = reserved ? reservedWidth : alignedWidth;
        const targetX = alignedXFor(posWidth, "target");
        const noneX = alignedXFor(posWidth, "none");
        const minBodyX = Math.min(targetX, noneX);
        const maxBodyX = Math.max(targetX, noneX);
        // Resizing a mapped surface holds its frames until the compositor answers, so growing content needs its room up front.
        const reservedHeight = Math.max(alignedHeight, Theme.px(Math.min(minimumSurfaceHeight, maxBodyHeight), dpr));
        const reservedY = alignedYFor(topOverflow + sideTopOverflow, bottomOverflow + sideBottomOverflow, reservedHeight);
        const bodyY = Math.min(alignedY, reservedY);
        const bodyHeight = Math.max(alignedY + alignedHeight, reservedY + reservedHeight) - bodyY;
        const body = {
            x: minBodyX - leftOverflow,
            y: bodyY - topOverflow - sideTopOverflow,
            width: (maxBodyX - minBodyX) + bodyWidth + leftOverflow + rightOverflow,
            height: bodyHeight + topOverflow + bottomOverflow + sideTopOverflow + sideBottomOverflow
        };
        const area = PopoutBounds.motion(screenWidth, screenHeight, body, _surfaceMotionOrigin, _fluidMotionActive ? 0 : contentContainer.offsetX, _fluidMotionActive ? 0 : contentContainer.offsetY, _fluidMotionActive ? 1 : animationScaleCollapsed, padding, _geometrySpringParams);
        return Qt.rect(area.x, area.y, area.width, area.height);
    }
    property bool _retainedContent: false
    property bool _primeContent: false
    property bool _screenSwitchReset: false
    property bool _contentRenderActive: root.directionalRevealActive || shouldBeVisible
    // Keyboard focus grabbed one tick after emerge starts, to avoid stalling first frames.
    property bool _keyboardReady: false
    readonly property bool contentActive: focusHelper.Window.active
    property real _chromeAnimTravelX: 1
    property real _chromeAnimTravelY: 1
    property bool _fullSyncQueued: false
    property bool _publishedBodyValid: false
    property real _publishedBodyX: 0
    property real _publishedBodyY: 0
    property real _publishedBodyW: 0
    property real _publishedBodyH: 0

    property real storedBarThickness: popoutHandle.storedBarThickness
    property real storedBarSpacing: popoutHandle.storedBarSpacing
    property var storedBarConfig: popoutHandle.storedBarConfig
    property bool triggerUsesOverlayLayer: popoutHandle.triggerUsesOverlayLayer
    property var adjacentBarInfo: popoutHandle.adjacentBarInfo
    property var screen: popoutHandle.screen
    property var surfaceScreen: null
    readonly property bool frameGapStandaloneActive: CompositorService.frameConfiguredForScreen(screen) && !CompositorService.usesConnectedFrameChromeForScreen(screen)
    readonly property bool directionalRevealActive: Theme.isDirectionalEffect || joinsBar
    readonly property var effectivePopoutLayer: LayerShell.fromEnv("DMS_POPOUT_LAYER", (root.joinsBar ? root.joinsOverlayBar : root.triggerUsesOverlayLayer) ? WlrLayer.Overlay : WlrLayer.Top, {
        "allow": ["top", "overlay"],
        "invalidLayer": WlrLayer.Top,
        "label": "popouts"
    })

    readonly property var _barLayoutInstance: ShellLayout.forConfig(screen, storedBarConfig?.id)
    readonly property bool _barNotchBlackout: _barLayoutInstance?.notchBlackout ?? false
    readonly property real _normalBarThickness: (_barNotchBlackout && _barLayoutInstance.popupThickness > 0) ? _barLayoutInstance.popupThickness : Theme.barThickness(storedBarConfig?.innerPadding ?? SettingsData.barInnerPaddingDefault, dpr)

    readonly property real effectiveBarThickness: {
        if (root.joinsNormalBar)
            return _normalBarThickness + joinedBarSpacing;
        if (root.joinsBar)
            return SettingsData.islandStripThickness(storedBarConfig, ShellLayout.islandNotchHeight(screen, dpr, storedBarConfig));
        if (root.usesConnectedSurfaceChrome)
            return Math.max(0, storedBarThickness);
        return _normalBarThickness + (_barNotchBlackout ? 0 : storedBarSpacing);
    }

    readonly property var barBounds: {
        const dockBounds = connected ? popoutHandle?.inlineDockBounds : null;
        if (dockBounds)
            return {
                x: dockBounds.x,
                y: dockBounds.y,
                width: dockBounds.width,
                height: dockBounds.height,
                wingSize: 0
            };
        if (!screen)
            return {
                "x": 0,
                "y": 0,
                "width": 0,
                "height": 0,
                "wingSize": 0
            };
        return SettingsData.getBarBounds(screen, effectiveBarThickness, effectiveBarPosition, storedBarConfig);
    }

    readonly property real barX: barBounds.x
    readonly property real barY: barBounds.y
    readonly property real barWidth: barBounds.width
    readonly property real barHeight: barBounds.height
    readonly property real barWingSize: barBounds.wingSize

    signal opened
    signal popoutClosed
    signal closeAnimationFinished
    signal backgroundClicked
    signal surfaceUnmapping

    Timer {
        id: _syncTimer
        interval: 0
        onTriggered: root._flushSync()
    }

    ConnectedSurfaceLease {
        id: chromeLease
        claimPrefix: root.layerNamespace
        screenName: root.screen ? root.screen.name : ""
        enabled: root.frameOwnsConnectedChrome
        active: root.attached || root.shouldBeVisible
        presented: root.attached || root.shouldBeVisible
        renewTokenOnRecovery: false
        slot: "popout"
        exclusive: true
        requirePresentedState: true
        isCurrentOwner: name => PopoutManager.isCurrentPopout(root.popoutHandle, name)
        onClaimIdChanged: root._resetPublishedBody()
        onRecoveryRequested: {
            root._resetPublishedBody();
            root._queueFullSync();
        }
    }

    property var _lastOpenedScreen: null
    readonly property var _openScreen: connected ? _lastOpenedScreen : surfaceScreen
    property bool isClosing: false

    property int effectiveBarPosition: popoutHandle.effectiveBarPosition
    property real effectiveBarBottomGap: popoutHandle.effectiveBarBottomGap
    readonly property string autoBarShadowDirection: {
        const section = triggerSection || "center";
        switch (effectiveBarPosition) {
        case SettingsData.Position.Top:
            if (section === "left")
                return "topLeft";
            if (section === "right")
                return "topRight";
            return "top";
        case SettingsData.Position.Bottom:
            if (section === "left")
                return "bottomLeft";
            if (section === "right")
                return "bottomRight";
            return "bottom";
        case SettingsData.Position.Left:
            if (section === "left")
                return "topLeft";
            if (section === "right")
                return "bottomLeft";
            return "left";
        case SettingsData.Position.Right:
            if (section === "left")
                return "topRight";
            if (section === "right")
                return "bottomRight";
            return "right";
        default:
            return "top";
        }
    }
    readonly property string effectiveShadowDirection: Theme.elevationLightDirection === "autoBar" ? autoBarShadowDirection : Theme.elevationLightDirection

    function primeContent() {
        _primeContent = true;
    }

    function clearPrimedContent() {
        _primeContent = false;
    }

    function _captureChromeAnimTravel() {
        _chromeAnimTravelX = Math.max(1, Math.abs(contentContainer.offsetX));
        _chromeAnimTravelY = Math.max(1, Math.abs(contentContainer.offsetY));
    }

    function _connectedChromeAnimX() {
        const barSide = contentContainer.connectedBarSide;
        if (barSide !== "left" && barSide !== "right")
            return contentContainer.animX;

        const extent = Math.max(0, root.pubBodyW);
        const progress = Math.min(1, Math.abs(contentContainer.animX) / Math.max(1, _chromeAnimTravelX));
        const offset = Theme.snap(extent * progress, root.dpr);
        return contentContainer.animX < 0 ? -offset : offset;
    }

    function _connectedChromeAnimY() {
        const barSide = contentContainer.connectedBarSide;
        if (barSide !== "top" && barSide !== "bottom")
            return contentContainer.animY;

        const extent = Math.max(0, root.pubBodyH + root.topOverflow + root.bottomOverflow);
        const progress = Math.min(1, Math.abs(contentContainer.animY) / Math.max(1, _chromeAnimTravelY));
        const offset = Theme.snap(extent * progress, root.dpr);
        return contentContainer.animY < 0 ? -offset : offset;
    }

    function _connectedChromeState(visibleOverride) {
        // Track intent rather than the transient wl_surface state during remap.
        const visible = visibleOverride !== undefined ? !!visibleOverride : ((root.attached || root.shouldBeVisible) && !root.dragPassthrough);
        const presented = (root.attached || root.shouldBeVisible) && !root.dragPassthrough;
        const phase = root.isClosing ? "closing" : (!presented ? "hidden" : (!root.attached && root.shouldBeVisible ? "opening" : "open"));
        const bodyX = Theme.snap(root.pubBodyX, root.dpr);
        const bodyY = Theme.snap(root.pubBodyY, root.dpr);
        const bodyW = Theme.snap(root.pubBodyW, root.dpr);
        const bodyH = Theme.snap(root.pubBodyH, root.dpr);
        const bodyRect = {
            "x": bodyX,
            "y": bodyY,
            "width": bodyW,
            "height": bodyH
        };
        const animationOffset = {
            "x": _connectedChromeAnimX(),
            "y": _connectedChromeAnimY()
        };
        return {
            "kind": "popout",
            "screenName": root.screen ? root.screen.name : "",
            "phase": phase,
            "visible": visible,
            "presented": presented,
            "layer": root.effectivePopoutLayer === WlrLayer.Overlay ? "overlay" : "top",
            "barSide": contentContainer.connectedBarSide,
            "bodyRect": bodyRect,
            "animationOffset": animationOffset,
            "scale": 1,
            "opacity": Theme.connectedSurfaceColor.a,
            "bodyX": bodyX,
            "bodyY": bodyY,
            "bodyW": bodyW,
            "bodyH": bodyH,
            "animX": animationOffset.x,
            "animY": animationOffset.y,
            "screen": root.screen ? root.screen.name : "",
            "omitStartConnector": root._closeGapOmitStartConnector(),
            "omitEndConnector": root._closeGapOmitEndConnector(),
            "overflowTop": Theme.snap(root.topOverflow, root.dpr),
            "overflowBottom": Theme.snap(root.bottomOverflow, root.dpr),
            "sideRect": {
                "x": root.sideBodyRect.x,
                "y": root.sideBodyRect.y,
                "width": root.sideBodyRect.width,
                "height": root.sideBodyRect.height
            },
            "barId": root.storedBarConfig?.id ?? ""
        };
    }

    function _publishConnectedChromeState(forceClaim, visibleOverride) {
        if (!root.frameOwnsConnectedChrome || !root.screen)
            return false;
        const state = _connectedChromeState(visibleOverride);
        const published = chromeLease.publish(state, !!forceClaim);
        if (published)
            _rememberPublishedBody(state.bodyX, state.bodyY, state.bodyW, state.bodyH);
        return published;
    }

    function _releaseConnectedChromeState() {
        _resetPublishedBody();
        chromeLease.release();
    }

    function _claimConnectedChrome() {
        if (!root.frameOwnsConnectedChrome) {
            chromeLease.release();
            return;
        }
        chromeLease.beginClaim();
        _publishConnectedChromeState(true, true);
    }

    function _syncPopoutChromeState() {
        if (!root.frameOwnsConnectedChrome) {
            _releaseConnectedChromeState();
            return;
        }
        if (!root.screen) {
            _releaseConnectedChromeState();
            return;
        }
        if (!root.attached && !shouldBeVisible)
            return;
        _publishConnectedChromeState(false);
    }

    function _syncPopoutAnim(axis) {
        if (!root.frameOwnsConnectedChrome || !chromeLease.claimId)
            return;
        if (!root.attached && !shouldBeVisible)
            return;
        const barSide = contentContainer.connectedBarSide;
        const syncX = axis === "x" && (barSide === "left" || barSide === "right");
        const syncY = axis === "y" && (barSide === "top" || barSide === "bottom");
        if (!syncX && !syncY)
            return;
        chromeLease.updateAnim(syncX ? _connectedChromeAnimX() : undefined, syncY ? _connectedChromeAnimY() : undefined);
    }

    function _syncPopoutBody() {
        if (!root.frameOwnsConnectedChrome || !chromeLease.claimId)
            return;
        if (!root.attached && !shouldBeVisible)
            return;
        const body = root.morphTravelEnabled ? root._boundTravel(travelSpring.value) : root.travelTarget;
        const bodyX = Theme.snap(body.x, root.dpr);
        const bodyY = Theme.snap(body.y, root.dpr);
        const bodyW = Theme.snap(body.width, root.dpr);
        const bodyH = Theme.snap(body.height, root.dpr);
        if (_publishedBodyValid && _publishedBodyX === bodyX && _publishedBodyY === bodyY && _publishedBodyW === bodyW && _publishedBodyH === bodyH)
            return;
        if (chromeLease.updateBody(bodyX, bodyY, bodyW, bodyH))
            _rememberPublishedBody(bodyX, bodyY, bodyW, bodyH);
        if (morph.running)
            _syncPopoutAnim(contentContainer.barLeft || contentContainer.barRight ? "x" : "y");
    }

    function _rememberPublishedBody(bodyX, bodyY, bodyW, bodyH) {
        _publishedBodyX = bodyX;
        _publishedBodyY = bodyY;
        _publishedBodyW = bodyW;
        _publishedBodyH = bodyH;
        _publishedBodyValid = true;
    }

    function _resetPublishedBody() {
        _publishedBodyValid = false;
    }

    function _queueFullSync() {
        if (!connected)
            return;
        _fullSyncQueued = true;
        if (!_syncTimer.running)
            _syncTimer.restart();
    }
    function _flushSync() {
        if (!_fullSyncQueued)
            return;
        _fullSyncQueued = false;
        _syncPopoutChromeState();
    }

    readonly property bool settingsConnectedFrameModeActive: SettingsData.connectedFrameModeActive
    readonly property bool settingsFrameCloseGaps: SettingsData.frameCloseGaps
    readonly property var connectedSurfaceDescriptors: ConnectedModeState.surfaceDescriptors

    onAlignedXChanged: _queueFullSync()
    onAlignedYChanged: {
        _retargetBody();
        _queueFullSync();
    }
    onAlignedWidthChanged: {
        _retargetBody();
        _queueFullSync();
    }
    onScreenChanged: {
        if (!connected)
            return;
        _resetPublishedBody();
        _queueFullSync();
    }
    onEffectiveBarPositionChanged: {
        if (!connected)
            return;
        _queueFullSync();
    }
    onSideBodyRectChanged: {
        if (frameOwnsConnectedChrome)
            _syncPopoutChromeState();
    }
    onFrameOwnsConnectedChromeChanged: {
        if (!connected)
            return;
        _syncPopoutChromeState();
    }

    onSettingsConnectedFrameModeActiveChanged: {
        if (!connected)
            return;
        if (frameOwnsConnectedChrome) {
            if ((root.attached || shouldBeVisible) && screen && PopoutManager.isCurrentPopout(popoutHandle, screen.name))
                _publishConnectedChromeState(true);
        } else {
            _releaseConnectedChromeState();
        }
    }
    onSettingsFrameCloseGapsChanged: {
        if (!connected)
            return;
        _syncPopoutChromeState();
    }
    onTopOverflowChanged: {
        if (!connected)
            return;
        _syncPopoutChromeState();
    }
    onBottomOverflowChanged: {
        if (!connected)
            return;
        _syncPopoutChromeState();
    }
    onConnectedSurfaceDescriptorsChanged: {
        if (!connected)
            return;
        chromeLease.checkRecovery();
    }

    Connections {
        target: PopoutManager
        enabled: root.connected
        function onPopoutChanged() {
            chromeLease.requestRecovery();
        }
    }

    property bool _overStackedModal: false
    // Without a frame, the window of the bar this popout opened from paints its chrome.
    readonly property bool joinsBar: connected && !Theme.isConnectedEffect && SettingsData.barConnectsPopouts(storedBarConfig) && !_barNotchBlackout
    readonly property bool joinsNormalBar: joinsBar && !SettingsData.isIslandBarConfig(storedBarConfig)
    readonly property bool joinsOverlayBar: joinsBar && SettingsData.barLayer(storedBarConfig) === WlrLayer.Overlay
    readonly property real satelliteLean: 0.25
    readonly property real joinedBarSpacing: joinsNormalBar ? Theme.px(_barLayoutInstance?.spacing ?? storedBarSpacing, dpr) : 0
    readonly property bool frameOwnsConnectedChrome: connected && !_overStackedModal && effectivePopoutLayer === (joinsOverlayBar ? WlrLayer.Overlay : WlrLayer.Top) && (joinsBar ? joinsOverlayBar || !CompositorService.fullscreenCoversTopLayer(root.screen) : CompositorService.canShareConnectedFrameChromeForScreen(root.screen))
    readonly property bool usesConnectedSurfaceChrome: connected && (Theme.isConnectedEffect || joinsBar)
    readonly property bool usesLocalConnectedSurfaceChrome: usesConnectedSurfaceChrome && !frameOwnsConnectedChrome

    property bool animationsEnabled: true
    property bool hoverDismissEnabled: popoutHandle.hoverDismissEnabled
    property bool hoverDismissSuspended: popoutHandle.effectiveHoverDismissSuspended

    function cancelHoverDismiss() {
        hoverDismissController.cancelPending();
    }

    function closeFromHoverDismiss() {
        if (hoverDismissSuspended || isClosing || !shouldBeVisible)
            return;
        if (popoutHandle?.closeFromHoverDismiss)
            popoutHandle.closeFromHoverDismiss();
        else
            close();
    }

    DeferredAction {
        id: showSurfaceAction
        onTriggered: {
            if (!root.screen || !(root.shouldBeVisible || root._presentPending))
                return;
            root._attach(root.screen);
        }
    }

    function _canPreserveMotion() {
        if (!root.attached || _openScreen !== screen || _supersededClose)
            return false;
        return !frameOwnsConnectedChrome || ConnectedModeState.hasSurfaceOwner(root.screen.name, "popout", chromeLease.claimId);
    }

    readonly property string _barRoomKey: ConnectedModeState.barRoomKey(screen?.name ?? "", storedBarConfig?.id ?? "default")
    readonly property bool _barRoomReady: ConnectedModeState.barRooms[_barRoomKey] === "ready"

    on_BarRoomReadyChanged: {
        if (!_barRoomReady || !barRoomWait.running)
            return;
        barRoomWait.stop();
        _open();
    }

    // A bar that can't answer must not cost the popout its open.
    Timer {
        id: barRoomWait
        interval: Timing.settle
        onTriggered: root._open()
    }

    function open() {
        if (!screen)
            return;
        if (!root.attached || _openScreen !== screen)
            _overStackedModal = ModalManager.hasStackedModal(screen.name);
        if (barRoomWait.running)
            return;
        if (!joinsBar || !frameOwnsConnectedChrome || _barRoomReady) {
            _open();
            return;
        }
        // The bar's window paints this popout, so the motion waits for a frame at its grown size.
        barRoomWait.start();
        ConnectedModeState.setBarRoom(_barRoomKey, "wanted");
    }

    function _open() {
        if (!screen)
            return;
        const preserveMotion = _canPreserveMotion();
        _resetPublishedBody();
        closeTimer.stop();
        isClosing = false;
        _snapBody();
        if (!preserveMotion) {
            animationsEnabled = false;
            _fluidMotionActive = fluidMotionEnabled;
        }
        contentRetention.stop();
        _retainedContent = true;
        _primeContent = true;
        _supersededClose = false;

        if (_openScreen !== null && _openScreen !== screen) {
            _screenSwitchReset = true;
            root._detach();
            _screenSwitchReset = false;
        }
        _lastOpenedScreen = screen;
        if (connected)
            PopoutManager.showPopout(popoutHandle);

        if (!shouldBeVisible && !preserveMotion)
            morph.retarget(0);
        _captureChromeAnimTravel();

        if (!preserveMotion)
            _beginMorphTravel();

        if (morphTravelEnabled && !preserveMotion)
            morph.retarget(1);

        _surfaceMotionOrigin = morphTravelEnabled ? travelSpring.value : Qt.rect(alignedX, alignedY, alignedWidth, alignedHeight);
        _claimConnectedChrome();

        if (!root.attached || surface?.activeHost !== root)
            showSurfaceAction.schedule();

        animationsEnabled = true;
        if (!connected && !frameGate.ready) {
            _presentPending = true;
            return;
        }
        _present();
    }

    function _present() {
        _presentPending = false;
        shouldBeVisible = true;
        if (morphTravelEnabled)
            _retargetMorphTravel();
        Qt.callLater(() => {
            if (root.shouldBeVisible)
                root._keyboardReady = true;
        });
        // A connected popout registered itself in _open() before shouldBeVisible flipped.
        if (connected)
            PopoutManager.popoutChanged();
        else
            PopoutManager.showPopout(popoutHandle);
        opened();
    }

    function close() {
        barRoomWait.stop();
        showSurfaceAction.cancel();
        if (!root.attached || _presentPending) {
            instantClose();
            return;
        }
        if (!connected && _fluidMotionActive && (Theme.reduceMotion || animationDuration <= 0)) {
            instantClose();
            return;
        }
        if (_supersededClose && morphTravelEnabled)
            _freezeMorphTravel();
        _resetPublishedBody();
        isClosing = true;
        shouldBeVisible = false;
        _keyboardReady = false;
        _primeContent = false;
        PopoutManager.popoutChanged();
        _retractFluidTravel();
        if (!isClosing)
            return;
        closeTimer.restart();
    }

    function _finishClose() {
        if (shouldBeVisible || !isClosing)
            return;
        closeTimer.stop();
        root._detach();
        morph.snapTo(0);
        _endMorphTravel();
        _fluidMotionActive = false;
        isClosing = false;
        _snapBody();
        PopoutManager.hidePopout(popoutHandle);
        contentRetention.restart();
        popoutClosed();
    }

    function instantClose() {
        barRoomWait.stop();
        showSurfaceAction.cancel();
        _presentPending = false;
        closeTimer.stop();
        _endMorphTravel();
        _resetPublishedBody();
        animationsEnabled = false;
        isClosing = false;
        shouldBeVisible = false;
        _keyboardReady = false;
        _primeContent = false;
        root._detach();
        _fluidMotionActive = false;
        _snapBody();
        PopoutManager.hidePopout(popoutHandle);
        contentRetention.restart();
        popoutClosed();
        Qt.callLater(() => animationsEnabled = true);
    }

    Timer {
        id: contentRetention
        interval: Timing.holdMedium
        onTriggered: {
            if (!root.shouldBeVisible && !root.attached)
                root._retainedContent = false;
        }
    }

    function toggle() {
        shouldBeVisible ? close() : open();
    }

    readonly property var quickshellScreens: Quickshell.screens

    onQuickshellScreensChanged: {
        if (!shouldBeVisible || !screen)
            return;
        const currentScreenName = screen.name;
        let screenStillExists = false;
        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i].name === currentScreenName) {
                screenStillExists = true;
                break;
            }
        }
        if (!screenStillExists) {
            close();
        } else {
            _queueFullSync();
        }
    }

    Timer {
        id: closeTimer
        interval: Math.max(Theme.variantCloseInterval(root.animationDuration), morph.settleDurationMs + 32, root._fluidMotionActive ? travelSpring.settleDurationMs * 2 + 32 : 0)
        onTriggered: root._finishClose()
    }

    Component.onDestruction: _releaseConnectedChromeState()

    readonly property real screenWidth: screen ? screen.width : 0
    readonly property real screenHeight: screen ? screen.height : 0
    // devicePixelRatio rounds to integer under fractional scaling; use the real scale Qt renders at.
    readonly property real dpr: screen ? (CompositorService.getScreenScale(screen) || screen.devicePixelRatio) : 1
    readonly property bool closeFrameGapsActive: SettingsData.frameCloseGaps && frameOwnsConnectedChrome && !joinsBar
    readonly property real frameInset: {
        if (root.joinsNormalBar)
            return root.joinedBarSpacing;
        if (!root.frameOwnsConnectedChrome || root.joinsBar)
            return 0;
        const ft = SettingsData.frameThickness;
        const fr = Theme.frameRadius;
        const ccr = Theme.connectedCornerRadius;
        return Math.max(ft * 4, ft + ccr * 2, fr);
    }

    function _popupGapValue() {
        const useAutoGaps = storedBarConfig?.popupGapsAuto !== undefined ? storedBarConfig.popupGapsAuto : true;
        const manualGapValue = storedBarConfig?.popupGapsManual !== undefined ? storedBarConfig.popupGapsManual : 4;
        const rawPopupGap = useAutoGaps ? Math.max(4, storedBarSpacing) : manualGapValue;
        return root.usesConnectedSurfaceChrome ? 0 : rawPopupGap;
    }

    function _frameEdgeInset(side) {
        if (!root.frameOwnsConnectedChrome || root.joinsBar)
            return 0;
        return Math.max(0, SettingsData.frameEdgeReservation(root.screen, side));
    }

    function _edgeGapFor(side, popupGap) {
        const dockInset = popoutHandle?.dockClearance?.(side, popupGap) ?? 0;
        if (root.closeFrameGapsActive)
            return Math.max(popupGap, _frameEdgeInset(side), dockInset);
        return Math.max(popupGap, frameInset, dockInset);
    }

    function _frameGapMargin(side) {
        return SettingsData.frameEdgeInsetForSide(screen, side) + Theme.popupDistance;
    }

    function _edgeClearance(side, popupGap, adjacentInset) {
        const dockInset = popoutHandle?.dockClearance?.(side, popupGap) ?? 0;
        if (frameGapStandaloneActive)
            return Math.max(adjacentInset, _frameGapMargin(side), dockInset);
        return Math.max(adjacentInset > 0 ? adjacentInset : popupGap, dockInset);
    }

    function _sideAdjacentClearance(side) {
        switch (side) {
        case "left":
            return adjacentBarClearance(adjacentBarInfo.leftBar);
        case "right":
            return adjacentBarClearance(adjacentBarInfo.rightBar);
        case "top":
            return adjacentBarClearance(adjacentBarInfo.topBar);
        case "bottom":
            return adjacentBarClearance(adjacentBarInfo.bottomBar);
        default:
            return 0;
        }
    }

    function _nearFrameBound(value, bound) {
        return Math.abs(value - bound) <= Math.max(1, Theme.hairline(root.dpr) * 2);
    }

    // Snap positions within connector radius flush to the frame edge (avoids pinched arcs).
    function _snapNearFrameBound(value, minBound, maxBound, minIsFrame, maxIsFrame) {
        if (!root.usesConnectedSurfaceChrome || !(root.closeFrameGapsActive || root.joinsNormalBar))
            return value;
        const snapDist = Theme.connectedCornerRadius;
        if (maxIsFrame && value < maxBound && maxBound - value < snapDist && maxBound - value <= value - minBound)
            return maxBound;
        if (minIsFrame && value > minBound && value - minBound < snapDist)
            return minBound;
        return value;
    }

    function _closeGapClampedToFrameSide(side) {
        if (!root.closeFrameGapsActive)
            return false;
        const popupGap = _popupGapValue();
        const edgeGap = _edgeGapFor(side, popupGap);
        const adjacentGap = _sideAdjacentClearance(side);
        if (edgeGap < adjacentGap - Math.max(1, Theme.hairline(root.dpr) * 2))
            return false;

        switch (side) {
        case "left":
            return _nearFrameBound(root.alignedX, edgeGap);
        case "right":
            return _nearFrameBound(root.alignedX, screenWidth - popupWidth - edgeGap);
        case "top":
            return _nearFrameBound(root.alignedY, edgeGap);
        case "bottom":
            return _nearFrameBound(root.alignedY, screenHeight - popupHeight - edgeGap);
        default:
            return false;
        }
    }

    function _closeGapOmitStartConnector() {
        const side = contentContainer.connectedBarSide;
        if (side === "top" || side === "bottom")
            return _closeGapClampedToFrameSide("left");
        return _closeGapClampedToFrameSide("top");
    }

    function _closeGapOmitEndConnector() {
        const side = contentContainer.connectedBarSide;
        if (side === "top" || side === "bottom")
            return _closeGapClampedToFrameSide("right");
        return _closeGapClampedToFrameSide("bottom");
    }

    readonly property var shadowLevel: Theme.elevationLevel2
    readonly property real shadowFallbackOffset: Theme.spacingXS
    readonly property real alignedWidth: Theme.px(popupWidth, dpr)
    readonly property real alignedHeight: Theme.pxCeil(popupHeight, dpr)
    readonly property bool _fadeWithOpacity: (!root._fluidMotionActive && !root.directionalRevealActive) || root._supersededClose

    // Item opacity would hide the blur until the fade ends, since Hyprland's mask reads the surface's own alpha.
    readonly property bool windowFades: _fadeWithOpacity && BlurService.maskCut(surface) > 0
    readonly property real windowAlpha: windowFades ? contentFade.value : 1
    readonly property real itemFade: {
        if (!windowFades)
            return contentFade.value;
        const shared = surface?.fadeOpacity ?? 0;
        return shared > 0 ? Math.min(1, contentFade.value / shared) : 0;
    }
    // Blur stays through a window fade out.
    readonly property bool blurShown: shouldBeVisible || (windowFades && contentFade.value > 0)

    OpacityMotion {
        id: contentFade
        enabled: root.animationsEnabled && root._fadeWithOpacity
        duration: root._supersededClose && !root.shouldBeVisible ? Theme.expressiveDurations.expressiveFastEffects : root.animationDuration
        target: root.shouldBeVisible ? 1 : 0
        onRunningChanged: root._finishContentFade()
        onValueChanged: root._finishContentFade()
    }

    function _finishContentFade() {
        if (!_fadeWithOpacity || contentFade.running || contentFade.value > 0 || shouldBeVisible)
            return;
        _contentRenderActive = false;
        _finishClose();
    }

    readonly property bool _standardMotion: !connected && !root.directionalRevealActive && !Theme.isDepthEffect && !_fluidMotionActive
    readonly property var _geometrySpringParams: Theme.springPreset(_standardMotion ? "fastSpatial" : "defaultSpatial")

    readonly property real renderedAlignedX: alignedXFor(renderedAlignedWidth)
    property real renderedAlignedY: alignedY
    property real renderedAlignedWidth: alignedWidth
    property real renderedAlignedHeight: alignedHeight
    // Snap rendered geometry while the entrance morph runs so it doesn't ride a second animation.
    readonly property bool _settlingToOpen: shouldBeVisible && popoutHandle.snapsWhileOpening && (morph.running || travelSpring.running)
    readonly property bool _geometryMotion: animationsEnabled && !Theme.reduceMotion && root.attached && shouldBeVisible && !_settlingToOpen && !resizing
    property bool _bodyBatch: false
    readonly property var _resizeSpringParams: Theme.springPreset("standardDefaultSpatial")

    RectSpringMotion {
        id: bodySpring
        reducedMotion: Theme.reduceMotion
        stiffness: root._resizeSpringParams.stiffness
        damping: root._resizeSpringParams.damping
        positionEpsilon: 0.25 / root.dpr
        velocityEpsilon: positionEpsilon * damping / (2 * mass)
        onRunningChanged: root._fitSurface()
        onValueChanged: {
            if (root._geometryMotion)
                root._setBody(value.y, root.resizeMotion ? value.width : root.alignedWidth, value.height);
        }
    }

    onMinimumSurfaceWidthChanged: {
        if (minimumSurfaceWidth > 0)
            return;
        _surfaceFitOwed = true;
        Qt.callLater(_fitSurface);
    }

    function _fitSurface() {
        if (!_surfaceFitOwed || minimumSurfaceWidth > 0 || bodySpring.running)
            return;
        _surfaceFitOwed = false;
        surface?.fitBounds();
    }

    // One notification per body change: travelTarget would otherwise fire once per component write.
    function _setBody(y, width, height) {
        if (renderedAlignedY === y && renderedAlignedWidth === width && renderedAlignedHeight === height)
            return;
        _bodyBatch = true;
        renderedAlignedY = y;
        renderedAlignedWidth = width;
        renderedAlignedHeight = height;
        _bodyBatch = false;
        _bodyChanged();
    }

    function _bodyChanged() {
        if (_bodyBatch)
            return;
        if (morphTravelEnabled && shouldBeVisible && !_supersededClose)
            _retargetMorphTravel();
        if (connected)
            _syncPopoutBody();
    }

    on_GeometryMotionChanged: {
        if (_geometryMotion)
            return;
        if (isClosing) {
            bodySpring.running = false;
            return;
        }
        _snapBody();
    }

    function _snapBody() {
        bodySpring.running = false;
        _setBody(alignedY, alignedWidth, alignedHeight);
    }

    function _retargetBody() {
        if (isClosing)
            return;
        if (!resizeMotion)
            _setBody(renderedAlignedY, alignedWidth, renderedAlignedHeight);
        if (!_geometryMotion) {
            _snapBody();
            return;
        }
        if (!bodySpring.running)
            bodySpring.snapTo(Qt.rect(0, renderedAlignedY, renderedAlignedWidth, renderedAlignedHeight));
        bodySpring.retarget(Qt.rect(0, alignedY, alignedWidth, alignedHeight));
    }

    property bool morphTravelEnabled: false
    property bool _travelFromHandoff: false
    readonly property string _travelSpringPreset: _travelFromHandoff ? "fastSpatial" : "defaultSpatial"
    readonly property rect travelTarget: Qt.rect(renderedAlignedX, renderedAlignedY, renderedAlignedWidth, renderedAlignedHeight)
    readonly property point _fluidOrigin: connected ? Qt.point(0, 0) : Qt.point(renderedAlignedX, renderedAlignedY)
    readonly property rect fluidTarget: Qt.rect(renderedAlignedX - _fluidOrigin.x, renderedAlignedY - _fluidOrigin.y, renderedAlignedWidth, renderedAlignedHeight)
    readonly property rect fluidCollapsedRect: !_fluidMotionActive ? fluidTarget : FluidGeometry.collapsed(fluidTarget, contentContainer.connectedBarSide, contentContainer.barTop || contentContainer.barBottom ? triggerX + triggerWidth / 2 - _fluidOrigin.x : triggerY - _fluidOrigin.y, triggerWidth)

    RectSpringMotion {
        id: travelSpring
        enabled: root.morphTravelEnabled && root.animationsEnabled
        reducedMotion: root.animationDuration <= 0 || Theme.reduceMotion
        positionEpsilon: 0.25 / root.dpr
        velocityEpsilon: positionEpsilon * damping / Math.max(0.001, 2 * mass)
        stiffness: Theme.springPreset(root._travelSpringPreset).stiffness
        damping: Theme.springPreset(root._travelSpringPreset).damping
        onValueChanged: root._syncPopoutBody()
        onRunningChanged: root._finishMorphTravel()
    }

    function _boundTravel(rect) {
        return _fluidMotionActive && !_travelFromHandoff ? FluidGeometry.limitOvershoot(rect, travelTarget, Theme.fluidOvershootLimit) : rect;
    }
    readonly property rect travelBody: morphTravelEnabled ? _boundTravel(travelSpring.value) : travelTarget
    readonly property real pubBodyX: travelBody.x
    readonly property real pubBodyY: travelBody.y
    readonly property real pubBodyW: travelBody.width
    readonly property real pubBodyH: travelBody.height
    readonly property real fluidContentOpacity: !_fluidMotionActive ? 1 : FluidGeometry.contentOpacity(travelBody, travelTarget)

    onTravelTargetChanged: _bodyChanged()

    function _retargetMorphTravel() {
        const target = _fluidMotionActive && !shouldBeVisible ? fluidCollapsedRect : travelTarget;
        if (resizing && shouldBeVisible)
            travelSpring.snapTo(target);
        else
            travelSpring.retarget(target);
        _finishMorphTravel();
    }

    function _finishMorphTravel() {
        if (!morphTravelEnabled || travelSpring.running || _supersededClose)
            return;
        if (!travelSpring.isSettled(travelSpring.value, travelSpring.velocity))
            return;
        if (shouldBeVisible) {
            _endMorphTravel();
            return;
        }
        if (_fluidMotionActive)
            _finishClose();
    }

    function _beginMorphTravel() {
        morphTravelEnabled = false;
        _travelFromHandoff = false;
        if (!root.frameOwnsConnectedChrome || !root.screen)
            return;
        const handoff = root.hoverDismissEnabled ? ConnectedModeState.takePopoutMotion(root.screen.name, contentContainer.connectedBarSide) : null;
        if (!handoff && !_fluidMotionActive)
            return;
        if (handoff && (handoff.rect.width <= 0 || handoff.rect.height <= 0))
            return;
        _travelFromHandoff = !!handoff;
        travelSpring.snapTo(handoff ? handoff.rect : fluidCollapsedRect, handoff?.velocity);
        morphTravelEnabled = true;
    }

    function _retractFluidTravel() {
        if (!connected || !_fluidMotionActive || _supersededClose)
            return;
        if (!morphTravelEnabled) {
            travelSpring.snapTo(travelTarget);
            morphTravelEnabled = true;
        }
        _retargetMorphTravel();
    }

    function _freezeMorphTravel() {
        travelSpring.snapTo(travelSpring.value);
        _syncPopoutBody();
    }

    function _endMorphTravel() {
        morphTravelEnabled = false;
    }

    property bool _supersededClose: false
    property real _supersededContentX: 0
    property real _supersededContentY: 0
    property real _supersededContentScale: 1

    function beginSupersededClose() {
        if (!frameOwnsConnectedChrome || _supersededClose || !root.attached || !root.screen)
            return;
        if ((!hoverDismissEnabled && !isClosing) || !ConnectedModeState.hasSurfaceOwner(root.screen.name, "popout", chromeLease.claimId))
            return;
        // Hand off the bare body; the overflow stays on this descriptor.
        const state = _connectedChromeState();
        state.overflowTop = 0;
        state.overflowBottom = 0;
        const body = SurfaceGeometry.animatedBodyRect(state, root.dpr);
        const traveling = morphTravelEnabled && !morph.running;
        const rect = traveling ? root._boundTravel(travelSpring.value) : Qt.rect(body.x, body.y, Math.max(1, body.width), Math.max(1, body.height));
        const velocity = traveling ? travelSpring.velocity : Qt.vector4d(0, 0, 0, 0);
        const contentWrapper = chromeLoader.item.contentWrapper;
        ConnectedModeState.savePopoutMotion(chromeLease.claimId, root.screen.name, contentContainer.connectedBarSide, rect, velocity);
        _supersededContentX = contentContainer.x + contentWrapper.x - rect.x;
        _supersededContentY = contentContainer.y + contentWrapper.y - rect.y;
        _supersededContentScale = contentWrapper.scale;
        _supersededClose = true;
        travelSpring.snapTo(rect);
        morphTravelEnabled = true;
        morph.snapTo(1);
        _syncPopoutBody();
    }

    readonly property real joinedBarWing: joinsBar ? barWingSize : 0
    readonly property real connectedAnchorX: {
        if (!root.usesConnectedSurfaceChrome)
            return triggerX;
        switch (effectiveBarPosition) {
        case SettingsData.Position.Left:
            return barX + barWidth - joinedBarWing;
        case SettingsData.Position.Right:
            return barX + joinedBarWing;
        default:
            return triggerX;
        }
    }
    readonly property real connectedAnchorY: {
        if (!root.usesConnectedSurfaceChrome)
            return triggerY;
        switch (effectiveBarPosition) {
        case SettingsData.Position.Top:
            return barY + barHeight - joinedBarWing;
        case SettingsData.Position.Bottom:
            return barY + joinedBarWing;
        default:
            return triggerY;
        }
    }

    function adjacentBarClearance(exclusion) {
        if (exclusion <= 0)
            return 0;
        if (!root.usesConnectedSurfaceChrome)
            return exclusion;
        return exclusion + Theme.connectedCornerRadius * 2;
    }

    function _slideoutClearance(edge, width, oppositeGap, clearanceMode = "live") {
        if (clearanceMode === "none")
            return 0;
        const targetExtent = PopoutService.slideoutTargetClearance(screen, edge);
        // Sit flush against the slideout when the frame owns a horizontal-bar popout so both surfaces fuse without a gap.
        const horizontalBar = effectiveBarPosition === SettingsData.Position.Top || effectiveBarPosition === SettingsData.Position.Bottom;
        const slideoutGap = root.frameOwnsConnectedChrome && !root.joinsBar && horizontalBar ? 0 : Theme.popupDistance;
        const targetClearance = targetExtent + slideoutGap;
        if (targetExtent <= 0 || targetClearance + width + oppositeGap > screenWidth)
            return 0;
        if (clearanceMode === "target")
            return targetClearance;
        const extent = PopoutService.slideoutClearance(screen, edge);
        return extent > 0 ? Math.min(extent, targetExtent) + slideoutGap : 0;
    }

    function _horizontalClearances(baseLeft, baseRight, width = 0, clearanceMode = "live") {
        return {
            "left": Math.max(baseLeft, _slideoutClearance("left", width, baseRight, clearanceMode)),
            "right": Math.max(baseRight, _slideoutClearance("right", width, baseLeft, clearanceMode))
        };
    }

    onAlignedHeightChanged: {
        _retargetBody();
        _queueFullSync();
    }
    onShouldBeVisibleChanged: {
        if (shouldBeVisible)
            _contentRenderActive = true;
    }
    on_ContentRenderActiveChanged: {
        if (!_contentRenderActive && isClosing && !shouldBeVisible)
            closeAnimationFinished();
    }

    function _connectedAlignedXFor(width, clearanceMode = "live") {
        const popupGap = _popupGapValue();
        const edgeGapLeft = _edgeGapFor("left", popupGap);
        const edgeGapRight = _edgeGapFor("right", popupGap);
        const anchorX = root.usesConnectedSurfaceChrome ? connectedAnchorX : triggerX;
        const barLeft = adjacentBarClearance(adjacentBarInfo.leftBar);
        const barRight = adjacentBarClearance(adjacentBarInfo.rightBar);
        const clear = _horizontalClearances(effectiveBarPosition === SettingsData.Position.Left ? popupGap : Math.max(edgeGapLeft, barLeft), effectiveBarPosition === SettingsData.Position.Right ? popupGap : Math.max(edgeGapRight, barRight), width, clearanceMode);

        switch (effectiveBarPosition) {
        case SettingsData.Position.Left:
            return Math.max(clear.left, Math.min(screenWidth - width - clear.right, anchorX));
        case SettingsData.Position.Right:
            return Math.max(clear.left, Math.min(screenWidth - width - clear.right, anchorX - width));
        default:
            // A satellite popout leans outward so the join clears the island.
            const lean = !joinsBar || joinsNormalBar ? 0 : (triggerSection === "right" ? 1 : triggerSection === "left" ? -1 : 0) * width * satelliteLean;
            const rawX = triggerX + (triggerWidth / 2) - (width / 2) + lean;
            const minX = clear.left;
            const maxX = screenWidth - width - clear.right;
            return _snapNearFrameBound(Math.max(minX, Math.min(maxX, rawX)), minX, maxX, edgeGapLeft >= clear.left, edgeGapRight >= clear.right);
        }
    }

    function _connectedAlignedY(overTop, overBottom, height) {
        const popupGap = _popupGapValue();
        const edgeGapTop = _edgeGapFor("top", popupGap);
        const edgeGapBottom = _edgeGapFor("bottom", popupGap);
        const anchorY = root.usesConnectedSurfaceChrome ? connectedAnchorY : triggerY;

        switch (effectiveBarPosition) {
        case SettingsData.Position.Bottom:
            return Math.max(edgeGapTop + overTop, Math.min(screenHeight - height - overBottom - popupGap, anchorY - height - overBottom));
        case SettingsData.Position.Top:
            return Math.max(popupGap + overTop, Math.min(screenHeight - height - overBottom - edgeGapBottom, anchorY + overTop));
        default:
            const rawY = triggerY - (height / 2);
            const clearTop = adjacentBarClearance(adjacentBarInfo.topBar);
            const clearBottom = adjacentBarClearance(adjacentBarInfo.bottomBar);
            const minY = Math.max(edgeGapTop, clearTop) + overTop;
            const maxY = screenHeight - height - overBottom - Math.max(edgeGapBottom, clearBottom);
            return _snapNearFrameBound(Math.max(minY, Math.min(maxY, rawY)), minY, maxY, edgeGapTop >= clearTop, edgeGapBottom >= clearBottom);
        }
    }

    function _standalonePopupGap() {
        const useAutoGaps = storedBarConfig?.popupGapsAuto !== undefined ? storedBarConfig.popupGapsAuto : true;
        const manualGapValue = storedBarConfig?.popupGapsManual !== undefined ? storedBarConfig.popupGapsManual : 4;
        return useAutoGaps ? Math.max(4, storedBarSpacing) : manualGapValue;
    }

    function _standaloneAlignedXFor(width, clearanceMode = "live") {
        const popupGap = _standalonePopupGap();
        const clear = _horizontalClearances(_edgeClearance("left", popupGap, Math.max(0, adjacentBarInfo.leftBar)), _edgeClearance("right", popupGap, Math.max(0, adjacentBarInfo.rightBar)), width, clearanceMode);
        const leftGap = clear.left;
        const rightGap = clear.right;

        switch (effectiveBarPosition) {
        case SettingsData.Position.Left:
            return Math.max(leftGap, Math.min(screenWidth - width - rightGap, triggerX));
        case SettingsData.Position.Right:
            return Math.max(leftGap, Math.min(screenWidth - width - rightGap, triggerX - width));
        default:
            const rawX = triggerX + (triggerWidth / 2) - (width / 2);
            const minX = leftGap;
            const maxX = screenWidth - width - rightGap;
            return Math.max(minX, Math.min(maxX, rawX));
        }
    }

    function _standaloneAlignedY(overTop, overBottom, height) {
        const popupGap = _standalonePopupGap();
        const topGap = _edgeClearance("top", popupGap, adjacentBarInfo.topBar > 0 ? adjacentBarInfo.topBar : 0);
        const bottomGap = _edgeClearance("bottom", popupGap, adjacentBarInfo.bottomBar > 0 ? adjacentBarInfo.bottomBar : 0);

        switch (effectiveBarPosition) {
        case SettingsData.Position.Bottom:
            return Math.max(topGap + overTop, Math.min(screenHeight - height - overBottom - bottomGap, triggerY - height - overBottom));
        case SettingsData.Position.Top:
            return Math.max(topGap + overTop, Math.min(screenHeight - height - overBottom - bottomGap, triggerY + overTop));
        default:
            const rawY = triggerY - (height / 2);
            const minY = topGap + overTop;
            const maxY = screenHeight - height - overBottom - bottomGap;
            return Math.max(minY, Math.min(maxY, rawY));
        }
    }

    function alignedXFor(width, clearanceMode = "live") {
        return Theme.snap(connected ? _connectedAlignedXFor(width, clearanceMode) : _standaloneAlignedXFor(width, clearanceMode), dpr);
    }

    readonly property real alignedX: alignedXFor(popupWidth)

    function alignedYFor(overTop, overBottom, height = popupHeight) {
        return Theme.snap(connected ? _connectedAlignedY(overTop, overBottom, height) : _standaloneAlignedY(overTop, overBottom, height), dpr);
    }

    readonly property real alignedY: alignedYFor(topOverflow + sideTopOverflow, bottomOverflow + sideBottomOverflow)

    function _maxBodyWidthFor(startGap, endGap, anchorX) {
        switch (effectiveBarPosition) {
        case SettingsData.Position.Left:
            return screenWidth - anchorX - endGap;
        case SettingsData.Position.Right:
            return anchorX - startGap;
        default:
            return screenWidth - startGap - endGap;
        }
    }

    function _maxBodyHeightFor(startGap, endGap, anchorY) {
        switch (effectiveBarPosition) {
        case SettingsData.Position.Top:
            return screenHeight - anchorY - endGap;
        case SettingsData.Position.Bottom:
            return anchorY - startGap;
        default:
            return screenHeight - startGap - endGap;
        }
    }

    readonly property var _horizontalGapX: {
        const baseLeft = connected ? Math.max(_edgeGapFor("left", _popupGapValue()), adjacentBarClearance(adjacentBarInfo.leftBar)) : _edgeClearance("left", _standalonePopupGap(), Math.max(0, adjacentBarInfo.leftBar));
        const baseRight = connected ? Math.max(_edgeGapFor("right", _popupGapValue()), adjacentBarClearance(adjacentBarInfo.rightBar)) : _edgeClearance("right", _standalonePopupGap(), Math.max(0, adjacentBarInfo.rightBar));
        return _horizontalClearances(baseLeft, baseRight, 0, "target");
    }
    readonly property real _startGapX: _horizontalGapX.left
    readonly property real _endGapX: _horizontalGapX.right

    readonly property real maxBodyWidth: Math.max(0, _maxBodyWidthFor(_startGapX, _endGapX, connected && usesConnectedSurfaceChrome ? connectedAnchorX : triggerX))

    function roomLeftFor(width) {
        return Math.max(0, alignedXFor(width) - _startGapX);
    }

    function roomRightFor(width) {
        return Math.max(0, screenWidth - alignedXFor(width) - width - _endGapX);
    }

    readonly property real maxBodyHeight: {
        if (connected) {
            const popupGap = _popupGapValue();
            const startGap = Math.max(_edgeGapFor("top", popupGap), adjacentBarClearance(adjacentBarInfo.topBar));
            const endGap = Math.max(_edgeGapFor("bottom", popupGap), adjacentBarClearance(adjacentBarInfo.bottomBar));
            return Math.max(0, _maxBodyHeightFor(startGap, endGap, usesConnectedSurfaceChrome ? connectedAnchorY : triggerY));
        }
        const popupGap = _standalonePopupGap();
        const startGap = _edgeClearance("top", popupGap, Math.max(0, adjacentBarInfo.topBar));
        const endGap = _edgeClearance("bottom", popupGap, Math.max(0, adjacentBarInfo.bottomBar));
        return Math.max(0, _maxBodyHeightFor(startGap, endGap, triggerY));
    }

    readonly property vector4d surfaceCornerRadii: chromeLoader.item?.surfaceCornerRadii ?? Qt.vector4d(Theme.windowRadius, Theme.windowRadius, Theme.windowRadius, Theme.windowRadius)
    readonly property real maskX: _dismissZone.x
    readonly property real maskY: _dismissZone.y
    readonly property real maskWidth: _dismissZone.width
    readonly property real maskHeight: _dismissZone.height

    DismissZone {
        id: _dismissZone
        barPosition: root.effectiveBarPosition
        barX: root.barX
        barY: root.barY
        barWidth: root.barWidth
        barHeight: root.barHeight
        screenWidth: root.screenWidth
        screenHeight: root.screenHeight
        adjacentBarInfo: root.adjacentBarInfo
    }

    function _attach(targetScreen) {
        const name = targetScreen?.name ?? "";
        if (!name) {
            _detach();
            return;
        }
        const target = IdleSurfaces.surfaceFor("popout", name);
        if (!target)
            return;
        if (_attachedScreenName !== name)
            _detach();
        surfaceRoot.parent = null;
        surfaceRoot.parent = target.hostItem;
        _attachedScreenName = name;
        surfaceScreen = targetScreen;
    }

    function _detach() {
        surfaceUnmapping();
        surfaceRoot.parent = root;
        _attachedScreenName = "";
        surfaceScreen = null;
    }

    onAttachedChanged: {
        if (!attached) {
            surfaceRoot.parent = root;
            if (!shouldBeVisible)
                _contentRenderActive = false;
            if (Qt.inputMethod) {
                Qt.inputMethod.hide();
                Qt.inputMethod.reset();
            }
        }
        if (!connected)
            return;
        if (attached)
            _publishConnectedChromeState(true);
        else
            _releaseConnectedChromeState();
    }

    Item {
        id: surfaceRoot
        readonly property var host: root
        anchors.fill: parent

        SurfaceFrameGate {
            id: frameGate
            surfaceVisible: root.attached
            onReadyChanged: {
                if (ready && root._presentPending)
                    root._present();
            }
        }

        PopoutHoverDismiss {
            id: hoverDismissController
            globalOffsetX: root.surface?.bandX ?? 0
            globalOffsetY: root.surface?.bandY ?? 0
            anchors.fill: parent
            dismissEnabled: root.hoverDismissEnabled
            dismissSuspended: root.hoverDismissSuspended || root.dragPassthrough
            surfaceVisible: root.shouldBeVisible
            hoverSafeContains: root.popoutHandle.hoverSafeContains
            onDismissRequested: root.closeFromHoverDismiss()
        }

        Item {
            id: backgroundDismissalMask
            visible: false
            x: root.maskX
            y: root.maskY
            width: root.maskWidth
            height: root.maskHeight
        }

        // Empty input region to avoid the animating surface taking pointer events
        Item {
            id: contentMaskRect
            visible: false
            x: contentContainer.x - contentContainer.horizontalConnectorExtent - root.inputMargin - root.leftOverflow
            y: contentContainer.y - contentContainer.verticalConnectorExtent - root.inputMargin - root.sideTopOverflow
            width: root.shouldBeVisible ? root.renderedAlignedWidth + contentContainer.horizontalConnectorExtent * 2 + root.inputMargin * 2 + root.leftOverflow + root.rightOverflow : 0
            height: root.shouldBeVisible ? root.renderedAlignedHeight + contentContainer.verticalConnectorExtent * 2 + root.inputMargin * 2 + root.sideTopOverflow + root.sideBottomOverflow : 0
        }

        Loader {
            z: -1
            anchors.fill: parent
            active: root.backgroundInteractive
            sourceComponent: Item {
                enabled: root.shouldBeVisible

                // Four edge strips that exclude the popup body, so cursor shapes
                // inside the content propagate correctly (full-screen MouseAreas
                // at z:-1 can suppress child cursorShape on Wayland).
                MouseArea {
                    x: 0
                    y: 0
                    width: parent.width
                    height: Math.max(0, root.renderedAlignedY - root.topOverflow - root.sideTopOverflow)
                    enabled: parent.enabled
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: root.backgroundClicked()
                }
                MouseArea {
                    x: 0
                    y: root.renderedAlignedY + root.renderedAlignedHeight + root.bottomOverflow + root.sideBottomOverflow
                    width: parent.width
                    height: Math.max(0, parent.height - y)
                    enabled: parent.enabled
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: root.backgroundClicked()
                }
                MouseArea {
                    x: 0
                    y: root.renderedAlignedY - root.topOverflow - root.sideTopOverflow
                    width: Math.max(0, root.renderedAlignedX - root.leftOverflow)
                    height: root.renderedAlignedHeight + root.topOverflow + root.bottomOverflow + root.sideTopOverflow + root.sideBottomOverflow
                    enabled: parent.enabled
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: root.backgroundClicked()
                }
                MouseArea {
                    x: root.renderedAlignedX + root.renderedAlignedWidth + root.rightOverflow
                    y: root.renderedAlignedY - root.topOverflow - root.sideTopOverflow
                    width: Math.max(0, parent.width - x)
                    height: root.renderedAlignedHeight + root.topOverflow + root.bottomOverflow + root.sideTopOverflow + root.sideBottomOverflow
                    enabled: parent.enabled
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: root.backgroundClicked()
                }
                // Beside a side column that outreaches the body, the room off the body's end still dismisses.
                MouseArea {
                    x: root.renderedAlignedX
                    y: root.renderedAlignedY - root.topOverflow - root.sideTopOverflow
                    width: root.renderedAlignedWidth
                    height: root.sideTopOverflow
                    enabled: parent.enabled && root.sideTopOverflow > 0
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: root.backgroundClicked()
                }
                MouseArea {
                    x: root.renderedAlignedX
                    y: root.renderedAlignedY + root.renderedAlignedHeight + root.bottomOverflow
                    width: root.renderedAlignedWidth
                    height: root.sideBottomOverflow
                    enabled: parent.enabled && root.sideBottomOverflow > 0
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                    onClicked: root.backgroundClicked()
                }
            }
        }

        Item {
            id: contentContainer
            opacity: root.dragPassthrough ? 0 : 1
            readonly property real surfaceOriginX: root.surface?.bandX ?? 0
            readonly property real surfaceOriginY: root.surface?.bandY ?? 0
            clip: root.morphTravelEnabled
            x: root.morphTravelEnabled ? Theme.snap(root.pubBodyX, root.dpr) : root._standardMotion ? surfaceOriginX + Theme.snap(root.renderedAlignedX - surfaceOriginX, root.dpr) : root.renderedAlignedX
            y: root.morphTravelEnabled ? Theme.snap(root.pubBodyY, root.dpr) : root._standardMotion ? surfaceOriginY + Theme.snap(root.renderedAlignedY - surfaceOriginY, root.dpr) : root.renderedAlignedY
            width: root.morphTravelEnabled ? Theme.snap(root.pubBodyW, root.dpr) : root.renderedAlignedWidth
            height: root.morphTravelEnabled ? Theme.snap(root.pubBodyH, root.dpr) : root.renderedAlignedHeight

            readonly property bool barTop: effectiveBarPosition === SettingsData.Position.Top
            readonly property bool barBottom: effectiveBarPosition === SettingsData.Position.Bottom
            readonly property bool barLeft: effectiveBarPosition === SettingsData.Position.Left
            readonly property bool barRight: effectiveBarPosition === SettingsData.Position.Right
            readonly property string connectedBarSide: barTop ? "top" : (barBottom ? "bottom" : (barLeft ? "left" : "right"))
            readonly property bool directionalEffect: root.directionalRevealActive
            readonly property bool depthEffect: Theme.isDepthEffect
            readonly property real directionalTravelX: Math.max(root.animationOffset, root.renderedAlignedWidth + Theme.spacingL)
            readonly property real directionalTravelY: Math.max(root.animationOffset, root.renderedAlignedHeight + root.topOverflow + root.bottomOverflow + Theme.spacingL)
            readonly property real depthTravel: Math.max(root.animationOffset * 0.7, 28)
            readonly property real sectionTilt: (triggerSection === "left" ? -1 : (triggerSection === "right" ? 1 : 0))
            readonly property real horizontalConnectorExtent: root.usesConnectedSurfaceChrome && (barTop || barBottom) ? Theme.connectedCornerRadius : 0
            readonly property real verticalConnectorExtent: root.usesConnectedSurfaceChrome && (barLeft || barRight) ? Theme.connectedCornerRadius : 0

            readonly property real offsetX: {
                if (directionalEffect) {
                    if (barLeft)
                        return -directionalTravelX;
                    if (barRight)
                        return directionalTravelX;
                    if (barTop || barBottom)
                        return 0;
                    return sectionTilt * directionalTravelX * 0.2;
                }
                if (depthEffect) {
                    if (barLeft)
                        return -depthTravel;
                    if (barRight)
                        return depthTravel;
                    if (barTop || barBottom)
                        return 0;
                    return sectionTilt * depthTravel * 0.2;
                }
                return barLeft ? root.animationOffset : (barRight ? -root.animationOffset : 0);
            }
            readonly property real offsetY: {
                if (directionalEffect) {
                    if (barBottom)
                        return directionalTravelY;
                    if (barTop)
                        return -directionalTravelY;
                    if (barLeft || barRight)
                        return 0;
                    return directionalTravelY;
                }
                if (depthEffect) {
                    if (barBottom)
                        return depthTravel;
                    if (barTop)
                        return -depthTravel;
                    if (barLeft || barRight)
                        return 0;
                    return depthTravel;
                }
                return barBottom ? -root.animationOffset : (barTop ? root.animationOffset : 0);
            }

            readonly property real computedScaleCollapsed: root.joinsBar ? 1 : root.animationScaleCollapsed
            readonly property real morphTravelPx: Math.max(1, Math.abs(offsetX), Math.abs(offsetY), (1 - computedScaleCollapsed) * Math.max(root.alignedWidth, root.alignedHeight), root._fluidMotionActive ? Math.max(root.alignedWidth, root.alignedHeight) : 0)

            PopoutHoverBodyTracker {
                controller: hoverDismissController
                trackingEnabled: root.hoverDismissEnabled && root.shouldBeVisible
            }

            SpringMotion {
                id: morph
                onRunningChanged: {
                    if (running || (!root.directionalRevealActive && !root._fluidMotionActive) || !root.isClosing || root.shouldBeVisible)
                        return;
                    root.closeAnimationFinished();
                    if (!root.morphTravelEnabled)
                        root._finishClose();
                }
                // Past 0 the reveal clip and the chrome are fully retracted; settling the overshoot only redraws a hidden popout.
                onValueChanged: {
                    if (value >= 0 || !running || !root.isClosing || root.shouldBeVisible || !root.directionalRevealActive)
                        return;
                    snapTo(0);
                }
                enabled: root.animationsEnabled && !(root.connected && root._fluidMotionActive)
                reducedMotion: root.animationDuration <= 0
                positionEpsilon: {
                    const span = root.dpr * contentContainer.morphTravelPx;
                    return span > 0 && span < Infinity ? Math.max(0.001, 0.25 / span) : 0.001;
                }
                velocityEpsilon: positionEpsilon * damping / Math.max(0.001, 2 * mass)
                stiffness: root._geometrySpringParams.stiffness
                damping: root._geometrySpringParams.damping

                Component.onCompleted: snapTo(root.shouldBeVisible ? 1 : 0)
            }
            readonly property real animX: root._fluidMotionActive ? 0 : contentContainer.offsetX * (1 - morph.value)
            readonly property real animY: root._fluidMotionActive ? 0 : contentContainer.offsetY * (1 - morph.value)
            onAnimXChanged: {
                if (!root.connected)
                    return;
                root._syncPopoutAnim("x");
            }
            onAnimYChanged: {
                if (!root.connected)
                    return;
                root._syncPopoutAnim("y");
            }
            readonly property real scaleValue: root._fluidMotionActive ? 1 : contentContainer.computedScaleCollapsed + (1.0 - contentContainer.computedScaleCollapsed) * morph.value

            Component.onCompleted: root._captureChromeAnimTravel()
            // Content that loads during the open changes the travel.
            onOffsetXChanged: root._captureChromeAnimTravel()
            onOffsetYChanged: root._captureChromeAnimTravel()

            readonly property bool rootShouldBeVisible: root.shouldBeVisible

            onRootShouldBeVisibleChanged: {
                root._captureChromeAnimTravel();
                // Skip reverse emerge animation during a superseded close.
                morph.retarget((rootShouldBeVisible || root._supersededClose) ? 1 : 0);
            }

            Loader {
                id: chromeLoader
                anchors.fill: parent
                active: !root._screenSwitchReset
                sourceComponent: root.connected ? connectedChrome : standaloneChrome
            }

            Loader {
                id: contentLoader
                parent: chromeLoader.item ? chromeLoader.item.contentWrapper : contentContainer
                anchors.fill: parent
                sourceComponent: root.popoutHandle.content
                active: !root._screenSwitchReset && (root._retainedContent || root._primeContent || root.shouldBeVisible || root.attached)
                visible: root.attached && root._contentRenderActive
                enabled: root.shouldBeVisible

                // Qt only clears its children-stay-inside cache on a direct parent, so a fixed handler margin keeps the side overflow reachable.
                HoverHandler {
                    margin: Math.max(1, root.screenWidth, root.screenHeight)
                }
            }
        }

        Item {
            id: focusHelper
            parent: contentContainer
            anchors.fill: parent
            visible: !root.contentHandlesKeys
            enabled: !root.contentHandlesKeys
            focus: !root.contentHandlesKeys
            Keys.onPressed: event => {
                if (root.contentHandlesKeys)
                    return;
                if (event.key === Qt.Key_Escape) {
                    root.close();
                    event.accepted = true;
                }
            }
        }
    }

    Loader {
        id: overlayLoader
        parent: surfaceRoot
        z: 1
        anchors.fill: parent
        active: root.overlayContent !== null && root.attached
        sourceComponent: root.overlayContent
    }

    Component {
        id: connectedChrome

        Item {
            id: chrome

            readonly property alias contentWrapper: contentWrapper
            readonly property alias blur: popoutBlur
            readonly property real surfaceRadius: root.usesConnectedSurfaceChrome ? Theme.connectedSurfaceRadius : Theme.windowRadius
            readonly property color surfaceColor: root.usesConnectedSurfaceChrome ? Theme.connectedSurfaceColor : Theme.readableSurface
            readonly property color surfaceBorderColor: root.usesConnectedSurfaceChrome ? Theme.withAlpha(BlurService.borderColor, 0) : BlurService.borderOver(surfaceColor, BlurService.borderColor)
            readonly property real surfaceBorderWidth: root.usesConnectedSurfaceChrome ? 0 : BlurService.borderWidth
            readonly property real surfaceTopLeftRadius: root.usesConnectedSurfaceChrome && (contentContainer.barTop || contentContainer.barLeft) ? 0 : surfaceRadius
            readonly property real surfaceTopRightRadius: root.usesConnectedSurfaceChrome && (contentContainer.barTop || contentContainer.barRight) ? 0 : surfaceRadius
            readonly property real surfaceBottomLeftRadius: root.usesConnectedSurfaceChrome && (contentContainer.barBottom || contentContainer.barLeft) ? 0 : surfaceRadius
            readonly property real surfaceBottomRightRadius: root.usesConnectedSurfaceChrome && (contentContainer.barBottom || contentContainer.barRight) ? 0 : surfaceRadius
            readonly property vector4d surfaceCornerRadii: Qt.vector4d(surfaceTopLeftRadius, surfaceTopRightRadius, surfaceBottomRightRadius, surfaceBottomLeftRadius)

            WindowBlur {
                id: popoutBlur
                targetWindow: root.surface
                applyToWindow: false
                // The frame or bar blurs a connected body it owns; a side surface lives in this window and still needs its own.
                readonly property bool bodyBlurred: !root.frameOwnsConnectedChrome
                blurEnabled: (bodyBlurred || root.sideBlurShown !== null) && (!root.usesConnectedSurfaceChrome || Theme.connectedSurfaceBlurEnabled)
                surfaceColor: chrome.surfaceColor
                sharpMask: !root.fluidMotionEnabled

                readonly property real s: Math.min(1, contentContainer.scaleValue)
                readonly property bool trackBlurFromBarEdge: root.usesConnectedSurfaceChrome

                readonly property real _overflowExtent: root.topOverflow + root.bottomOverflow
                readonly property real _dyClamp: (contentContainer.barTop || contentContainer.barBottom) ? Math.max(-contentContainer.height - _overflowExtent, Math.min(contentContainer.animY, contentContainer.height + _overflowExtent)) : 0
                readonly property real _dxClamp: (contentContainer.barLeft || contentContainer.barRight) ? Math.max(-contentContainer.width, Math.min(contentContainer.animX, contentContainer.width)) : 0

                blurX: (trackBlurFromBarEdge ? contentContainer.x + (contentContainer.barRight ? _dxClamp : 0) : contentContainer.x + contentContainer.width * (1 - s) * 0.5 + Theme.snap(contentContainer.animX, root.dpr) - contentContainer.horizontalConnectorExtent * s) - (root.surface?.bandX ?? 0)
                blurY: ((trackBlurFromBarEdge ? contentContainer.y + (contentContainer.barBottom ? _dyClamp : 0) : contentContainer.y + contentContainer.height * (1 - s) * 0.5 + Theme.snap(contentContainer.animY, root.dpr) - contentContainer.verticalConnectorExtent * s) - root.topOverflow) - (root.surface?.bandY ?? 0)
                blurWidth: root.blurShown && bodyBlurred ? (trackBlurFromBarEdge ? Math.max(0, contentContainer.width - Math.abs(_dxClamp)) : (contentContainer.width + contentContainer.horizontalConnectorExtent * 2) * s) : 0
                blurHeight: root.blurShown && bodyBlurred ? (trackBlurFromBarEdge ? Math.max(0, contentContainer.height + _overflowExtent - Math.abs(_dyClamp)) : (contentContainer.height + contentContainer.verticalConnectorExtent * 2) * s + _overflowExtent) : 0
                blurRadius: root.usesConnectedSurfaceChrome ? Theme.connectedCornerRadius : Theme.windowRadius
                sideItem: root.sideBlurShown
                sideRadius: root.sideBlurRadius
                sideOrigin: Qt.point(contentContainer.x + contentWrapper.x - (root.surface?.bandX ?? 0), contentContainer.y + contentWrapper.y - (root.surface?.bandY ?? 0))
            }

            Item {
                id: directionalClipMask

                readonly property bool shouldClip: root.directionalRevealActive || root.usesConnectedSurfaceChrome
                readonly property real clipOversize: 1000
                // inputMargin is only non-zero while a grid is being edited; let its chrome cross the connected edge instead of clipping it.
                readonly property real connectedClipAllowance: {
                    if (!root.usesConnectedSurfaceChrome)
                        return 0;
                    if (root.frameOwnsConnectedChrome)
                        return root.inputMargin;
                    return -Theme.connectedCornerRadius + root.inputMargin;
                }

                clip: shouldClip

                x: shouldClip ? (contentContainer.barLeft ? -connectedClipAllowance : -clipOversize) : 0
                y: shouldClip ? (contentContainer.barTop ? -connectedClipAllowance : -clipOversize) : 0

                width: {
                    if (!shouldClip)
                        return parent.width;
                    if (contentContainer.barLeft)
                        return parent.width + connectedClipAllowance + clipOversize;
                    if (contentContainer.barRight)
                        return parent.width + clipOversize + connectedClipAllowance;
                    return parent.width + clipOversize * 2;
                }
                height: {
                    if (!shouldClip)
                        return parent.height;
                    if (contentContainer.barTop)
                        return parent.height + connectedClipAllowance + clipOversize;
                    if (contentContainer.barBottom)
                        return parent.height + clipOversize + connectedClipAllowance;
                    return parent.height + clipOversize * 2;
                }

                Item {
                    id: rollOutAdjuster
                    readonly property real baseWidth: root.renderedAlignedWidth
                    readonly property real baseHeight: root.renderedAlignedHeight

                    x: directionalClipMask.x !== 0 ? -directionalClipMask.x : 0
                    y: directionalClipMask.y !== 0 ? -directionalClipMask.y : 0
                    width: baseWidth
                    height: baseHeight

                    clip: false

                    ElevationShadow {
                        visible: !root.usesConnectedSurfaceChrome
                        width: rollOutAdjuster.baseWidth
                        height: rollOutAdjuster.baseHeight + root.topOverflow + root.bottomOverflow
                        opacity: contentWrapper.publishedOpacity
                        scale: contentWrapper.scale
                        x: contentWrapper.x
                        y: contentWrapper.y - root.topOverflow
                        level: root.shadowLevel
                        direction: root.effectiveShadowDirection
                        fallbackOffset: root.shadowFallbackOffset
                        targetRadius: chrome.surfaceRadius
                        topLeftRadius: chrome.surfaceTopLeftRadius
                        topRightRadius: chrome.surfaceTopRightRadius
                        bottomLeftRadius: chrome.surfaceBottomLeftRadius
                        bottomRightRadius: chrome.surfaceBottomRightRadius
                        // Shadow only; contentWrapper paints the fill.
                        targetColor: "transparent"
                        shadowEnabled: Theme.elevationEnabled && SettingsData.popoutElevationEnabled && Quickshell.env("DMS_DISABLE_LAYER") !== "true" && Quickshell.env("DMS_DISABLE_LAYER") !== "1" && !(root.suspendShadowWhileResizing && bodySpring.running) && !root.frameOwnsConnectedChrome
                    }

                    Item {
                        id: localChrome
                        visible: root.usesLocalConnectedSurfaceChrome

                        readonly property real extraLeft: (contentContainer.barTop || contentContainer.barBottom) ? Theme.connectedCornerRadius : 0
                        readonly property real extraTop: (contentContainer.barLeft || contentContainer.barRight) ? Theme.connectedCornerRadius : 0

                        readonly property bool shadowsOn: Theme.elevationEnabled && SettingsData.popoutElevationEnabled && Quickshell.env("DMS_DISABLE_LAYER") !== "true" && Quickshell.env("DMS_DISABLE_LAYER") !== "1" && !(root.suspendShadowWhileResizing && bodySpring.running)
                        readonly property real shadowBlurPx: root.shadowLevel && root.shadowLevel.blurPx !== undefined ? root.shadowLevel.blurPx : 0
                        readonly property real shadowSpreadPx: root.shadowLevel && root.shadowLevel.spreadPx !== undefined ? root.shadowLevel.spreadPx : 0
                        readonly property real shadowOffsetX: Theme.elevationOffsetXFor(root.shadowLevel, root.effectiveShadowDirection, root.shadowFallbackOffset)
                        readonly property real shadowOffsetY: Theme.elevationOffsetYFor(root.shadowLevel, root.effectiveShadowDirection, root.shadowFallbackOffset)
                        readonly property color shadowTint: Theme.elevationShadowColor(root.shadowLevel)
                        readonly property var ambient: Theme.elevationAmbient(root.shadowLevel)
                        readonly property real pad: shadowsOn ? Math.ceil(Math.max(shadowBlurPx + shadowSpreadPx + Math.max(Math.abs(shadowOffsetX), Math.abs(shadowOffsetY)), ambient.blurPx + ambient.spreadPx) + 2) : 0

                        width: rollOutAdjuster.baseWidth + extraLeft * 2
                        height: rollOutAdjuster.baseHeight + extraTop * 2 + root.topOverflow + root.bottomOverflow
                        opacity: contentWrapper.publishedOpacity
                        scale: contentWrapper.scale
                        x: contentWrapper.x - extraLeft
                        y: contentWrapper.y - extraTop - root.topOverflow

                        ShaderEffect {
                            anchors.fill: parent
                            anchors.topMargin: contentContainer.barTop ? 0 : -localChrome.pad
                            anchors.bottomMargin: contentContainer.barBottom ? 0 : -localChrome.pad
                            anchors.leftMargin: contentContainer.barLeft ? 0 : -localChrome.pad
                            anchors.rightMargin: contentContainer.barRight ? 0 : -localChrome.pad
                            fragmentShader: Qt.resolvedUrl("../Shaders/qsb/connected_chrome.frag.qsb")

                            property real widthPx: width
                            property real heightPx: height
                            property vector4d surfaceColor: Qt.vector4d(chrome.surfaceColor.r, chrome.surfaceColor.g, chrome.surfaceColor.b, chrome.surfaceColor.a)
                            property vector4d shadowColor: Qt.vector4d(localChrome.shadowTint.r, localChrome.shadowTint.g, localChrome.shadowTint.b, localChrome.shadowsOn ? localChrome.shadowTint.a : 0)
                            property vector4d shadowParam: Qt.vector4d(Math.max(0, localChrome.shadowBlurPx), localChrome.shadowSpreadPx, localChrome.shadowOffsetX, localChrome.shadowOffsetY)
                            property vector4d ambientParam: Qt.vector4d(localChrome.ambient.blurPx, localChrome.ambient.spreadPx, localChrome.shadowsOn ? localChrome.ambient.alpha : 0, 0)
                            property vector4d bodyRect: Qt.vector4d((contentContainer.barLeft ? 0 : localChrome.pad) + localChrome.extraLeft, (contentContainer.barTop ? 0 : localChrome.pad) + localChrome.extraTop, rollOutAdjuster.baseWidth, rollOutAdjuster.baseHeight + root.topOverflow + root.bottomOverflow)
                            property vector4d cornerRadius: Qt.vector4d(chrome.surfaceTopLeftRadius, chrome.surfaceTopRightRadius, chrome.surfaceBottomRightRadius, chrome.surfaceBottomLeftRadius)
                            property vector4d edgeParam: Qt.vector4d(contentContainer.barTop ? 0 : (contentContainer.barBottom ? 1 : (contentContainer.barLeft ? 2 : 3)), Theme.connectedCornerRadius, 0, 0)
                        }
                    }

                    DLayer {
                        id: contentWrapper
                        width: rollOutAdjuster.baseWidth
                        height: rollOutAdjuster.baseHeight

                        readonly property real _targetOpacity: root._fadeWithOpacity ? root.itemFade : (root._fluidMotionActive ? root.fluidContentOpacity : 1)
                        readonly property real publishedOpacity: opacity

                        opacity: _targetOpacity
                        visible: root._contentRenderActive

                        scale: root._supersededClose ? root._supersededContentScale : contentContainer.scaleValue
                        x: root._supersededClose ? root._supersededContentX : (root._fluidMotionActive ? root.renderedAlignedX - contentContainer.x : Theme.snap(contentContainer.animX, root.dpr))
                        y: root._supersededClose ? root._supersededContentY : (root._fluidMotionActive ? root.renderedAlignedY - contentContainer.y : Theme.snap(contentContainer.animY, root.dpr))

                        layer.enabled: root.attached && root._fadeWithOpacity && ((!root.windowFades && contentFade.running) || publishedOpacity < 1)
                        fallbackDevicePixelRatio: root.dpr

                        Item {
                            anchors.fill: parent
                            clip: false
                            visible: !root.usesConnectedSurfaceChrome

                            Rectangle {
                                y: -root.topOverflow
                                width: parent.width
                                height: parent.height + root.topOverflow + root.bottomOverflow
                                antialiasing: true
                                topLeftRadius: chrome.surfaceTopLeftRadius
                                topRightRadius: chrome.surfaceTopRightRadius
                                bottomLeftRadius: chrome.surfaceBottomLeftRadius
                                bottomRightRadius: chrome.surfaceBottomRightRadius
                                color: chrome.surfaceColor
                                border.color: chrome.surfaceBorderColor
                                border.width: chrome.surfaceBorderWidth
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: standaloneChrome

        Item {
            id: chrome

            readonly property alias contentWrapper: contentWrapper
            readonly property alias blur: popoutBlur
            readonly property rect fluidBody: root._fluidMotionActive ? FluidGeometry.limitOvershoot(FluidGeometry.interpolate(root.fluidCollapsedRect, root.fluidTarget, morph.value), root.fluidTarget, Theme.fluidOvershootLimit) : root.fluidTarget
            readonly property real clampedAnimX: Math.max(-width, Math.min(contentContainer.animX, width))
            readonly property real clampedAnimY: Math.max(-height, Math.min(contentContainer.animY, height))
            readonly property real revealWidth: {
                if (!root.directionalRevealActive || clampedAnimX === 0)
                    return width;
                if (contentContainer.barLeft)
                    return Theme.snap(Math.max(0, width + clampedAnimX), root.dpr);
                if (contentContainer.barRight)
                    return Theme.snap(Math.max(0, width - clampedAnimX), root.dpr);
                return width;
            }
            readonly property real revealHeight: {
                if (!root.directionalRevealActive || clampedAnimY === 0)
                    return height;
                if (contentContainer.barTop)
                    return Theme.snap(Math.max(0, height + clampedAnimY), root.dpr);
                if (contentContainer.barBottom)
                    return Theme.snap(Math.max(0, height - clampedAnimY), root.dpr);
                return height;
            }
            readonly property real revealX: root.directionalRevealActive && contentContainer.barRight ? Theme.snap(width - revealWidth, root.dpr) : 0
            readonly property real revealY: root.directionalRevealActive && contentContainer.barBottom ? Theme.snap(height - revealHeight, root.dpr) : 0
            readonly property real chromeWidth: root._fluidMotionActive ? fluidBody.width : width
            readonly property real chromeHeight: (root._fluidMotionActive ? fluidBody.height : height) + root.topOverflow + root.bottomOverflow
            readonly property real chromeX: root._fluidMotionActive ? fluidBody.x : contentTranslation.x
            readonly property real chromeY: (root._fluidMotionActive ? fluidBody.y : contentTranslation.y) - root.topOverflow
            readonly property real chromeOpacity: root._fluidMotionActive ? FluidGeometry.chromeOpacity(morph.value) : contentWrapper.publishedOpacity
            readonly property real chromeScale: root._fluidMotionActive ? 1 : contentWrapper.scale

            WindowBlur {
                id: popoutBlur
                targetWindow: root.surface
                applyToWindow: false
                surfaceColor: Theme.readableSurface
                sharpMask: !root.fluidMotionEnabled
                readonly property real s: Math.min(1, contentContainer.scaleValue)
                // Under a window fade the blur covers the painted body and strengthens with it.
                readonly property real op: root.windowFades ? 1 : Math.max(0, Math.min(1, (morph.value - 0.08) * 1.6))
                readonly property real visibleScale: s * op
                readonly property bool revealClipActive: root.directionalRevealActive || root._fluidMotionActive

                blurX: (revealClipActive ? contentContainer.x : contentContainer.x + contentContainer.width * (1 - visibleScale) * 0.5 + Theme.snap(contentContainer.animX, root.dpr)) - (root.surface?.bandX ?? 0)
                blurY: ((revealClipActive ? contentContainer.y : contentContainer.y + contentContainer.height * (1 - visibleScale) * 0.5 + Theme.snap(contentContainer.animY, root.dpr)) - root.topOverflow) - (root.surface?.bandY ?? 0)
                blurWidth: root.blurShown ? (revealClipActive ? contentContainer.width : contentContainer.width * visibleScale) : 0
                blurHeight: root.blurShown ? (revealClipActive ? contentContainer.height : contentContainer.height * visibleScale) + root.topOverflow + root.bottomOverflow : 0
                blurRadius: Theme.windowRadius
                sideItem: root.sideBlurShown
                sideRadius: root.sideBlurRadius
                clipEnabled: revealClipActive
                clipX: (contentContainer.x + (root._fluidMotionActive ? chrome.fluidBody.x : chrome.revealX)) - (root.surface?.bandX ?? 0)
                clipY: (contentContainer.y + (root._fluidMotionActive ? chrome.fluidBody.y : chrome.revealY) - root.topOverflow) - (root.surface?.bandY ?? 0)
                clipWidth: root.blurShown ? (root._fluidMotionActive ? chrome.fluidBody.width : chrome.revealWidth) : 0
                clipHeight: root.blurShown ? (root._fluidMotionActive ? chrome.fluidBody.height : chrome.revealHeight) + root.topOverflow + root.bottomOverflow : 0
            }

            Item {
                id: shadowClip

                readonly property bool active: root.directionalRevealActive && !root._fluidMotionActive
                readonly property real pad: Theme.elevationRenderPadding(root.shadowLevel, root.effectiveShadowDirection, root.shadowFallbackOffset, Theme.spacingL, Theme.spacingL)

                z: -1
                clip: active
                visible: active
                x: contentContainer.barLeft ? 0 : -pad
                y: -root.topOverflow - (contentContainer.barTop ? 0 : pad)
                width: chrome.width + (contentContainer.barLeft || contentContainer.barRight ? pad : pad * 2)
                height: chrome.height + root.topOverflow + root.bottomOverflow + (contentContainer.barTop || contentContainer.barBottom ? pad : pad * 2)

                Item {
                    id: shadowOrigin
                    x: -shadowClip.x
                    y: -shadowClip.y
                }
            }

            SurfaceContentClip {
                id: contentClip

                active: root._fluidMotionActive
                revealActive: root.directionalRevealActive
                body: chrome.fluidBody
                targetRect: root.fluidTarget
                revealX: chrome.revealX
                revealY: chrome.revealY
                revealWidth: chrome.revealWidth
                revealHeight: chrome.revealHeight
                topOverflow: root.topOverflow + root.sideTopOverflow
                bottomOverflow: root.bottomOverflow + root.sideBottomOverflow
                leftOverflow: root.leftOverflow
                rightOverflow: root.rightOverflow

                // Covers overflow chrome so the shadow and border don't cross the seam.
                ElevationShadow {
                    parent: root._fluidMotionActive ? chrome : (root.directionalRevealActive ? shadowOrigin : contentClip.contentItem)
                    z: root._fluidMotionActive ? -1 : 0
                    width: chrome.chromeWidth
                    height: chrome.chromeHeight
                    opacity: chrome.chromeOpacity
                    scale: chrome.chromeScale
                    x: chrome.chromeX
                    y: chrome.chromeY
                    level: root.shadowLevel
                    direction: root.effectiveShadowDirection
                    fallbackOffset: root.shadowFallbackOffset
                    targetRadius: Theme.windowRadius
                    targetColor: root._fluidMotionActive ? Theme.readableSurface : "transparent"
                    shadowEnabled: Theme.elevationEnabled && SettingsData.popoutElevationEnabled && Quickshell.env("DMS_DISABLE_LAYER") !== "true" && Quickshell.env("DMS_DISABLE_LAYER") !== "1" && !(root.suspendShadowWhileResizing && bodySpring.running)
                }

                DLayer {
                    id: contentWrapper
                    width: chrome.width
                    height: chrome.height

                    readonly property real publishedOpacity: root.directionalRevealActive || root._fluidMotionActive ? 1 : root.itemFade

                    opacity: publishedOpacity
                    visible: root._contentRenderActive
                    scale: contentContainer.scaleValue
                    transformOrigin: Item.Center
                    transform: Translate {
                        id: contentTranslation
                        x: contentContainer.animX
                        y: contentContainer.animY
                    }

                    layer.enabled: root.attached && !root.directionalRevealActive && !root._fluidMotionActive && root._contentRenderActive && (morph.running || (!root.windowFades && contentFade.running) || opacity < 1)
                    layer.smooth: true
                    fallbackDevicePixelRatio: root.dpr

                    Rectangle {
                        y: -root.topOverflow
                        width: parent.width
                        height: parent.height + root.topOverflow + root.bottomOverflow
                        visible: !root._fluidMotionActive
                        radius: Theme.windowRadius
                        color: Theme.readableSurface
                        border.color: BlurService.borderOver(color, BlurService.borderColor)
                        border.width: BlurService.borderWidth
                    }
                }

                Rectangle {
                    parent: root._fluidMotionActive ? chrome : contentClip.contentItem
                    width: chrome.chromeWidth
                    height: chrome.chromeHeight
                    x: chrome.chromeX
                    y: chrome.chromeY
                    opacity: chrome.chromeOpacity
                    scale: chrome.chromeScale
                    visible: root._fluidMotionActive && contentWrapper.visible
                    radius: Theme.windowRadius
                    color: "transparent"
                    border.color: BlurService.borderColor
                    border.width: BlurService.borderWidth
                    z: 100
                }
            }
        }
    }
}
