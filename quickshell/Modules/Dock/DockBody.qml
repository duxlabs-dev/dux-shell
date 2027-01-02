pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Common
import qs.Modals.DLauncherV2
import qs.Modals.DLauncherV2.Components
import qs.Services
import qs.Widgets
import "../../Common/FluidGeometry.js" as FluidGeometry
import "../../Common/IconFolders.js" as IconFolders
import qs.Modules.SurfaceWidgets
import qs.Modules.DBar
import qs.Modules.DBar.Widgets as BarWidgets
import "../../Common/settings/DockConfig.js" as DockConfig

FocusScope {
    id: dock

    required property var hostWindow
    required property var config
    required property var modelData
    readonly property var screen: modelData
    property bool editMode: false
    property bool widgetLibraryOpen: false
    onEditModeChanged: {
        widgetLibraryOpen = false;
        if (!editMode)
            return;
        closeLauncher();
        closeExpansion();
        dockTooltip.hide();
        forceActiveFocus();
    }
    function addWidget(widgetId) {
        SettingsData.updateDockConfig(config.id, {
            widgets: config.widgets.concat([
                {
                    id: config.id + "_" + Date.now(),
                    widgetId,
                    enabled: true
                }
            ])
        });
    }
    function closeWidgetLibrary() {
        widgetLibraryOpen = false;
        forceActiveFocus();
    }
    function reorderUnits(from, to) {
        const strip = appProvider.item?.stripItem ?? null;
        const apps = strip?.items ?? [];
        const current = DockConfig.unitList(config.widgets, DockConfig.pinUnits(apps), config.order);
        const next = DockConfig.move(current, current.indexOf(from), current.indexOf(to));
        if (next === current)
            return;
        const pins = strip ? DockConfig.reorderPins(strip.pinnedApps, apps, next) : null;
        if (pins)
            strip.setPinnedApps(pins);
        SettingsData.updateDockConfig(config.id, {
            order: next
        });
    }
    function removeWidget(instanceId) {
        SettingsData.updateDockConfig(config.id, {
            widgets: config.widgets.filter(item => item.id !== instanceId)
        });
    }
    function openWidgetSettings() {
        editMode = false;
        SettingsUiState.dockHubSelection = config.id;
        PopoutService.openSettingsWithTab("dock_widgets");
    }
    property var expansionOwner: null
    property bool launcherOpen: false
    property bool _launcherClosing: false
    property real _launcherSavedPrimary: 0
    property string _launcherPendingQuery: ""
    property string _launcherPendingMode: ""
    readonly property bool dockLauncherExpanded: launcherOpen || _launcherClosing
    readonly property real _launcherTargetWidth: {
        const maxW = Math.max(240, (screen?.width ?? 1920) - dockGeometry.bodyEdgeMargin * 2 - Theme.spacingXL * 2);
        return Math.min(LauncherMetrics.sizeWidth(SettingsData.dankLauncherV2Size), maxW);
    }
    readonly property real _launcherTargetHeight: {
        const maxH = Math.max(200, (screen?.height ?? 1080) - dockGeometry.bodyEdgeMargin * 2 - Theme.spacingXL * 2);
        return Math.min(LauncherMetrics.sizeHeight(SettingsData.dankLauncherV2Size, 0, false), maxH);
    }
    readonly property real _dockLauncherProgress: {
        if (!dockLauncherExpanded)
            return 0;
        const dockCross = effectiveBarThickness;
        const launcherCross = isVertical ? _launcherTargetWidth : _launcherTargetHeight;
        const span = launcherCross - dockCross;
        if (Math.abs(span) < 1)
            return launcherOpen ? 1 : 0;
        const curCross = isVertical ? surfaceMotion.currentWidth : surfaceMotion.currentHeight;
        return Math.max(0, Math.min(1, (curCross - dockCross) / span));
    }

    function _finishLauncherClose() {
        _launcherClosing = false;
        _launcherSavedPrimary = 0;
        if (autoHide || smartAutoHideActive) {
            revealSticky = true;
            revealHold.restart();
        }
    }

    function openLauncher(query, mode) {
        if (!hasApps || !config?.enabled || usesConnectedFrameChrome || hiddenForFullscreen)
            return false;
        if (expansionOwner)
            closeExpansion();
        editMode = false;
        _launcherClosing = false;
        _launcherPendingQuery = query || "";
        _launcherPendingMode = mode || "";
        if (launcherOpen) {
            launcherLoader.item?.openSession(true);
            return true;
        }
        _launcherSavedPrimary = dockBackground.targetPrimary;
        ModalManager.closeAllModalsExcept(null);
        PopoutManager.closeAllPopouts();
        TrayMenuManager.closeAllMenus();
        launcherOpen = true;
        return true;
    }

    function closeLauncher() {
        if (!launcherOpen)
            return;
        launcherLoader.item?.closeTransientUi?.();
        _launcherClosing = true;
        launcherOpen = false;
        if (!surfaceMotion.running)
            _finishLauncherClose();
    }

    Connections {
        target: ModalManager
        function onCloseAllModalsExcept() {
            if (dock.launcherOpen)
                dock.closeLauncher();
        }
    }

    onHiddenForFullscreenChanged: if (hiddenForFullscreen && launcherOpen) closeLauncher()
    on_ModalRetractActiveChanged: if (_modalRetractActive && launcherOpen) closeLauncher()

    readonly property string chromeOwnerId: dockLease.claimId
    readonly property real expansionExtent: expansionOwner ? Math.min(320, (isVertical ? screen.width : screen.height) / 2) : 0
    readonly property real effectiveBarThickness: DockConfig.effectiveThickness(config)
    readonly property real widgetThickness: config.iconSize
    // Bar widgets size off bar metrics, so hand them the bar thickness matching the dock icon size.
    readonly property var widgetConfig: Object.assign({}, config, {
        fontScale: (config.iconSize / 40) * Theme.fontSizeMedium / Theme.barTextSize(widgetThickness),
        iconScale: 1.6
    })
    property alias axis: dockAxis
    property var clockButtonRef: null
    property var controlCenterButtonRef: null
    property var systemUpdateButtonRef: null
    readonly property bool interactionActive: editMode || expansionOwner !== null || widgetStrip.interactionActive || (appProvider.item?.interactionActive ?? false)

    function revealWidgetItem(item) {
        revealSticky = true;
        revealHold.restart();
        if (item)
            widgetStrip.revealItem(item);
    }
    function openExpansion(item) {
        if (!item?.attachedContent)
            return false;
        if (launcherOpen)
            closeLauncher();
        if (expansionOwner === item) {
            closeExpansion();
            return true;
        }
        expansionOwner = item;
        item.forceActiveFocus();
        return true;
    }
    function closeExpansion() {
        const owner = expansionOwner;
        expansionOwner = null;
        owner?.forceActiveFocus();
    }
    Keys.onEscapePressed: event => {
        if (launcherOpen)
            closeLauncher();
        else if (expansionOwner)
            closeExpansion();
        else
            editMode = false;
        event.accepted = true;
    }
    onConfigChanged: {
        if (expansionOwner && !config.widgets.some(item => item.enabled !== false && item.id === expansionOwner.widgetInstanceId))
            closeExpansion();
        if (!config?.enabled && launcherOpen)
            closeLauncher();
    }
    AxisContext {
        id: dockAxis
        edge: dock.connectedBarSide
    }
    // Widget pills fill the content lane exactly, so nothing overhangs the padding.
    SurfaceContext {
        id: widgetContext
        kind: "dock"
        host: dock
        config: dock.widgetConfig
        thickness: dock.widgetThickness
    }
    SurfaceWidgetFactory {
        id: widgetFactory
        surfaceContext: widgetContext
    }

    Loader {
        id: appProvider
        readonly property var widget: dock.config.widgets.find(item => item.widgetId === "appsDock" && item.enabled !== false) ?? null
        active: widget !== null
        visible: false
        sourceComponent: BarWidgets.AppsDock {
            surfaceContext: widgetContext
            widgetData: appProvider.widget
            barConfig: dock.config
            parentScreen: dock.screen
            axis: dock.axis
            barThickness: dock.widgetThickness
            widgetThickness: dock.widgetThickness
            renderItems: false
            mixedStrip: widgetStrip
        }
    }

    property var contextMenu
    property var trashContextMenu

    readonly property real primaryStartInset: {
        if (isVertical && config.mode === "taskbar")
            return 0;
        return Math.max(config.mode === "taskbar" ? 0 : dockGeometry.frameInset, SettingsData.taskbarInsetForEdge(screen, isVertical ? "top" : "left"));
    }
    readonly property real primaryEndInset: {
        if (isVertical && config.mode === "taskbar")
            return 0;
        return Math.max(config.mode === "taskbar" ? 0 : dockGeometry.frameInset, SettingsData.taskbarInsetForEdge(screen, isVertical ? "bottom" : "right"));
    }
    readonly property real availablePrimary: Math.max(0, (isVertical ? height : width) - (dockGeometry.margin + (usesConnectedFrameChrome ? 0 : borderThickness) + notchRadius) * 2 - primaryStartInset - primaryEndInset)
    readonly property var shapeTarget: ({
            width: dockBackground.targetWidth,
            height: dockBackground.targetHeight,
            offsetAlong: 0,
            offsetCross: 0,
            topLeftRadius: surfaceTopLeftRadius,
            topRightRadius: surfaceTopRightRadius,
            bottomLeftRadius: surfaceBottomLeftRadius,
            bottomRightRadius: surfaceBottomRightRadius
        })
    onShapeTargetChanged: surfaceMotion.setTarget(shapeTarget)
    readonly property bool slideRunning: slideXSpring.running || slideYSpring.running
    readonly property bool motionRunning: surfaceMotion.running || slideRunning
    VectorSpringMotion {
        id: surfaceMotion
        enabled: dock.visible
        stiffness: dock.slideSpringParams.stiffness
        // Intentionally critically damp dock resize regardless of springBounce so icon strips never overshoot and shiver.
        damping: Math.max(dock.slideSpringParams.damping, 2 * Math.sqrt(dock.slideSpringParams.stiffness))
        Component.onCompleted: snapTo(dock.shapeTarget)
        onRunningChanged: {
            if (!running && !dock.launcherOpen && dock._launcherClosing)
                dock._finishLauncherClose();
            dockChromeSync.schedule();
        }
    }
    readonly property bool isVertical: dock.config.position === SettingsData.Position.Left || dock.config.position === SettingsData.Position.Right

    readonly property bool smartAutoHideActive: dock.config.smartAutoHide && CompositorService.supportsSmartDock
    property bool autoHide: dock.config.autoHide || smartAutoHideActive
    property real backgroundTransparency: SettingsData.barTransparency(dock.config)
    property bool groupByApp: dock.config.groupByApp
    readonly property bool notch: SettingsData.dockUsesNotch(dock.screen, dock.config)
    readonly property bool edgeAttached: usesConnectedFrameChrome || notch
    readonly property real notchRadius: notch ? Math.floor(Math.min(Theme.windowRadius, effectiveBarThickness / 2)) : 0
    readonly property real hoverPad: Math.max(dock.config.spacing, notchRadius)
    readonly property bool atFarEdge: dock.config.position === SettingsData.Position.Bottom || dock.config.position === SettingsData.Position.Right
    onNotchChanged: Qt.callLater(() => surfaceMotion.snapTo(dock.shapeTarget))
    readonly property int borderThickness: dock.config.borderEnabled && !notch ? dock.config.borderThickness : 0
    readonly property color borderColor: {
        const opacity = dock.config.borderOpacity;
        switch (dock.config.borderColor) {
        case "secondary":
            return Theme.withAlpha(Theme.secondary, opacity);
        case "primary":
            return Theme.withAlpha(Theme.primary, opacity);
        default:
            return Theme.withAlpha(Theme.surfaceText, opacity);
        }
    }
    // The border sits outside the body. An opaque one needs no blur under it.
    readonly property int blurredBorder: !edgeAttached && borderColor.a > 0 && borderColor.a < 1 ? borderThickness : 0
    readonly property string connectedBarSide: dock.config.position === SettingsData.Position.Top ? "top" : dock.config.position === SettingsData.Position.Bottom ? "bottom" : dock.config.position === SettingsData.Position.Left ? "left" : "right"
    readonly property bool frameDockExclusionActive: dockGeometry.frameExclusionActive
    readonly property real connectedJoinInset: dockGeometry.connectedJoinInset
    readonly property real dockFrameInset: dockGeometry.frameInset
    readonly property real animatedSurfaceRadius: Math.max(0, surfaceMotion.currentTopLeftRadius, surfaceMotion.currentTopRightRadius, surfaceMotion.currentBottomLeftRadius, surfaceMotion.currentBottomRightRadius)
    onAnimatedSurfaceRadiusChanged: dockChromeSync.schedule()
    readonly property real surfaceRadius: config.mode === "taskbar" ? (usesConnectedFrameChrome ? Theme.connectedSurfaceRadius : 0) : Theme.windowRadius
    readonly property color surfaceColor: usesConnectedFrameChrome ? Theme.connectedSurfaceColor : Theme.withAlpha(Theme.hostSurface, backgroundTransparency)
    readonly property real surfaceTopLeftRadius: edgeAttached && (dock.config.position === SettingsData.Position.Top || dock.config.position === SettingsData.Position.Left) ? 0 : surfaceRadius
    readonly property real surfaceTopRightRadius: edgeAttached && (dock.config.position === SettingsData.Position.Top || dock.config.position === SettingsData.Position.Right) ? 0 : surfaceRadius
    readonly property real surfaceBottomLeftRadius: edgeAttached && (dock.config.position === SettingsData.Position.Bottom || dock.config.position === SettingsData.Position.Left) ? 0 : surfaceRadius
    readonly property real surfaceBottomRightRadius: edgeAttached && (dock.config.position === SettingsData.Position.Bottom || dock.config.position === SettingsData.Position.Right) ? 0 : surfaceRadius
    readonly property real horizontalConnectorExtent: usesConnectedFrameChrome && !isVertical ? Theme.connectedCornerRadius : 0
    readonly property real verticalConnectorExtent: usesConnectedFrameChrome && isVertical ? Theme.connectedCornerRadius : 0

    readonly property bool hasApps: widgetStrip.preferredLength > 0

    readonly property real effectiveBarHeight: dockGeometry.visualThickness

    readonly property real barSpacing: ShellLayout.dockAdjacentThickness(screen, connectedBarSide)

    readonly property real adjacentTopBarHeight: isVertical && !autoHide ? ShellLayout.dockAdjacentThickness(screen, "top") : 0
    readonly property real adjacentLeftBarWidth: !isVertical && !autoHide ? ShellLayout.dockAdjacentThickness(screen, "left") : 0

    readonly property real dockMargin: dock.config.margin
    readonly property real effectiveDockMargin: dockGeometry.effectiveMargin
    readonly property real joinedEdgeMargin: dockGeometry.joinedEdgeMargin
    readonly property real _dpr: (dock.screen && dock.screen.devicePixelRatio) ? dock.screen.devicePixelRatio : 1
    readonly property real screenScale: CompositorService.getScreenScale(dock.screen)
    DockGeometry {
        id: dockGeometry

        screen: dock.screen || dock.modelData
        edge: dock.connectedBarSide
        dockVisible: dock.visible
        autoHide: dock.autoHide
        thickness: dock.effectiveBarThickness + dock.expansionExtent
        reserveThickness: dock.effectiveBarThickness
        overlay: dock.config.useOverlayLayer
        borderThickness: dock.borderThickness
        exclusiveOffset: dock.config.mode === "taskbar" ? 0 : dock.config.bottomGap
        margin: dock.config.mode === "taskbar" || dock.notch ? 0 : dock.config.margin
        barSpacing: dock.barSpacing
        dpr: dock._dpr
    }

    // Dock window origin in screen-relative coordinates (FrameWindow space).
    function _dockWindowOriginX() {
        if (!dock.isVertical)
            return 0;
        if (dock.config.position === SettingsData.Position.Right)
            return (dock.screen ? dock.screen.width : 0) - dock.width;
        return 0;
    }
    function _dockWindowOriginY() {
        if (dock.isVertical)
            return 0;
        if (dock.config.position === SettingsData.Position.Bottom)
            return (dock.screen ? dock.screen.height : 0) - dock.height;
        return 0;
    }

    readonly property string _dockScreenName: dock.modelData ? dock.modelData.name : (dock.screen ? dock.screen.name : "")
    readonly property bool usesConnectedFrameChrome: !dock.config.useOverlayLayer && CompositorService.usesConnectedFrameChromeForScreen(dock._dockScreenName)
    readonly property bool usesOverlayLayer: CompositorService.framePeerSurfacesUseOverlayForScreen(dock._dockScreenName) || dock.config.useOverlayLayer
    readonly property bool fullscreenOnScreen: CompositorService.fullscreenToplevelOnScreen(dock._dockScreenName)
    readonly property bool hiddenForFullscreen: usesOverlayLayer && fullscreenOnScreen && !dock.config.showOnFullscreen
    readonly property bool geometryReady: dock.width > 0 && dock.height > 0 && dockBackground.width > 0 && dockBackground.height > 0

    readonly property rect surfaceBounds: Qt.rect(_dockWindowOriginX() + dockBackground.x + dockContainer.x + dockMouseArea.x + dockCore.x + dockSlide.x, _dockWindowOriginY() + dockBackground.y + dockContainer.y + dockMouseArea.y + dockCore.y + dockSlide.y, dockBackground.width, dockBackground.height)

    function _syncDockChromeState() {
        const currentDockId = dock.config?.id ?? "";
        if (dockLease.dockId !== currentDockId) {
            dockLease.release();
            dockLease.dockId = currentDockId;
        }
        const presented = dock.geometryReady && !(dock.usesConnectedFrameChrome && dock._switchingPosition) && (hostWindow?.visible ?? true) && (dock.reveal || dock.slideRunning) && dock.hasApps && !dock._launcherMorphActive;
        const phase = !presented ? "hidden" : ((!dock.reveal && dock.slideRunning) ? "closing" : (dock.slideRunning ? "opening" : "open"));
        const bodyX = dock._dockWindowOriginX() + dockBackground.x + dockContainer.x + dockMouseArea.x + dockCore.x;
        const bodyY = dock._dockWindowOriginY() + dockBackground.y + dockContainer.y + dockMouseArea.y + dockCore.y;
        const bodyW = dock.hasApps ? dockBackground.width : 0;
        const bodyH = dock.hasApps ? dockBackground.height : 0;
        dockLease.publish({
            "kind": "dock",
            "screenName": dock._dockScreenName,
            "phase": phase,
            "visible": presented,
            "presented": presented,
            "reveal": presented,
            "barSide": dock.connectedBarSide,
            "bodyRect": {
                "x": bodyX,
                "y": bodyY,
                "width": bodyW,
                "height": bodyH
            },
            "animationOffset": {
                "x": dockSlide.x,
                "y": dockSlide.y
            },
            "scale": 1,
            "surfaceRadius": dock.animatedSurfaceRadius,
            "opacity": Theme.connectedSurfaceColor.a,
            "bodyX": bodyX,
            "bodyY": bodyY,
            "bodyW": bodyW,
            "bodyH": bodyH,
            "slideX": dockSlide.x,
            "slideY": dockSlide.y
        });
    }

    function _syncDockSlide() {
        if (!dock._dockScreenName || !dock.usesConnectedFrameChrome)
            return;
        dockLease.updateAnim(dockSlide.x, dockSlide.y);
    }

    ConnectedSurfaceLease {
        id: dockLease
        property string dockId: dock.config?.id ?? ""
        property bool superseded: false
        claimPrefix: "dock"
        slot: ConnectedModeState.surfaceSlot("dock", dockId)
        screenName: dock._dockScreenName
        enabled: dock.usesConnectedFrameChrome
        active: dock.hasApps
        isCurrentOwner: name => {
            const owner = ConnectedModeState.surfaceOwnerId(name, slot);
            if (claimId && owner && owner !== claimId)
                superseded = true;
            return !superseded;
        }
        onRecoveryRequested: dockChromeSync.schedule()
    }

    DeferredAction {
        id: dockChromeSync
        onTriggered: dock._syncDockChromeState()
    }

    onSlideRunningChanged: {
        dock._syncDockChromeState();
        if (!slideRunning)
            dock.showTooltipForHoveredButton();
    }

    readonly property var slideSpringParams: Theme.springPreset(dock.usesConnectedFrameChrome ? "defaultSpatial" : "fastSpatial")

    SpringMotion {
        id: slideXSpring
        positionEpsilon: 0.05
        velocityEpsilon: 0.05
        stiffness: dock.slideSpringParams.stiffness
        damping: dock.slideSpringParams.damping
        value: dockSlide.targetX
    }

    SpringMotion {
        id: slideYSpring
        positionEpsilon: 0.05
        velocityEpsilon: 0.05
        stiffness: dock.slideSpringParams.stiffness
        damping: dock.slideSpringParams.damping
        value: dockSlide.targetY
    }

    property bool contextMenuOpen: !!(widgetStrip.interactionActive || (dock.contextMenu && dock.contextMenu.visible && dock.contextMenu.surfaceContext?.host === dock) || (dock.trashContextMenu && dock.trashContextMenu.visible && dock.trashContextMenu.surfaceContext?.host === dock))
    property bool revealSticky: false

    readonly property bool shouldHideForWindows: {
        if (!smartAutoHideActive)
            return false;
        CompositorService.windowStateRevision;
        return CompositorService.windowsOverlapDock(dock.modelData?.name ?? "", dock.config.position, dockGeometry.motionThickness, dock.screen?.width ?? 0, dock.screen?.height ?? 0);
    }

    Timer {
        id: revealHold
        interval: Timing.settle
        repeat: false
        onTriggered: dock.revealSticky = false
    }

    // Flip `reveal` false when a modal claims this edge; reuses the slide animation
    readonly property bool _modalRetractActive: {
        if (!dock._dockScreenName)
            return false;
        return ConnectedModeState.dockRetractActiveForSide(dock._dockScreenName, dock.connectedBarSide);
    }

    // Launcher morphing from this edge keeps the dock anchored while hiding its duplicate chrome and cross-fading icons in lockstep with the morph spring.
    readonly property bool _launcherMorphActive: {
        if (!dock._dockScreenName)
            return false;
        return ConnectedModeState.dockMorphActiveForSide(dock._dockScreenName, dock.connectedBarSide, dockLease.claimId);
    }
    readonly property real _launcherMorphProgress: {
        if (!dock._launcherMorphActive)
            return 0;
        return ConnectedModeState.dockMorphProgressForSide(dock._dockScreenName, dock.connectedBarSide, dockLease.claimId);
    }
    // Reclaim the FrameWindow dock silhouette synchronously when morph ends so there is no blank handoff frame.
    on_LauncherMorphActiveChanged: {
        if (!_launcherMorphActive) {
            if (autoHide || smartAutoHideActive) {
                revealSticky = true;
                revealHold.restart();
            }
            dock._syncDockChromeState();
        } else {
            dockChromeSync.schedule();
        }
    }

    property bool startupRevealDone: false

    Timer {
        id: startupRevealTimer
        interval: Timing.settle
        running: true
        onTriggered: dock.startupRevealDone = true
    }

    readonly property bool overviewReveal: dock.config.openOnOverview && CompositorService.overviewActiveForScreen(dock._dockScreenName)
    readonly property bool windowPreviewOpen: appProvider.item?.stripItem?.previewOpen ?? false
    property var _activePopout: null
    readonly property bool popoutPinsReveal: dock.config.widgetExpansion === "inline" && !!(_activePopout?.sourceDock === dock && _activePopout?.shouldBeVisible)

    function _syncActivePopout() {
        _activePopout = PopoutManager.currentPopoutsByScreen[dock._dockScreenName] ?? null;
    }

    Connections {
        target: PopoutManager
        function onPopoutChanged() {
            dock._syncActivePopout();
        }
    }

    readonly property bool pointerInside: dockMouseArea.containsMouse || revealStrip.containsMouse
    onPointerInsideChanged: {
        if (pointerInside) {
            revealSticky = true;
            revealHold.stop();
        } else if (autoHide && !contextMenuOpen) {
            revealHold.restart();
        }
    }

    readonly property bool hoverOrActive: dock.pointerInside || dock.interactionActive || contextMenuOpen || revealSticky || windowPreviewOpen || popoutPinsReveal
    property bool _overviewSnapPending: false

    onOverviewRevealChanged: _overviewSnapPending = overviewReveal && usesConnectedFrameChrome && !reveal && !_modalRetractActive

    property bool reveal: {
        if ((!startupRevealDone && !overviewReveal) || !dock.geometryReady || !(hostWindow?.visible ?? true))
            return false;

        if (_modalRetractActive)
            return false;

        if (overviewReveal)
            return true;

        if (hiddenForFullscreen || !dock.config.enabled)
            return false;

        if (_launcherMorphActive || dockLauncherExpanded)
            return true;

        if (smartAutoHideActive)
            return !shouldHideForWindows || hoverOrActive;

        return !autoHide || hoverOrActive;
    }

    onContextMenuOpenChanged: {
        if (!contextMenuOpen && autoHide && !dock.pointerInside) {
            revealSticky = true;
            revealHold.restart();
        }
    }

    onWindowPreviewOpenChanged: {
        if (!windowPreviewOpen && autoHide && !dock.pointerInside) {
            revealSticky = true;
            revealHold.restart();
        }
    }

    Component.onCompleted: {
        dockChromeSync.schedule();
        dock._syncActivePopout();
    }
    Component.onDestruction: {
        dockChromeSync.cancel();
        dockLease.release();
    }

    on_DockScreenNameChanged: {
        dockChromeSync.schedule();
        dock._syncActivePopout();
    }
    onRevealChanged: {
        if (!reveal)
            editMode = false;
        dockChromeSync.schedule();
        if (!reveal) {
            dockTooltip.hide();
            return;
        }
        Qt.callLater(dock.showTooltipForHoveredButton);
    }
    onHoveredButtonChanged: showTooltipForHoveredButton()
    onWidthChanged: dock._syncDockChromeState()
    onHeightChanged: dock._syncDockChromeState()
    onVisibleChanged: {
        if (!visible && _launcherClosing)
            _finishLauncherClose();
        dock._syncDockChromeState();
    }
    onHasAppsChanged: dock._syncDockChromeState()
    property bool _switchingPosition: false

    onConnectedBarSideChanged: {
        dock._switchingPosition = true;
        if (dock.usesConnectedFrameChrome)
            dock._syncDockChromeState();
        slideXSpring.snapTo(dock.isVertical ? dockSlide.targetX : 0);
        slideYSpring.snapTo(!dock.isVertical ? dockSlide.targetY : 0);
        dockChromeSync.schedule();
        Qt.callLater(() => {
            if (dock.notch || dock.usesConnectedFrameChrome)
                surfaceMotion.snapTo(dock.shapeTarget);
            dock._switchingPosition = false;
            if (dock.usesConnectedFrameChrome)
                dock._syncDockChromeState();
        });
    }
    onUsesConnectedFrameChromeChanged: {
        if (usesConnectedFrameChrome && launcherOpen)
            closeLauncher();
        dock._syncDockChromeState();
    }

    Connections {
        target: BarWidgetService
        function onDockEditRequested(dockId) {
            if (dockId === dock.config.id)
                dock.editMode = true;
        }
    }

    readonly property bool settingsConnectedFrameModeActive: SettingsData.connectedFrameModeActive

    onSettingsConnectedFrameModeActiveChanged: {
        dock._syncDockChromeState();
    }

    readonly property real dockReserveZone: dockGeometry.reserveZone
    readonly property bool shouldReserveDockSpace: dock.config.enabled && dockGeometry.shouldReserveSpace

    readonly property real surfaceExclusiveZone: {
        if (!dock.shouldReserveDockSpace)
            return -1;
        if (dock.frameDockExclusionActive)
            return -1;
        return dock.dockReserveZone;
    }

    readonly property real restHeadroom: Math.ceil(dock.config.iconSize * 0.35)
    // Reach of a fully magnified icon past the dock edge, with its hover bounce of a fifth of the icon.
    property real animationHeadroom: dock.config.magnification ? Math.max(restHeadroom, Math.ceil(dock.config.iconSize * (widgetStrip.maxMagnification * 1.2 - 1) - dock.config.spacing)) : restHeadroom
    readonly property real stripOverflow: animationHeadroom + dock.config.spacing

    readonly property real _baseImplicitWidth: Theme.px(dockGeometry.surfaceThickness + dock.config.iconSize * 0.3, _dpr) + animationHeadroom
    readonly property real _baseImplicitHeight: Theme.px(dockGeometry.surfaceThickness + dock.config.iconSize * 0.3, _dpr) + animationHeadroom
    readonly property real surfaceImplicitWidth: isVertical ? (dockLauncherExpanded ? (screen?.width ?? _baseImplicitWidth) : _baseImplicitWidth) : 0
    readonly property real surfaceImplicitHeight: !isVertical ? (dockLauncherExpanded ? (screen?.height ?? _baseImplicitHeight) : _baseImplicitHeight) : 0

    readonly property real blurX: dockBackground.x + dockContainer.x + dockMouseArea.x + dockCore.x + dockSlide.x - blurredBorder
    readonly property real blurY: dockBackground.y + dockContainer.y + dockMouseArea.y + dockCore.y + dockSlide.y - blurredBorder
    readonly property real blurWidth: dock.hasApps && (dock.reveal || dock.slideRunning) ? dockBackground.width + blurredBorder * 2 : 0
    readonly property real blurHeight: dock.hasApps && (dock.reveal || dock.slideRunning) ? dockBackground.height + blurredBorder * 2 : 0
    readonly property real blurRadius: dock.animatedSurfaceRadius + blurredBorder
    readonly property real iconBlurOriginX: blurX + blurredBorder - dockBackground.x + widgetStrip.x
    readonly property real iconBlurOriginY: blurY + blurredBorder - dockBackground.y + widgetStrip.y
    readonly property real iconTileAlpha: IconFolders.tileAlpha(SettingsData.resolveIconTheme(), SettingsData.iconAppStyle, SettingsData.iconFinishStrength)
    readonly property real iconBackdropAlpha: editMode ? Theme.scrimAlpha : 0
    property var iconBlurRegions: []
    readonly property Region iconBlurRegion: Region {
        regions: dock.iconBlurRegions.concat([stripClip])
    }

    Region {
        id: stripClip
        readonly property rect bounds: widgetStrip.clipRect
        readonly property bool clipped: bounds.width > 0

        intersection: Intersection.Intersect
        x: clipped ? Math.round(dock.iconBlurOriginX + bounds.x) : 0
        y: clipped ? Math.round(dock.iconBlurOriginY + bounds.y) : 0
        width: clipped ? Math.round(bounds.width) : dock.width
        height: clipped ? Math.round(bounds.height) : dock.height
    }

    // A magnified tile sticks out of the dock, where only its own fill is painted. One too faint to be masked is left
    // out, or it would turn the rule off for the dock too.
    BlurMask {
        targetWindow: dock.hostWindow
        fillAlpha: dock.config.magnification && !dock.usesConnectedFrameChrome && dock.surfaceColor.a < 1 && widgetStrip.blurSlots.length > 0 && BlurService.maskThreshold(dock.iconTileAlpha, dock.iconBackdropAlpha, 0) > 0 ? dock.iconTileAlpha : 1
        backdropAlpha: dock.iconBackdropAlpha
    }

    Instantiator {
        active: !dock.usesConnectedFrameChrome
        model: ScriptModel {
            values: widgetStrip.blurSlots
        }
        onObjectAdded: (index, region) => dock.iconBlurRegions = dock.iconBlurRegions.concat([region])
        onObjectRemoved: (index, region) => dock.iconBlurRegions = dock.iconBlurRegions.filter(other => other !== region)

        BlurRegion {
            required property var modelData
            readonly property rect tileRect: modelData ? modelData.blurRect : Qt.rect(0, 0, 0, 0)
            readonly property bool shown: dock.blurWidth > 0 && tileRect.width > 0

            targetWindow: dock.hostWindow
            fillAlpha: dock.iconTileAlpha
            backdropAlpha: dock.iconBackdropAlpha
            x: Math.round(dock.iconBlurOriginX + tileRect.x)
            y: Math.round(dock.iconBlurOriginY + tileRect.y)
            width: shown ? Math.round(tileRect.width) : 0
            height: shown ? Math.round(tileRect.height) : 0
            radius: shown ? Math.round(modelData.blurRadius) : 0
        }
    }

    Item {
        id: maskItem
        visible: false
        readonly property bool expanded: dock.reveal
        readonly property bool chrome: dock.usesConnectedFrameChrome
        readonly property bool atEndEdge: dock.config.position === SettingsData.Position.Bottom || dock.config.position === SettingsData.Position.Right
        // Not animationHeadroom: a taller band would take clicks meant for the window behind.
        readonly property real innerReach: borderThickness + restHeadroom
        readonly property real bodyX: dockBackground.x + dockContainer.x + dockMouseArea.x + dockCore.x + dockSlide.x
        readonly property real bodyY: dockBackground.y + dockContainer.y + dockMouseArea.y + dockCore.y + dockSlide.y
        x: {
            if (chrome) {
                const baseX = dockCore.x + dockMouseArea.x;
                if (isVertical && atEndEdge)
                    return baseX - (expanded ? restHeadroom + borderThickness + dock.horizontalConnectorExtent : 0);
                return baseX - (expanded ? borderThickness + dock.horizontalConnectorExtent : 0);
            }
            if (!isVertical)
                return dockCore.x + dockMouseArea.x - (expanded ? borderThickness : 0);
            if (!atEndEdge)
                return 0;
            return expanded ? Math.min(bodyX - innerReach, dock.width - 1) : dock.width - 1;
        }
        y: {
            if (chrome) {
                const baseY = dockCore.y + dockMouseArea.y;
                if (!isVertical && atEndEdge)
                    return baseY - (expanded ? restHeadroom + borderThickness + dock.verticalConnectorExtent : 0);
                return baseY - (expanded ? borderThickness + dock.verticalConnectorExtent : 0);
            }
            if (isVertical)
                return dockCore.y + dockMouseArea.y - (expanded ? borderThickness : 0);
            if (!atEndEdge)
                return 0;
            return expanded ? Math.min(bodyY - innerReach, dock.height - 1) : dock.height - 1;
        }
        width: {
            if (dock.hiddenForFullscreen && !expanded)
                return 0;
            if (chrome)
                return dockMouseArea.width + (isVertical && expanded ? restHeadroom : 0) + (expanded ? borderThickness * 2 + dock.horizontalConnectorExtent * 2 : 0);
            if (!isVertical)
                return dockMouseArea.width + (expanded ? borderThickness * 2 : 0);
            if (!expanded)
                return 1;
            return atEndEdge ? dock.width - x : Math.max(bodyX + dockBackground.width + innerReach, 1);
        }
        height: {
            if (dock.hiddenForFullscreen && !expanded)
                return 0;
            if (chrome)
                return dockMouseArea.height + (!isVertical && expanded ? restHeadroom : 0) + (expanded ? borderThickness * 2 + dock.verticalConnectorExtent * 2 : 0);
            if (isVertical)
                return dockMouseArea.height + (expanded ? borderThickness * 2 : 0);
            if (!expanded)
                return 1;
            return atEndEdge ? dock.height - y : Math.max(bodyY + dockBackground.height + innerReach, 1);
        }
    }

    readonly property alias inputMaskItem: maskItem
    readonly property alias revealMaskItem: revealStrip

    readonly property var hoveredButton: widgetStrip.hoveredButton
    readonly property real hoveredButtonOffset: dock.hoveredButton?.hoverAnimOffset ?? 0
    onHoveredButtonOffsetChanged: {
        if (dockTooltip.shown && dock.config.magnification)
            showTooltipForHoveredButton();
    }

    DTooltip {
        id: dockTooltip
        targetScreen: dock.screen
        persistent: dock.config.enabled && (dock.hostWindow?.visible ?? false) && !dock.fullscreenOnScreen
    }

    function showTooltipForHoveredButton() {
        if (dock.editMode || !dock.hoveredButton || dock.hoveredButton.showsWindowPreview || !dock.reveal || dock.slideRunning) {
            dockTooltip.hide();
            return;
        }

        const btnW = dock.hoveredButton.width;
        const btnH = dock.hoveredButton.height;
        const buttonCenter = dock.hoveredButton.mapToItem(null, btnW / 2, btnH / 2);
        const tooltipText = dock.hoveredButton.tooltipText || "";
        if (!tooltipText) {
            dockTooltip.hide();
            return;
        }

        const gap = Theme.spacingS;
        const bgMargin = dockGeometry.bodyEdgeMargin;
        const magnificationScale = dock.config.magnification ? Math.max(1.05, Math.min(2.0, (dock.config.magnificationScale ?? 130) / 100)) : 1.0;
        const magnificationOverhang = ((dock.isVertical ? btnW : btnH) + Math.abs(dock.hoveredButtonOffset)) * (magnificationScale - 1.0);

        if (!dock.isVertical) {
            const isBottom = dock.config.position === SettingsData.Position.Bottom;
            const screenHeight = dock.screen ? dock.screen.height : 0;
            const tooltipX = buttonCenter.x + adjacentLeftBarWidth;
            const tooltipHeight = dockTooltip.tooltipHeight;
            const totalFromEdge = bgMargin + dockBackground.height + dock.borderThickness + gap + magnificationOverhang;
            const screenRelativeY = isBottom ? (screenHeight - totalFromEdge - tooltipHeight) : totalFromEdge;
            dockTooltip.show(tooltipText, tooltipX, screenRelativeY, dock.screen, false, false);
            return;
        }

        const isLeft = dock.config.position === SettingsData.Position.Left;
        const screenWidth = dock.screen ? dock.screen.width : 0;
        const totalFromEdge = bgMargin + dockBackground.width + dock.borderThickness + gap + magnificationOverhang;
        const tooltipX = isLeft ? totalFromEdge : (screenWidth - totalFromEdge);
        const screenRelativeY = buttonCenter.y + adjacentTopBarHeight;
        dockTooltip.show(tooltipText, tooltipX, screenRelativeY, dock.screen, isLeft, !isLeft);
    }

    MouseArea {
        anchors.fill: parent
        enabled: dock.launcherOpen
        visible: dock.launcherOpen
        onClicked: dock.closeLauncher()
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.withAlpha(Theme.backdropColor, Theme.scrimAlpha)
        opacity: dock.editMode ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: dock.editMode = false
        }
    }

    // Keep the outer ends interactive after reveal so the pointer can travel along the edge to the dock.
    MouseArea {
        id: revealStrip
        readonly property real available: Math.max(0, (dock.isVertical ? dock.height : dock.width) - dock.primaryStartInset - dock.primaryEndInset)
        readonly property real span: {
            if (!visible || !dock.screen)
                return 0;
            const length = dock.isVertical ? dockMouseArea.height : dockMouseArea.width;
            const screenLength = dock.isVertical ? dock.screen.height : dock.screen.width;
            return DockConfig.revealLength(dock.config.revealArea, length, screenLength, available);
        }
        readonly property real start: Math.round(dock.primaryStartInset + (available - span) / 2)
        visible: dock.config.revealArea !== "dock" && dock.config.enabled && dock.autoHide
                 && (!dock.smartAutoHideActive || dock.shouldHideForWindows)
                 && dock.geometryReady && dock.startupRevealDone && !dock.hiddenForFullscreen && !dock._modalRetractActive
                 && !dock.editMode && !dock.launcherOpen && !dock.overviewReveal
        x: dock.isVertical ? (dock.atFarEdge ? dock.width - width : 0) : start
        y: dock.isVertical ? start : (dock.atFarEdge ? dock.height - height : 0)
        width: dock.isVertical ? 1 : span
        height: dock.isVertical ? span : 1
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
    }

    Item {
        id: dockCore
        anchors.fill: parent
        x: isVertical && dock.config.position === SettingsData.Position.Right ? animationHeadroom : 0
        y: !isVertical && dock.config.position === SettingsData.Position.Bottom ? animationHeadroom : 0

        MouseArea {
            id: dockMouseArea
            property var currentScreen: modelData ? modelData : dock.screen
            property real screenWidth: currentScreen ? currentScreen.width : 1920
            property real screenHeight: currentScreen ? currentScreen.height : 1080
            property real maxDockWidth: screenWidth * 0.98
            property real maxDockHeight: screenHeight * 0.98

            height: {
                if (dock.isVertical) {
                    const h = dockBackground.height;
                    return Math.min(h + dock.hoverPad * 2, dock.availablePrimary + dock.notchRadius * 2);
                }
                return dock.reveal ? Theme.px(dockGeometry.motionThickness, _dpr) : 1;
            }
            width: {
                if (dock.isVertical) {
                    return dock.reveal ? Theme.px(dockGeometry.motionThickness, _dpr) : 1;
                }
                const w = dockBackground.width;
                return Math.min(w + dock.hoverPad * 2, dock.availablePrimary + dock.notchRadius * 2);
            }
            x: !dock.isVertical ? Math.round((parent.width - width + dock.primaryStartInset - dock.primaryEndInset) / 2) : (dock.config.position === SettingsData.Position.Right ? parent.width - width : 0)
            y: dock.isVertical ? Math.round((parent.height - height + dock.primaryStartInset - dock.primaryEndInset) / 2) : (dock.config.position === SettingsData.Position.Bottom ? parent.height - height : 0)
            hoverEnabled: true
            acceptedButtons: dock.config.editOnRightClick && !dock.dockLauncherExpanded ? Qt.RightButton : Qt.NoButton
            onClicked: dock.editMode = !dock.editMode

            Behavior on height {
                enabled: !dock._switchingPosition && !dock.isVertical && !dock.dockLauncherExpanded
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveDefaultSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                }
            }

            Behavior on width {
                enabled: !dock._switchingPosition && dock.isVertical && !dock.dockLauncherExpanded
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveDefaultSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                }
            }

            onXChanged: dockChromeSync.schedule()
            onYChanged: dockChromeSync.schedule()

            Item {
                id: dockContainer
                anchors.fill: parent
                clip: false
                opacity: !dock.startupRevealDone ? 0 : (dock._launcherMorphActive ? FluidGeometry.compactOpacity(dock._launcherMorphProgress) : 1)

                transform: Translate {
                    id: dockSlide

                    readonly property real targetX: {
                        if (!dock.isVertical)
                            return 0;
                        if (dock.reveal)
                            return 0;
                        if (dock.usesConnectedFrameChrome) {
                            const retractDist = dockBackground.width + dock.config.spacing + 10;
                            return dock.config.position === SettingsData.Position.Right ? retractDist : -retractDist;
                        }
                        const hideDistance = dockGeometry.motionThickness + 10;
                        if (dock.config.position === SettingsData.Position.Right) {
                            return hideDistance;
                        } else {
                            return -hideDistance;
                        }
                    }
                    readonly property real targetY: {
                        if (dock.isVertical)
                            return 0;
                        if (dock.reveal)
                            return 0;
                        if (dock.usesConnectedFrameChrome) {
                            const retractDist = dockBackground.height + dock.config.spacing + 10;
                            return dock.config.position === SettingsData.Position.Bottom ? retractDist : -retractDist;
                        }
                        const hideDistance = dockGeometry.motionThickness + 10;
                        if (dock.config.position === SettingsData.Position.Bottom) {
                            return hideDistance;
                        } else {
                            return -hideDistance;
                        }
                    }

                    // A notch has no margin to hide the spring's overshoot in, so it never passes its edge.
                    function edgeBound(value) {
                        if (!dock.notch)
                            return value;
                        return dock.atFarEdge ? Math.max(0, value) : Math.min(0, value);
                    }

                    x: dock.isVertical ? edgeBound(slideXSpring.value) : 0
                    y: !dock.isVertical ? edgeBound(slideYSpring.value) : 0

                    // Snap on target change rather than onOverviewRevealChanged so dock.reveal has already updated target to 0.
                    function applySlideTarget(spring, target) {
                        if (dock.reveal && dock._overviewSnapPending && dock.usesConnectedFrameChrome) {
                            dock._overviewSnapPending = false;
                            spring.snapTo(target);
                            dock._syncDockChromeState();
                        } else {
                            spring.retarget(target);
                        }
                    }

                    onTargetXChanged: applySlideTarget(slideXSpring, targetX)
                    onTargetYChanged: applySlideTarget(slideYSpring, targetY)

                    onXChanged: dock._syncDockSlide()
                    onYChanged: dock._syncDockSlide()
                }

                Item {
                    id: dockBackground
                    objectName: "dockBackground"
                    visible: dock.hasApps
                    // Magnification expansion bypasses the spring so icons and background stay in sync
                    readonly property real alongLength: (dock.isVertical ? surfaceMotion.currentHeight : surfaceMotion.currentWidth) + (dock.dockLauncherExpanded ? 0 : widgetStrip.totalMagnificationExpansion)
                    // Keep both ends on device pixels so non-notch docks do not shift on the final settle frame.
                    readonly property real alongSize: Theme.snap(alongLength, dock.screenScale)
                    // Derive the centred edge from dockCore once so mouseArea + background never suffer double rounding or parent/child lag.
                    readonly property real alongCentre: ((dock.isVertical ? dockCore.height : dockCore.width) - alongSize + dock.primaryStartInset - dock.primaryEndInset) / 2
                    readonly property real alongOrigin: dock.isVertical ? dockMouseArea.y : dockMouseArea.x
                    readonly property real alongStart: Theme.snap(alongCentre, dock.screenScale) - alongOrigin
                    x: !dock.isVertical ? alongStart : (dock.config.position === SettingsData.Position.Right ? parent.width - width - dockGeometry.bodyEdgeMargin : dockGeometry.bodyEdgeMargin)
                    y: dock.isVertical ? alongStart : (dock.config.position === SettingsData.Position.Bottom ? parent.height - height - dockGeometry.bodyEdgeMargin : dockGeometry.bodyEdgeMargin)

                    readonly property real targetPrimary: dock.config.mode === "taskbar" ? dock.availablePrimary : Math.min(widgetStrip.restLength + dock.config.spacing * 2, dock.availablePrimary)
                    readonly property real closingPrimary: dock._launcherClosing && dock._launcherSavedPrimary > 0 ? dock._launcherSavedPrimary : targetPrimary
                    readonly property real targetWidth: dock.launcherOpen ? dock._launcherTargetWidth : (dock.isVertical ? dock.effectiveBarThickness + dock.expansionExtent : closingPrimary)
                    readonly property real targetHeight: dock.launcherOpen ? dock._launcherTargetHeight : (dock.isVertical ? closingPrimary : dock.effectiveBarThickness + dock.expansionExtent)
                    implicitWidth: dock.isVertical ? surfaceMotion.currentWidth : alongSize
                    implicitHeight: dock.isVertical ? alongSize : surfaceMotion.currentHeight
                    width: implicitWidth
                    height: implicitHeight

                    clip: false

                    MorphSurface {
                        motion: surfaceMotion
                        anchors.fill: parent
                        visible: !usesConnectedFrameChrome && (!FrameTransitionState.effectiveConnectedFrameModeActive || dock.reveal || dock.slideRunning)
                        color: dock.surfaceColor
                    }

                    Loader {
                        anchors.fill: parent
                        active: dock.notch
                        sourceComponent: Item {
                            id: notchJoin
                            readonly property real crossX: dock.atFarEdge ? width - dock.notchRadius : 0
                            readonly property real crossY: dock.atFarEdge ? height - dock.notchRadius : 0

                            GothCorner {
                                radius: dock.notchRadius
                                color: dock.surfaceColor
                                corner: dock.isVertical ? (dock.atFarEdge ? "topLeft" : "topRight") : (dock.atFarEdge ? "topLeft" : "bottomLeft")
                                x: dock.isVertical ? notchJoin.crossX : -width
                                y: dock.isVertical ? -height : notchJoin.crossY
                            }

                            GothCorner {
                                radius: dock.notchRadius
                                color: dock.surfaceColor
                                corner: dock.isVertical ? (dock.atFarEdge ? "bottomLeft" : "bottomRight") : (dock.atFarEdge ? "topRight" : "bottomRight")
                                x: dock.isVertical ? notchJoin.crossX : notchJoin.width
                                y: dock.isVertical ? notchJoin.height : notchJoin.crossY
                            }
                        }
                    }

                    onXChanged: dockChromeSync.schedule()
                    onYChanged: dockChromeSync.schedule()
                    onWidthChanged: dockChromeSync.schedule()
                    onHeightChanged: dockChromeSync.schedule()
                }

                Rectangle {
                    readonly property real borderThickness: Math.max(1, dock.borderThickness)
                    x: dockBackground.x - borderThickness
                    y: dockBackground.y - borderThickness
                    width: dockBackground.width + borderThickness * 2
                    height: dockBackground.height + borderThickness * 2
                    visible: dock.config.borderEnabled && dock.borderColor.a > 0 && dock.hasApps && !dock.edgeAttached
                    radius: dock.surfaceRadius + borderThickness
                    color: "transparent"
                    border.width: borderThickness
                    border.color: BlurService.borderOver(dock.surfaceColor, dock.borderColor)
                }

                SurfaceStrip {
                    id: widgetStrip
                    spacing: dock.config.itemSpacing ?? Theme.spacingS
                    x: dockBackground.x + (dock.isVertical && dock.config.position === SettingsData.Position.Right ? dock.expansionExtent : 0) + dock.config.spacing
                    y: dockBackground.y + (!dock.isVertical && dock.config.position === SettingsData.Position.Bottom ? dock.expansionExtent : 0) + dock.config.spacing
                    width: dock.isVertical ? dock.widgetThickness : Math.max(0, dockBackground.width - dock.config.spacing * 2)
                    height: dock.isVertical ? Math.max(0, dockBackground.height - dock.config.spacing * 2) : dock.widgetThickness
                    surfaceContext: widgetContext
                    components: widgetFactory.componentMap
                    applicationStrip: appProvider.item?.stripItem ?? null
                    model: DockConfig.surfaceItems(dock.config.widgets, (applicationStrip?.items ?? []).map(item => applicationStrip.overflowExpanded ? Object.assign({}, item, {
                            isInOverflow: false
                        }) : item), dock.config.order)
                    availableSize: dock.isVertical ? height : width
                    expansionLimit: Math.max(0, dock.availablePrimary - widgetStrip.restLength - dock.config.spacing * 2)
                    fillAvailable: dock.config.mode === "taskbar"
                    centerUnits: fillAvailable ? DockConfig.centerGroup(DockConfig.unitList(dock.config.widgets, DockConfig.pinUnits(applicationStrip?.items ?? []), dock.config.order), dock.config.widgets) : []
                    align: dock.config.mode === "taskbar" ? dock.config.taskbarAlign : "start"
                    opacity: dock.dockLauncherExpanded ? FluidGeometry.compactOpacity(dock._dockLauncherProgress) : 1
                    visible: opacity > 0.001
                    enabled: !dock.launcherOpen
                    onReorderRequested: (from, to) => dock.reorderUnits(from, to)
                    onRemoveRequested: instanceId => dock.removeWidget(instanceId)
                }

                Loader {
                    id: launcherLoader
                    active: dock.dockLauncherExpanded
                    x: dockBackground.x
                    y: dockBackground.y
                    width: dockBackground.width
                    height: dockBackground.height
                    opacity: FluidGeometry.expandedOpacity(dock._dockLauncherProgress)
                    visible: dock.dockLauncherExpanded && opacity > 0.001
                    clip: true

                    sourceComponent: EmbeddedLauncherFace {
                        id: dockLauncherFace

                        readonly property bool launcherOpenState: dock.launcherOpen
                        property bool _sessionOpenedForCurrentState: false

                        launcherController: dockLauncherController
                        effectiveScreen: dock.screen
                        screenWidth: dock.screen?.width ?? 1920
                        screenHeight: dock.screen?.height ?? 1080
                        alignedX: dock.surfaceBounds.x
                        alignedY: dock.surfaceBounds.y
                        hostOpen: dock.launcherOpen
                        hostClosing: dock._launcherClosing
                        maxHeight: dock._launcherTargetHeight

                        function openSession(force) {
                            if (!force && _sessionOpenedForCurrentState)
                                return;
                            _sessionOpenedForCurrentState = true;
                            const pendingQuery = dock._launcherPendingQuery;
                            const pendingMode = dock._launcherPendingMode;
                            dock._launcherPendingQuery = "";
                            dock._launcherPendingMode = "";
                            initializeSession(pendingQuery, pendingMode);
                        }

                        Controller {
                            id: dockLauncherController

                            active: dock.launcherOpen
                            retainResultsOnClose: !SettingsData.dankLauncherV2UnloadOnClose
                        }

                        onCloseRequested: dock.closeLauncher()
                        onLauncherOpenStateChanged: {
                            if (launcherOpenState) {
                                openSession(false);
                                return;
                            }
                            _sessionOpenedForCurrentState = false;
                        }

                        Component.onCompleted: {
                            if (dock.launcherOpen)
                                openSession(false);
                        }
                    }
                }
                Loader {
                    id: expansion
                    active: dock.expansionOwner !== null
                    sourceComponent: dock.expansionOwner?.attachedContent ?? null
                    x: dockBackground.x + (dock.isVertical && dock.config.position === SettingsData.Position.Left ? dock.effectiveBarThickness : 0)
                    y: dockBackground.y + (!dock.isVertical && dock.config.position === SettingsData.Position.Top ? dock.effectiveBarThickness : 0)
                    width: dock.isVertical ? dock.expansionExtent : dockBackground.width
                    height: dock.isVertical ? dockBackground.height : dock.expansionExtent
                    clip: true
                }
            }
        }
    }

    // Stays loaded until the fade-out ends.
    Loader {
        id: editChromeLoader

        property bool chromeVisible: false

        active: dock.editMode || chromeVisible
        sourceComponent: DockEditChrome {
            readonly property real edgeInset: dockGeometry.surfaceThickness + Theme.spacingL
            property bool shown: false
            title: dock.config.name
            canAdd: dock.addableWidgets.length > 0
            x: Math.round(dock.isVertical ? (dock.config.position === SettingsData.Position.Left ? edgeInset : dock.width - width - edgeInset) : (dock.width - width) / 2)
            y: Math.round(dock.isVertical ? (dock.height - height) / 2 : (dock.config.position === SettingsData.Position.Top ? edgeInset : dock.height - height - edgeInset))
            opacity: shown ? 1 : 0
            visible: opacity > 0
            onVisibleChanged: editChromeLoader.chromeVisible = visible
            onAddRequested: dock.widgetLibraryOpen = true
            onSettingsRequested: dock.openWidgetSettings()
            onFinished: dock.editMode = false
            Component.onCompleted: shown = Qt.binding(() => dock.editMode)

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveFastEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                }
            }
        }
    }

    readonly property var addableWidgets: {
        if (!dock.editMode)
            return [];
        const hasApps = dock.config.widgets.some(item => item.widgetId === "appsDock");
        const plugins = PluginService.getAllPluginVariants().filter(variant => variant.loaded).map(variant => ({
                    id: variant.fullId,
                    text: variant.name,
                    icon: variant.icon
                }));
        return BarWidgetCatalog.widgets.concat(plugins).filter(widget => !widget.barOnly && (widget.id !== "appsDock" || !hasApps));
    }

    MouseArea {
        anchors.fill: parent
        visible: dock.widgetLibraryOpen
        acceptedButtons: Qt.AllButtons
        onClicked: dock.closeWidgetLibrary()
    }

    Loader {
        anchors.centerIn: parent
        active: dock.widgetLibraryOpen
        Component.onCompleted: setSource("DockWidgetLibrary.qml", {
            dock: dock
        })
    }
}
