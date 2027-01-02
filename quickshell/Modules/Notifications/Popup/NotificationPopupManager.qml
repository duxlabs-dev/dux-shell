pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Modules.Notifications
import qs.Services
import qs.Widgets

DIdleSurface {
    id: manager

    property var modelData
    property int topMargin: 0
    property DPopout _activePopout: null
    readonly property real _shiftPad: Math.max(0, ...popupWindows.map(p => p?.shiftPad ?? 0))
    readonly property rect popoutAvoidRect: {
        const p = _activePopout;
        if (!p?.shouldBeVisible || !SettingsData.notificationPopupAvoidPopouts || !_stackAnchorsTop())
            return Qt.rect(0, 0, 0, 0);
        return Qt.rect(p.alignedX, p.alignedY, p.alignedWidth, p.alignedHeight + p.bottomOverflow);
    }
    readonly property bool popoutFrameOwned: _activePopout?.frameOwnsConnectedChrome ?? false
    readonly property real popoutAvoidOffset: _popoutAvoidance().offset
    readonly property real popoutAvoidShiftX: _popoutAvoidance().dx
    // Frozen while a card menu is open: a layer change remaps the surface above the menu.
    property bool overlayWanted: false
    Binding on overlayWanted {
        when: !manager.popupWindows.some(p => p?.contextMenuActive)
        value: manager.popupWindows.some(p => p?.wantsOverlay ?? false)
        restoreMode: Binding.RestoreNone
    }
    readonly property list<var> blurRegions: popupWindows.map(p => p?.blurRegion ?? null).filter(r => r !== null)
    // A stack growing from the bottom would move the surface origin under visible cards, so it keeps the band.
    readonly property bool fitsStack: boundsSupported && _stackAnchorsTop()
    readonly property bool stackSettled: !popupWindows.some(p => (p?.stackMoving ?? false) || (p?.inlineHeightAnimating ?? false))

    screen: modelData
    active: popupWindows.length > 0
    requestedBounds: {
        if (!fitsStack)
            return Qt.rect(0, 0, 0, 0);
        let top = Infinity;
        let bottom = -Infinity;
        for (const p of popupWindows) {
            if (!p || p._finalized)
                continue;
            top = Math.min(top, p.stackOriginTop);
            bottom = Math.max(bottom, p.slotBottom);
        }
        if (bottom <= top)
            return Qt.rect(0, 0, 0, 0);
        const y = Math.floor(top - Theme.spacingL);
        return Qt.rect(bandOriginX, y, bandExtent, Math.ceil(bottom + Theme.spacingL) - y);
    }
    band: stackCentered ? "column" : stackLeft ? "left" : "right"
    // Widened by the popout-avoid shift so a card moved beside the popout stays on the surface.
    bandSize: stackCentered ? cardWidth + 2 * (shadowPad + NotificationMetrics.swipeAttachDistance + _shiftPad) : cardWidth + 2 * shadowPad + stackEdgeMargin + NotificationMetrics.swipeAttachDistance + _shiftPad
    WlrLayershell.namespace: "dms:notification-popup"
    WlrLayershell.layer: LayerShell.fromEnv("DMS_NOTIFICATION_LAYER", overlayWanted ? WlrLayer.Overlay : WlrLayer.Top)
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    BackgroundEffect.blurRegion: blurRegions.length > 0 ? blurUnion : null
    readonly property bool notificationConnectedMode: CompositorService.usesConnectedFrameChromeForScreen(manager.modelData)
    readonly property real dpr: modelData ? CompositorService.getScreenScale(modelData) : 1
    readonly property int popupPosition: SettingsData.notificationPopupPosition
    readonly property bool stackCentered: popupPosition === -1 || popupPosition === SettingsData.Position.BottomCenter
    readonly property bool stackLeft: popupPosition === SettingsData.Position.Left || popupPosition === SettingsData.Position.Bottom
    readonly property real cardWidth: modelData ? Math.min(NotificationMetrics.popupWidth, Math.max(NotificationMetrics.popupMinWidth, modelData.width * NotificationMetrics.popupScreenRatio)) : NotificationMetrics.popupWidth
    readonly property real shadowPad: Theme.elevationEnabled && SettingsData.notificationPopupShadowEnabled ? Theme.snap(NotificationMetrics.popupShadowPad, dpr) : 0
    // Covers every side margin NotificationPopup can pick: frame inset plus corner clearance, frame gap, or the adjacent bar.
    readonly property real stackEdgeMargin: {
        if (stackCentered || !modelData)
            return 0;
        const side = stackLeft ? "left" : "right";
        const inset = Math.max(0, Math.round(Theme.px(SettingsData.frameEdgeInsetForSide(modelData, side), dpr)));
        const cornerClear = Theme.px(Theme.frameRadius, dpr) + Theme.px(Theme.connectedCornerRadius, dpr);
        const bars = SettingsData.getAdjacentBarInfo(modelData, popupPosition, {
            id: "notification-popup",
            screenPreferences: [modelData.name],
            autoHide: false
        }, true);
        return Math.max(inset + cornerClear, inset + Theme.popupDistance, stackLeft ? bars.leftBar : bars.rightBar);
    }
    readonly property bool closeGapNotifications: notificationConnectedMode && SettingsData.frameCloseGaps
    readonly property string notifBarSide: {
        const pos = SettingsData.notificationPopupPosition;
        if (pos === -1)
            return "top";
        switch (pos) {
        case SettingsData.Position.Top:
            return "right";
        case SettingsData.Position.Left:
            return "left";
        case SettingsData.Position.BottomCenter:
            return "bottom";
        case SettingsData.Position.Right:
            return "right";
        case SettingsData.Position.Bottom:
            return "left";
        default:
            return "top";
        }
    }
    readonly property real popupSpacing: notificationConnectedMode ? 0 : Theme.groupedListGap
    readonly property int motionStagger: NotificationMetrics.animationsEnabled ? NotificationMetrics.stackStaggerDuration : 0
    property var popupWindows: []
    property var destroyingWindows: new Set()
    property var pendingDestroys: []
    property int destroyDelayMs: 100
    property bool _chromeSyncPending: false
    property bool _avoidLowered: false
    property bool _heldBeside: false
    property bool _syncingVisibleNotifications: false
    property var _enterQueue: []
    property var _exitQueue: []
    property real _lastEnterMs: 0
    property real _lastExitMs: 0
    readonly property real chromeReleaseTailStart: 0.90
    property Component popupComponent: null

    Connections {
        function onVisibleNotificationsChanged() {
            manager._sync(NotificationService.visibleNotifications);
        }

        target: NotificationService
    }

    Connections {
        function onPopoutChanged() {
            manager._syncActivePopout();
        }

        target: PopoutManager
    }

    mask: Region {
        regions: manager.popupWindows.map(p => p?.maskRegion ?? null).filter(r => r !== null)
    }

    Region {
        id: blurUnion
        regions: manager.blurRegions
    }

    // Screen sized and shifted by the band origin, so popups keep their screen coordinates.
    Item {
        id: cardHost
        x: -manager.bandX
        y: -manager.bandY
        width: manager.screenWidth
        height: manager.screenHeight
    }

    Timer {
        id: motionTimer
        running: false
        repeat: false
        onTriggered: manager._pumpMotion()
    }

    Timer {
        id: destroyTimer
        interval: manager.destroyDelayMs
        running: false
        repeat: false
        onTriggered: manager._processDestroyQueue()
    }

    function _processDestroyQueue() {
        if (pendingDestroys.length === 0)
            return;
        const p = pendingDestroys.shift();
        if (p && p.destroy) {
            try {
                p.destroy();
            } catch (e) {}
        }
        if (pendingDestroys.length > 0)
            destroyTimer.restart();
    }

    function _scheduleDestroy(p) {
        if (!p)
            return;
        pendingDestroys.push(p);
        if (!destroyTimer.running)
            destroyTimer.restart();
    }

    Timer {
        id: sweeper
        interval: Timing.settleLong
        running: false
        repeat: true
        onTriggered: {
            const toRemove = [];
            for (const p of manager.popupWindows) {
                if (!p) {
                    toRemove.push(p);
                    continue;
                }
                const neverMapped = !p._entryStarted && !p.surfaceReady && ++p.unmappedSweeps > 1;
                const isZombie = p.status === Component.Null || (!p.visible && !p.exiting) || (!p.notificationData && !p._isDestroying) || (!p.hasValidData && !p._isDestroying) || neverMapped;
                if (isZombie) {
                    toRemove.push(p);
                    if (p.forceExit) {
                        p.forceExit();
                    } else if (p.destroy) {
                        try {
                            p.destroy();
                        } catch (e) {}
                    }
                }
            }
            if (toRemove.length) {
                manager.popupWindows = manager.popupWindows.filter(p => toRemove.indexOf(p) === -1);
                manager._forgetQueued(toRemove);
                manager._repositionAll();
            }
            if (manager.popupWindows.length === 0)
                sweeper.stop();
        }
    }

    function _fitSettledStack() {
        if (stackSettled)
            fitBounds();
    }

    function _hasWindowFor(w) {
        return popupWindows.some(p => p && p.notificationData === w && !p._isDestroying && p.status !== Component.Null);
    }

    function _isValidWindow(p) {
        return p && p.status !== Component.Null && !p._isDestroying && p.hasValidData;
    }

    function _isLayoutWindow(p) {
        return _isValidWindow(p) && p._entryStarted && !p.exitStarted;
    }

    function _layoutWindows() {
        return popupWindows.filter(_isLayoutWindow);
    }

    function _chromeWindows() {
        return popupWindows.filter(p => _isValidWindow(p) && p.visible && p.presenting);
    }

    function _sync(newWrappers) {
        _syncingVisibleNotifications = true;
        for (const p of popupWindows.slice()) {
            if (!_isValidWindow(p) || p.exiting)
                continue;
            if (p.notificationData && newWrappers.indexOf(p.notificationData) === -1) {
                p.notificationData.removedByLimit = true;
                p.notificationData.popup = false;
            }
        }
        for (const w of newWrappers) {
            if (w && !_hasWindowFor(w) && NotificationService.isFocusedScreen(manager.modelData))
                _insertAtTop(w);
        }
        _syncingVisibleNotifications = false;
        _pumpMotion();
    }

    function _popupHeight(p) {
        return p.layoutHeight + popupSpacing;
    }

    function _insertAtTop(wrapper) {
        if (!wrapper)
            return;
        const notificationId = wrapper?.notification ? wrapper.notification.id : "";
        if (!popupComponent)
            popupComponent = Qt.createComponent("NotificationPopup.qml");
        const win = popupComponent.createObject(cardHost, {
            "notificationData": wrapper,
            "notificationId": notificationId,
            "screen": manager.modelData,
            "surface": manager
        });
        if (!win)
            return;
        if (!win.hasValidData) {
            win.destroy();
            return;
        }
        let insertIndex = 0;
        for (let i = 0; i < popupWindows.length; i++) {
            if (popupWindows[i]?.layoutPinned)
                insertIndex = i + 1;
        }
        popupWindows.splice(insertIndex, 0, win);
        win.stackShiftX = popoutAvoidShiftX;
        win.setStackPosition(_stackPositionFor(win));
        popupWindows = popupWindows.slice();
        _enterQueue.push(win);
        if (!sweeper.running)
            sweeper.start();
    }

    function _pumpMotion() {
        const now = Date.now();
        let wait = Infinity;
        while (_enterQueue.length > 0) {
            if (!_enterQueue[0].surfaceReady)
                break;
            const due = _lastEnterMs + motionStagger - now;
            if (due > 0) {
                wait = Math.min(wait, due);
                break;
            }
            _lastEnterMs = now;
            _startEntry(_enterQueue.shift());
        }
        while (_exitQueue.length > 0) {
            const due = _lastExitMs + motionStagger - now;
            if (due > 0) {
                wait = Math.min(wait, due);
                break;
            }
            _lastExitMs = now;
            _startExit(_exitQueue.shift());
        }
        if (wait === Infinity)
            return;
        motionTimer.interval = Math.max(1, Math.round(wait));
        motionTimer.restart();
    }

    function _startEntry(win) {
        if (!_isValidWindow(win) || popupWindows.indexOf(win) === -1)
            return;
        win.beginEntry();
        _repositionAll();
    }

    function _startExit(win) {
        if (!_isValidWindow(win) || popupWindows.indexOf(win) === -1)
            return;
        const collapseChrome = notificationConnectedMode && _chromeWindows().length > 1;
        win.beginExit(collapseChrome);
        _repositionAll();
    }

    function _forgetQueued(windows) {
        _enterQueue = _enterQueue.filter(w => windows.indexOf(w) === -1);
        _exitQueue = _exitQueue.filter(w => windows.indexOf(w) === -1);
    }

    function _stackPositionFor(target) {
        let currentY = _stackTop();
        for (const p of popupWindows) {
            if (p === target)
                return currentY;
            if (!_isLayoutWindow(p))
                continue;
            const gap = p.layoutPinned ? Math.max(0, p.stackTarget - currentY) : 0;
            currentY += gap + _popupHeight(p);
        }
        return currentY;
    }

    function _stackTop() {
        return topMargin + popoutAvoidOffset;
    }

    function _popoutAvoidance() {
        const none = {
            offset: 0,
            seam: false,
            sideSeam: false,
            edge: 0,
            dx: 0
        };
        const r = popoutAvoidRect;
        if (r.height <= 0)
            return none;
        // A lone exiting card keeps its slot, so the stack does not jump while it leaves.
        const layout = _layoutWindows();
        const stack = layout.length > 0 ? layout : popupWindows.filter(_isValidWindow);
        const p = stack[0];
        if (!p)
            return none;
        const x = p.getContentX(0);
        const base = p._topEdgeBase();
        const height = stack.reduce((sum, w) => sum + _popupHeight(w), 0) - popupSpacing;
        if (r.x >= x + p.alignedWidth || r.x + r.width <= x || r.y >= base + height)
            return none;
        const seam = _seamsToPopout(r, x, p.alignedWidth);
        // Connected chrome merges shapes closer than a fillet.
        const apart = Theme.popupDistance + (notificationConnectedMode ? Theme.px(Theme.connectedCornerRadius, dpr) : 0);
        const gap = seam ? 0 : apart;
        const offset = Math.max(0, Math.round(r.y + r.height + gap - base));
        const below = {
            offset: offset,
            seam: seam,
            sideSeam: false,
            edge: r.y + r.height,
            dx: 0
        };
        const fitsBelow = base + offset + height <= modelData.height - _frameEdgeInset("bottom");
        if (fitsBelow && !_heldBeside)
            return below;
        const sideSeam = _seamsBesidePopout(r, base, height);
        const sideGap = sideSeam ? 0 : apart;
        const dx = stackLeft ? r.x + r.width + sideGap - x : r.x - sideGap - (x + p.alignedWidth);
        if (x + dx < p.edgeMargin("left") || x + dx + p.alignedWidth > modelData.width - p.edgeMargin("right"))
            return fitsBelow ? below : none;
        return {
            offset: 0,
            seam: false,
            sideSeam: sideSeam,
            edge: 0,
            dx: dx
        };
    }

    // Whether a connected stack joins the popout's side instead of keeping a gap.
    function _seamsBesidePopout(r, y, height) {
        if (notifBarSide === "top" || !notificationConnectedMode || !popoutFrameOwned || !SettingsData.frameCloseGaps)
            return false;
        const margin = Theme.px(Theme.connectedCornerRadius, dpr) + Theme.connectedSurfaceRadius;
        return r.y <= y + 1 && y + height + margin <= r.y + r.height;
    }

    // Whether a connected stack joins the popout's bottom instead of keeping a gap.
    function _seamsToPopout(r, x, width) {
        if (!notificationConnectedMode || !popoutFrameOwned)
            return false;
        const margin = Theme.px(Theme.connectedCornerRadius, dpr) + Theme.connectedSurfaceRadius;
        const clearsLeft = r.x + margin <= x;
        const clearsRight = x + width + margin <= r.x + r.width;
        if (notifBarSide === "top")
            return clearsLeft && clearsRight;
        if (!SettingsData.frameCloseGaps)
            return false;
        if (stackLeft)
            return r.x <= x + 1 && clearsRight;
        return clearsLeft && x + width <= r.x + r.width + 1;
    }

    function _syncActivePopout() {
        const popout = PopoutManager.getActivePopout(modelData);
        if (popout === _activePopout)
            return;
        _heldBeside = false;
        _activePopout = popout;
    }

    function _syncHeldBeside() {
        _heldBeside = popoutAvoidShiftX !== 0;
    }

    function _repositionAll() {
        let currentY = _stackTop();
        for (const win of _layoutWindows()) {
            win.stackShiftX = popoutAvoidShiftX;
            const gap = win.layoutPinned ? Math.max(0, win.stackTarget - currentY) : 0;
            const position = currentY + gap;
            win.setStackPosition(position);
            currentY = position + _popupHeight(win);
        }
        _scheduleNotificationChromeSync();
    }

    function _scheduleNotificationChromeSync() {
        if (_chromeSyncPending)
            return;
        _chromeSyncPending = true;
        Qt.callLater(() => {
            _chromeSyncPending = false;
            _syncNotificationChromeState();
        });
    }

    function _clamp01(value) {
        return Math.max(0, Math.min(1, value));
    }

    function _clipRectFromBarSide(rect, visibleFraction) {
        const fraction = _clamp01(visibleFraction);
        const w = Math.max(0, rect.right - rect.x);
        const h = Math.max(0, rect.bottom - rect.y);

        if (notifBarSide === "right") {
            rect.x = rect.right - w * fraction;
        } else if (notifBarSide === "left") {
            rect.right = rect.x + w * fraction;
        } else if (notifBarSide === "bottom") {
            rect.y = rect.bottom - h * fraction;
        } else {
            rect.bottom = rect.y + h * fraction;
        }
        return rect;
    }

    function _popupChromeVisibleFraction(p) {
        const swipe = p.swipeReleaseProgress();
        let swipeVisible = 1;
        if (swipe > 0)
            swipeVisible = p.swipeDismissTowardEdge ? 1 - swipe : 1 - _chromeReleaseTailProgress(swipe);
        return _clamp01(Math.min(p.presentationProgress, swipeVisible));
    }

    function _popupChromeRect(p, useMotionOffset) {
        if (!p || !p.screen)
            return null;
        const x = p.getContentX();
        const y = p.getContentY();
        const w = p.alignedWidth || 0;
        const h = p.alignedHeight || 0;
        if (w <= 0 || h <= 0)
            return null;
        const rect = {
            x: x,
            y: y,
            right: x + w,
            bottom: y + h
        };

        if (p.exiting && p.chromeRelease > 0) {
            const shrink = h * _clamp01(p.chromeRelease);
            if (_stackAnchorsTop())
                rect.bottom = Math.max(rect.y, rect.bottom - shrink);
            else
                rect.y = Math.min(rect.bottom, rect.y + shrink);
        }

        if (!useMotionOffset || p.isCenterPosition)
            return rect;
        return _clipRectFromBarSide(rect, _popupChromeVisibleFraction(p));
    }

    function _chromeReleaseTailProgress(rawProgress) {
        const progress = _clamp01(rawProgress);
        if (progress <= chromeReleaseTailStart)
            return 0;
        return _clamp01((progress - chromeReleaseTailStart) / Math.max(0.001, 1 - chromeReleaseTailStart));
    }

    function _stackAnchorsTop() {
        const pos = SettingsData.notificationPopupPosition;
        return pos === -1 || pos === SettingsData.Position.Top || pos === SettingsData.Position.Left;
    }

    function _frameEdgeInset(side) {
        if (!manager.modelData)
            return 0;
        const raw = SettingsData.frameEdgeInsetForSide(manager.modelData, side);
        const dpr = CompositorService.getScreenScale(manager.modelData);
        return Math.max(0, Math.round(Theme.px(raw, dpr)));
    }

    function _closeGapChromeAnchorEdge(anchorsTop, lowered, avoid) {
        if (!closeGapNotifications || !manager.modelData)
            return null;
        if (anchorsTop) {
            if (lowered)
                return avoid.seam ? avoid.edge : null;
            return _frameEdgeInset("top") + topMargin;
        }
        return manager.modelData.height - _frameEdgeInset("bottom") - topMargin;
    }

    function _stackAnchoredChromeEdge(candidates) {
        const anchorsTop = _stackAnchorsTop();
        let edge = anchorsTop ? Infinity : -Infinity;
        for (const p of candidates) {
            const rect = _popupChromeRect(p, false);
            if (!rect)
                continue;
            if (anchorsTop && rect.y < edge)
                edge = rect.y;
            if (!anchorsTop && rect.bottom > edge)
                edge = rect.bottom;
        }
        if (edge === Infinity || edge === -Infinity)
            return null;
        return {
            anchorsTop: anchorsTop,
            edge: edge
        };
    }

    function _syncNotificationChromeState() {
        const screenName = manager.modelData?.name || "";
        if (!screenName)
            return;
        const ownerId = "notification:" + screenName;
        if (!notificationConnectedMode) {
            ConnectedModeState.releaseSurface(screenName, "notification", ownerId);
            return;
        }
        const active = _chromeWindows();
        if (active.length === 0) {
            ConnectedModeState.releaseSurface(screenName, "notification", ownerId);
            return;
        }

        let minX = Infinity;
        let minY = Infinity;
        let maxXEnd = -Infinity;
        let maxYEnd = -Infinity;
        const useMotionOffset = active.length === 1 && active[0].popupChromeMotionActive();
        for (const p of active) {
            const rect = _popupChromeRect(p, useMotionOffset);
            if (!rect)
                continue;
            if (rect.x < minX)
                minX = rect.x;
            if (rect.y < minY)
                minY = rect.y;
            if (rect.right > maxXEnd)
                maxXEnd = rect.right;
            if (rect.bottom > maxYEnd)
                maxYEnd = rect.bottom;
        }
        const stackEdge = _stackAnchoredChromeEdge(active);
        if (stackEdge !== null) {
            if (stackEdge.anchorsTop && stackEdge.edge < minY)
                minY = stackEdge.edge;
            if (!stackEdge.anchorsTop && stackEdge.edge > maxYEnd)
                maxYEnd = stackEdge.edge;
        }
        const anchorsTop = stackEdge !== null ? stackEdge.anchorsTop : _stackAnchorsTop();
        const avoid = _popoutAvoidance();
        // Follows the live cards, not the target, so the chrome stays off the bar until the stack is back.
        const liveLowered = anchorsTop && stackEdge !== null && stackEdge.edge > active[0]._topEdgeBase() + topMargin + 1;
        if (popoutAvoidOffset > 0)
            _avoidLowered = true;
        else if (!liveLowered)
            _avoidLowered = false;
        const lowered = liveLowered && _avoidLowered;
        // A side stack would be clamped across the popout to its bar edge; a centered one only clamps y.
        const shifted = notifBarSide !== "top" && (avoid.dx !== 0 || Math.abs(active[0].screenShiftX) >= 1);
        const closeGapAnchorEdge = _closeGapChromeAnchorEdge(anchorsTop, lowered || shifted, avoid);
        if (closeGapAnchorEdge !== null) {
            if (anchorsTop)
                minY = lowered || shifted ? Math.min(minY, closeGapAnchorEdge) : closeGapAnchorEdge;
            else
                maxYEnd = closeGapAnchorEdge;
        }
        if (minX === Infinity || minY === Infinity || maxXEnd <= minX || maxYEnd <= minY) {
            ConnectedModeState.releaseSurface(screenName, "notification", ownerId);
            return;
        }
        const bodyRect = {
            x: minX,
            y: minY,
            width: maxXEnd - minX,
            height: maxYEnd - minY
        };
        ConnectedModeState.claimSurface(screenName, "notification", {
            kind: "notification",
            screenName: screenName,
            phase: "open",
            visible: true,
            presented: true,
            barSide: notifBarSide,
            bodyRect: bodyRect,
            animationOffset: {
                x: 0,
                y: 0
            },
            scale: 1,
            opacity: Theme.connectedSurfaceColor.a,
            bodyX: minX,
            bodyY: minY,
            bodyW: bodyRect.width,
            bodyH: bodyRect.height,
            omitStartConnector: _notificationOmitStartConnector(lowered || shifted, avoid, active[0].getContentY()),
            omitEndConnector: _notificationOmitEndConnector(),
            detached: (notifBarSide === "top" && lowered) || shifted
        }, ownerId);
    }

    function _notificationOmitStartConnector(lowered, avoid, topY) {
        return closeGapNotifications && (SettingsData.notificationPopupPosition === SettingsData.Position.Top || SettingsData.notificationPopupPosition === SettingsData.Position.Left) && (!lowered || avoid.seam || (avoid.sideSeam && topY <= _frameEdgeInset("top") + topMargin + 1));
    }

    function _notificationOmitEndConnector() {
        return closeGapNotifications && (SettingsData.notificationPopupPosition === SettingsData.Position.Right || SettingsData.notificationPopupPosition === SettingsData.Position.Bottom);
    }

    function _onPopupChromeGeometryChanged(p) {
        if (!p || popupWindows.indexOf(p) === -1)
            return;
        _scheduleNotificationChromeSync();
    }

    function _onPopupHeightChanged(p) {
        if (!p || p._isDestroying || popupWindows.indexOf(p) === -1)
            return;
        if (!_syncingVisibleNotifications)
            _repositionAll();
    }

    function _onPopupExitRequested(p) {
        if (!p || popupWindows.indexOf(p) === -1)
            return;
        if (p.notificationData?.removedByLimit) {
            const now = Date.now();
            _lastExitMs = now;
            _lastEnterMs = now;
            _startExit(p);
            _pumpMotion();
            return;
        }
        _exitQueue.push(p);
        _pumpMotion();
    }

    function _onPopupExitFinished(p) {
        if (!p)
            return;
        const windowId = p.toString();
        if (destroyingWindows.has(windowId))
            return;
        destroyingWindows.add(windowId);
        const i = popupWindows.indexOf(p);
        if (i !== -1) {
            popupWindows.splice(i, 1);
            popupWindows = popupWindows.slice();
        }
        _forgetQueued([p]);
        if (NotificationService.releaseWrapper && p.notificationData)
            NotificationService.releaseWrapper(p.notificationData);
        _scheduleDestroy(p);
        Qt.callLater(() => destroyingWindows.delete(windowId));
        _repositionAll();
        _pumpMotion();
    }

    function cleanupAllWindows() {
        sweeper.stop();
        destroyTimer.stop();
        motionTimer.stop();
        pendingDestroys = [];
        _enterQueue = [];
        _exitQueue = [];
        for (const p of popupWindows.slice()) {
            if (p) {
                try {
                    if (p.forceExit) {
                        p.forceExit();
                    } else if (p.destroy) {
                        p.destroy();
                    }
                } catch (e) {}
            }
        }
        popupWindows = [];
        destroyingWindows.clear();
        _chromeSyncPending = false;
        _syncNotificationChromeState();
    }

    Component.onCompleted: {
        _syncActivePopout();
        _sync(NotificationService.visibleNotifications);
    }
    Component.onDestruction: {
        for (const p of popupWindows)
            p?.destroy();
        const screenName = manager.modelData?.name || "";
        if (screenName)
            ConnectedModeState.releaseSurface(screenName, "notification", "notification:" + screenName);
    }
    onRequestedBoundsChanged: Qt.callLater(_fitSettledStack)
    onStackSettledChanged: Qt.callLater(_fitSettledStack)
    onPopupSpacingChanged: _repositionAll()
    onNotificationConnectedModeChanged: _scheduleNotificationChromeSync()
    onCloseGapNotificationsChanged: _scheduleNotificationChromeSync()
    onNotifBarSideChanged: _scheduleNotificationChromeSync()
    onModelDataChanged: _scheduleNotificationChromeSync()
    onTopMarginChanged: _repositionAll()
    onPopoutAvoidOffsetChanged: _repositionAll()
    onPopoutAvoidShiftXChanged: {
        // popoutAvoidShiftX reads _heldBeside, so setting it here would be a binding loop.
        Qt.callLater(_syncHeldBeside);
        _repositionAll();
    }
    onPopoutAvoidRectChanged: _scheduleNotificationChromeSync()

    onPopupWindowsChanged: {
        if (popupWindows.length > 0 && !sweeper.running) {
            sweeper.start();
        } else if (popupWindows.length === 0 && sweeper.running) {
            sweeper.stop();
        }
    }
}
