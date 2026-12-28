import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Common
import qs.Widgets
import qs.Services
import qs.Modules.Lock
import "../Common/WorkspaceModel.js" as WorkspaceModel
import "../Common/WallpaperFormats.js" as WallpaperFormats
import "../Common/WallpaperTransitions.js" as WallpaperTransitions
import "../Common/WallpaperPosition.js" as WallpaperPosition

Variants {
    id: variants
    readonly property var log: Log.scoped("WallpaperBackground")
    // An entry present in PanelWindow.onCompleted means we're recreating
    // after a wl_output rebind, not at initial startup.
    property var _seenScreens: ({})
    readonly property bool desktopMenuEnabled: CompositorService.desktopContextMenuEnabled
    // niri skips place-within-backdrop surfaces when hit-testing, so the wallpaper never sees clicks there.
    readonly property bool desktopMenuOnWallpaper: desktopMenuEnabled && !CompositorService.isNiri
    readonly property int desktopEdgeInset: Theme.spacingXS

    function desktopInputInset(screen, edge) {
        const layout = ShellLayout.forScreen(screen);
        const band = layout?.edges[edge];
        const barReservation = (layout?.frameStyled && !layout.manualPlacement ? band?.frameReservation : band?.reservation) ?? 0;
        const dockReservation = SettingsData.dockReservationForEdge(screen, edge);
        return barReservation + dockReservation + desktopEdgeInset;
    }
    model: SettingsData.getFilteredScreens("wallpaper")

    PanelWindow {
        id: wallpaperWindow

        required property var modelData

        screen: modelData

        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.exclusionMode: ExclusionMode.Ignore

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        color: "transparent"

        visible: root.contentReady && !root.surfaceBounce

        Region {
            id: emptyRegion
        }

        Region {
            id: desktopMenuRegion
            item: desktopMenuArea
        }

        mask: variants.desktopMenuOnWallpaper ? desktopMenuRegion : emptyRegion

        MouseArea {
            id: desktopMenuArea

            readonly property real leftInset: variants.desktopInputInset(wallpaperWindow.screen, "left")
            readonly property real topInset: variants.desktopInputInset(wallpaperWindow.screen, "top")

            anchors.fill: parent
            anchors.leftMargin: leftInset
            anchors.rightMargin: variants.desktopInputInset(wallpaperWindow.screen, "right")
            anchors.topMargin: topInset
            anchors.bottomMargin: variants.desktopInputInset(wallpaperWindow.screen, "bottom")
            z: 1
            enabled: variants.desktopMenuOnWallpaper
            acceptedButtons: Qt.RightButton
            onClicked: mouse => PopoutService.desktopMenu()?.open(wallpaperWindow.screen, mouse.x + leftInset, mouse.y + topInset, false)
        }

        Loader {
            active: variants.desktopMenuEnabled && CompositorService.isNiri

            sourceComponent: PanelWindow {
                screen: wallpaperWindow.screen
                color: "transparent"

                WlrLayershell.namespace: "dms:desktop-input"
                WlrLayershell.layer: WlrLayer.Background
                WlrLayershell.exclusionMode: ExclusionMode.Ignore

                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true

                mask: Region {
                    item: niriDesktopMenuArea
                }

                inputOnly: true

                MouseArea {
                    id: niriDesktopMenuArea

                    readonly property real leftInset: variants.desktopInputInset(wallpaperWindow.screen, "left")
                    readonly property real topInset: variants.desktopInputInset(wallpaperWindow.screen, "top")

                    anchors.fill: parent
                    anchors.leftMargin: leftInset
                    anchors.rightMargin: variants.desktopInputInset(wallpaperWindow.screen, "right")
                    anchors.topMargin: topInset
                    anchors.bottomMargin: variants.desktopInputInset(wallpaperWindow.screen, "bottom")
                    acceptedButtons: Qt.RightButton
                    onClicked: mouse => PopoutService.desktopMenu()?.open(wallpaperWindow.screen, mouse.x + leftInset, mouse.y + topInset, false)
                }
            }
        }

        Item {
            id: root
            anchors.fill: parent

            Rectangle {
                anchors.fill: parent
                color: SettingsData.effectiveWallpaperBackgroundColor
            }

            function encodeFileUrl(path) {
                if (!path)
                    return "";
                return "file://" + path.split('/').map(s => encodeURIComponent(s)).join('/');
            }

            property string wallpaperSource: SessionData.getMonitorWallpaper(modelData.name) || ""
            readonly property bool isVideoSource: WallpaperFormats.isVideo(wallpaperSource)
            // A video drives the image pipeline below with its still frame.
            readonly property string resolvedSource: VideoWallpaperService.imageFor(wallpaperSource)
            readonly property bool framePending: VideoWallpaperService.framePending(wallpaperSource)
            // Holds the previous wallpaper while a new video's frame is still being extracted.
            property string source: ""
            property bool isColorSource: source.startsWith("#")
            property string transitionType: SessionData.wallpaperTransition
            property string actualTransitionType: transitionType
            property bool isInitialized: false

            property bool contentReady: false
            property bool surfaceBounce: false

            readonly property bool scrollingEnabled: SessionData.getMonitorWallpaperFillMode(modelData.name) === "Scrolling"
            property int currentWorkspaceIndex: 0
            property int totalWorkspaces: 1
            // Also requires the image to overflow on the compositor's scroll
            // axis — niri scrolls Y, Hyprland scrolls X — otherwise the
            // currentWallpaper Fill fallback handles it.
            property bool effectiveScrolling: scrollingEnabled && totalWorkspaces > 1 && (!imageMetrics.ready || (CompositorService.isNiri && imageMetrics.nativeWidth / imageMetrics.nativeHeight < root.textureWidth / root.textureHeight - 0.01) || (CompositorService.isHyprland && imageMetrics.nativeWidth / imageMetrics.nativeHeight > root.textureWidth / root.textureHeight + 0.01))

            Connections {
                target: SessionData
                enabled: SessionData.perModeWallpaper

                function onIsLightModeChanged() {
                    const newSource = SessionData.getMonitorWallpaper(modelData.name) || "";
                    if (newSource !== root.wallpaperSource)
                        root.wallpaperSource = newSource;
                }
            }

            Connections {
                target: CompositorService.isNiri ? NiriService : null
                enabled: CompositorService.isNiri && root.scrollingEnabled

                function onAllWorkspacesChanged() {
                    root.updateWorkspaceData();
                }
            }

            Connections {
                target: CompositorService.isHyprland ? Hyprland : null
                enabled: CompositorService.isHyprland && root.scrollingEnabled

                function onRawEvent(event) {
                    if (event.name === "workspace" || event.name === "workspacev2") {
                        root.updateWorkspaceData();
                    }
                }
            }

            onTransitionTypeChanged: actualTransitionType = WallpaperTransitions.pick(transitionType, SessionData.includedTransitions)

            property real transitionProgress: 0
            readonly property string activeFillMode: SessionData.getMonitorWallpaperFillMode(modelData.name)
            readonly property bool livePositionActive: {
                SettingsUiState.liveWallpaperPosition;
                SessionData.perMonitorWallpaper;
                return SettingsUiState.isLiveWallpaperPositionFor(modelData.name, currentWallpaper.activePath);
            }
            readonly property bool editorWarm: SettingsUiState.wallpaperEditorActive && !root.effectiveScrolling && WallpaperPosition.supportsPosition(root.activeFillMode)
            property real shaderFillMode: Theme.getFillMode(activeFillMode)
            property bool _positionDirty: false
            property vector4d fillColor: Qt.vector4d(0, 0, 0, 1)
            property real edgeSmoothness: 0.1

            property var transitionParams: ({})

            // A profile switch holds its reveal until the new image is decoded.
            readonly property bool holdsProfileSwitch: ConfigProfileService.switching && (changePending || framePending)
            onHoldsProfileSwitchChanged: ConfigProfileService.holdSwitch(modelData.name, holdsProfileSwitch)

            readonly property bool transitioning: transitionAnimation.running
            property bool effectActive: false
            property bool useNextForEffect: false
            property string pendingWallpaper: ""
            property string _deferredSource: ""
            property bool changePending: false
            // Image is released after srcCurrent grabs it, only the texture stays resident
            property string currentSource: ""
            property bool frozenValid: false
            property int _freezeWaitFrames: 0
            property size _frozenTextureSize: Qt.size(Math.max(1, root.textureWidth), Math.max(1, root.textureHeight))
            readonly property bool overviewBlurActive: SettingsData.blurWallpaperOnOverview && CompositorService.overviewActiveOnScreen(modelData) && (currentSource !== "" || showsBackdrop)
            readonly property var backingWindow: Window.window
            readonly property bool showsBackdrop: !source || isColorSource || currentWallpaper.status === Image.Error

            readonly property bool fullscreenOnScreen: isVideoSource && CompositorService.fullscreenToplevelOnScreen(modelData)
            readonly property bool pausedOnBattery: SettingsData.pauseVideoWallpaperOnBattery && BatteryService.batteryAvailable && !BatteryService.isPluggedIn
            // Nothing decodes while the video cannot be seen or while paused on battery.
            readonly property bool videoShouldPlay: isVideoSource && wallpaperWindow.visible && !IdleService.isShellLocked && !IdleService.monitorsOff && !overviewBlurActive && !fullscreenOnScreen && !pausedOnBattery
            readonly property bool videoRendering: videoLoader.item?.rendering ?? false

            function invalidate() {
                backingWindow?.update();
            }

            onBackingWindowChanged: regenerate()
            onTextureWidthChanged: regenerate()
            onTextureHeightChanged: regenerate()

            function scheduleFreeze() {
                root.frozenValid = false;
                if (root.effectiveScrolling) {
                    finishTransition();
                    return;
                }
                root._frozenTextureSize = Qt.size(Math.max(1, root.textureWidth), Math.max(1, root.textureHeight));
                srcCurrent.scheduleUpdate();
                root._freezeWaitFrames = 3;
                invalidate();
            }

            function completeFreeze() {
                if (positionFreezeTimer.running || root.livePositionActive)
                    return;
                if (currentWallpaper.readyForDisplay && !root.effectiveScrolling) {
                    root.frozenValid = true;
                    if (!root.editorWarm)
                        currentWallpaper.source = "";
                }
                finishTransition();
                invalidate();
            }

            onEditorWarmChanged: {
                if (!isInitialized || !root.currentSource || root.changePending || root.transitioning || root.effectActive)
                    return;
                if (editorWarm) {
                    if (!currentWallpaper.source.toString())
                        currentWallpaper.source = root.currentSource;
                    return;
                }
                if (!positionFreezeTimer.running && !root.livePositionActive && currentWallpaper.source.toString() && currentWallpaper.readyForDisplay) {
                    if (root.frozenValid && root._freezeWaitFrames === 0)
                        currentWallpaper.source = "";
                    else
                        root.scheduleFreeze();
                }
            }

            Timer {
                id: positionFreezeTimer
                interval: Timing.debounceSlow
                repeat: false
                onTriggered: {
                    if (root.livePositionActive)
                        return;
                    if (root.changePending || root.transitioning || root.effectActive) {
                        root._positionDirty = true;
                        return;
                    }
                    if (currentWallpaper.readyForDisplay)
                        root.scheduleFreeze();
                }
            }

            onLivePositionActiveChanged: {
                if (livePositionActive || root.changePending || root.transitioning || root.effectActive)
                    return;
                if (positionFreezeTimer.running || !root.frozenValid || !currentWallpaper.readyForDisplay || (!root.editorWarm && currentWallpaper.source.toString()))
                    positionFreezeTimer.restart();
            }

            function handlePositionChanged() {
                if (!isInitialized || !root.currentSource || root.effectiveScrolling || !WallpaperPosition.supportsPosition(root.activeFillMode))
                    return;
                if (WallpaperPosition.normalizePath(currentWallpaper.activePath) !== WallpaperPosition.normalizePath(root.currentSource))
                    return;
                if (root.changePending || root.transitioning || root.effectActive) {
                    root._positionDirty = true;
                    return;
                }
                root._positionDirty = false;
                root._freezeWaitFrames = 0;
                if (!currentWallpaper.source.toString())
                    currentWallpaper.source = root.currentSource;
                else if (currentWallpaper.readyForDisplay)
                    root.frozenValid = false;
                positionFreezeTimer.restart();
                invalidate();
            }

            function regenerate() {
                invalidate();
                if (!root.currentSource || nextWallpaper.source.toString())
                    return;
                if (!currentWallpaper.source.toString()) {
                    currentWallpaper.source = root.currentSource;
                    return;
                }
                if (currentWallpaper.readyForDisplay && !positionFreezeTimer.running)
                    scheduleFreeze();
            }

            function _finalizeTransitionTail() {
                if (!root.pendingWallpaper) {
                    if (root._positionDirty)
                        root.handlePositionChanged();
                    if (!root._positionDirty && !root.effectiveScrolling && root._freezeWaitFrames === 0 && !positionFreezeTimer.running && !root.livePositionActive && currentWallpaper.source.toString() && currentWallpaper.readyForDisplay) {
                        if (!root.frozenValid)
                            root.scheduleFreeze();
                        else if (!root.editorWarm)
                            currentWallpaper.source = "";
                    }
                    return;
                }
                const pending = root.pendingWallpaper;
                root.pendingWallpaper = "";
                Qt.callLater(() => root.changeWallpaper(pending));
            }

            function finishTransition() {
                if (root.transitioning)
                    return;
                root.useNextForEffect = false;
                nextWallpaper.source = "";
                root.transitionProgress = 0.0;
                root.effectActive = false;
                root.changePending = false;
                root._finalizeTransitionTail();
            }

            Connections {
                target: root.backingWindow
                function onFrameSwapped() {
                    if (root._freezeWaitFrames === 0)
                        return;
                    if (--root._freezeWaitFrames === 0) {
                        root.completeFreeze();
                        return;
                    }
                    root.backingWindow?.update();
                }
                function onVisibleChanged() {
                    root.invalidate();
                }
                function onWidthChanged() {
                    root.invalidate();
                }
                function onHeightChanged() {
                    root.invalidate();
                }
            }

            Connections {
                target: wallpaperWindow
                function onResourcesLost() {
                    root.frozenValid = false;
                    root.regenerate();
                }
            }

            Connections {
                target: Quickshell
                function onScreensChanged() {
                    root.invalidate();
                    root._onOutputRebind();
                }
            }

            readonly property string settingsWallpaperFillMode: SettingsData.wallpaperFillMode
            readonly property color settingsWallpaperBackgroundColor: SettingsData.effectiveWallpaperBackgroundColor

            onSettingsWallpaperFillModeChanged: regenerate()
            onSettingsWallpaperBackgroundColorChanged: invalidate()

            readonly property var sessionMonitorWallpaperFillModes: SessionData.monitorWallpaperFillModes
            readonly property bool sessionPerMonitorWallpaper: SessionData.perMonitorWallpaper

            onSessionMonitorWallpaperFillModesChanged: regenerate()
            onSessionPerMonitorWallpaperChanged: regenerate()

            // Theme changes repaint DBackdrop but nothing else wakes the render loop
            readonly property color themePrimary: Theme.primary
            readonly property color themeBackground: Theme.background

            onThemePrimaryChanged: {
                if (!showsBackdrop)
                    return;
                invalidate();
            }

            onThemeBackgroundChanged: {
                if (!showsBackdrop)
                    return;
                invalidate();
            }

            readonly property bool idleShellLocked: IdleService.isShellLocked

            onIdleShellLockedChanged: {
                if (idleShellLocked)
                    return;
                invalidate();
                // Catches silent rebinds during lock that no signal reports.
                if (effectiveScrolling)
                    surfaceReattach.restart();
            }

            function _recheckScreenScale() {
                const newScale = CompositorService.getScreenScale(modelData);
                if (newScale !== root.screenScale) {
                    log.info("screen scale corrected for", modelData.name + ":", root.screenScale, "->", newScale);
                    root.screenScale = newScale;
                }
            }

            // Workspace/scale signals don't re-fire when the output list is
            // unchanged across a rebind, so re-derive scroll state by hand.
            function _onOutputRebind() {
                if (!root.scrollingEnabled)
                    return;
                root.firstScrollUpdate = true;
                Qt.callLater(root.updateWorkspaceData);
                parallaxLoader.rebuild();
                if (root.effectiveScrolling && !IdleService.isShellLocked)
                    surfaceReattach.restart();
            }

            // Bouncing visible re-attaches a layer surface wedged by a rebind;
            // debounced so a burst of signals yields one re-attach.
            Timer {
                id: surfaceReattach
                interval: 0
                repeat: false
                onTriggered: {
                    root.surfaceBounce = true;
                    Qt.callLater(() => {
                        root.surfaceBounce = false;
                    });
                }
            }

            Connections {
                target: NiriService
                function onDisplayScalesChanged() {
                    root._recheckScreenScale();
                    root.invalidate();
                    root._onOutputRebind();
                }
            }

            Connections {
                target: WlrOutputService
                function onWlrOutputAvailableChanged() {
                    root._recheckScreenScale();
                    root.invalidate();
                    root._onOutputRebind();
                }
            }

            Connections {
                target: CompositorService
                function onRandrDataReady() {
                    if (root._deferredSource) {
                        const src = root._deferredSource;
                        root._deferredSource = "";
                        root.setWallpaperImmediate(src);
                    } else {
                        root._recheckScreenScale();
                    }
                    root._onOutputRebind();
                }
            }

            function handleTransitionLoadError(failedSource) {
                log.warn("failed to load candidate wallpaper for", modelData.name + ":", failedSource);
                transitionDelayTimer.stop();
                transitionAnimation.stop();
                root.useNextForEffect = false;
                root.effectActive = false;
                root.transitionProgress = 0.0;
                root.changePending = false;
                currentWallpaper.layer.enabled = false;
                nextWallpaper.layer.enabled = false;
                nextWallpaper.source = "";
                root._finalizeTransitionTail();
            }

            function updateWorkspaceData() {
                if (!scrollingEnabled)
                    return;

                let newTargetX = 50.0;
                let newTargetY = 50.0;

                if (CompositorService.isNiri) {
                    const outputWorkspaces = NiriService.allWorkspaces.filter(ws => ws.output === modelData.name && !WorkspaceModel.niriScratchpad(ws));
                    const activeIndex = outputWorkspaces.findIndex(ws => ws.is_active);
                    if (activeIndex < 0)
                        return;
                    totalWorkspaces = outputWorkspaces.length;
                    currentWorkspaceIndex = activeIndex + 1;

                    const scrollPercent = totalWorkspaces > 1 ? ((currentWorkspaceIndex - 1) / (totalWorkspaces - 1)) * 100.0 : 0.0;

                    newTargetY = scrollPercent;
                } else if (CompositorService.isHyprland) {
                    const workspaces = Hyprland.workspaces?.values || [];
                    const monitorWorkspaces = workspaces.filter(ws => ws.monitor?.name === modelData.name).sort((a, b) => a.id - b.id);

                    totalWorkspaces = monitorWorkspaces.length;
                    const focusedKey = WorkspaceModel.hyprlandKey(Hyprland.focusedWorkspace);
                    currentWorkspaceIndex = monitorWorkspaces.findIndex(ws => WorkspaceModel.hyprlandKey(ws) === focusedKey);

                    if (currentWorkspaceIndex < 0)
                        currentWorkspaceIndex = 0;

                    const scrollPercent = totalWorkspaces > 1 ? (currentWorkspaceIndex / (totalWorkspaces - 1)) * 100.0 : 0.0;

                    newTargetX = scrollPercent;
                }

                scrollAnim.startAnimation(newTargetX, newTargetY);
            }

            property bool firstScrollUpdate: true

            QtObject {
                id: scrollAnim
                property real startTime: 0
                property real startX: 0.0
                property real startY: 0.0
                property real targetX: 0.0
                property real targetY: 0.0

                property real damping: CompositorService.isNiri ? 63.25 : 89.44
                property real stiffness: CompositorService.isNiri ? 1000.0 : 2000.0
                property real mass: 1.0

                function springPositionJS(t, from, to) {
                    if (t <= 0)
                        return from;
                    const beta = damping / (2 * mass);
                    const omega0 = Math.sqrt(stiffness / mass);
                    const x0 = from - to;
                    const envelope = Math.exp(-beta * t);
                    if (Math.abs(x0 * envelope) < 0.01)
                        return to;

                    if (Math.abs(beta - omega0) < 0.0001) {
                        return to + envelope * (x0 + beta * x0 * t);
                    } else if (beta < omega0) {
                        const omega1 = Math.sqrt(omega0 * omega0 - beta * beta);
                        return to + envelope * (x0 * Math.cos(omega1 * t) + (beta * x0 / omega1) * Math.sin(omega1 * t));
                    } else {
                        const omega2 = Math.sqrt(beta * beta - omega0 * omega0);
                        const cosh = x => (Math.exp(x) + Math.exp(-x)) / 2;
                        const sinh = x => (Math.exp(x) - Math.exp(-x)) / 2;
                        return to + envelope * (x0 * cosh(omega2 * t) + (beta * x0 / omega2) * sinh(omega2 * t));
                    }
                }

                function startAnimation(newTargetX, newTargetY) {
                    const now = Date.now() / 1000.0;
                    const t = Math.max(0, frameAnim.currentTime - startTime);
                    const currentX = springPositionJS(t, startX, targetX);
                    const currentY = springPositionJS(t, startY, targetY);

                    if (Math.abs(newTargetX - currentX) < 0.01 && Math.abs(newTargetY - currentY) < 0.01) {
                        if (root.firstScrollUpdate)
                            root.firstScrollUpdate = false;
                        return;
                    }

                    // First update: use much stiffer spring for quick snap-to
                    if (root.firstScrollUpdate) {
                        root.firstScrollUpdate = false;
                        damping = 200.0;
                        stiffness = 8000.0;
                    } else {
                        // Restore normal spring parameters
                        damping = CompositorService.isNiri ? 63.25 : 89.44;
                        stiffness = CompositorService.isNiri ? 1000.0 : 2000.0;
                    }

                    startX = currentX;
                    startY = currentY;
                    targetX = newTargetX;
                    targetY = newTargetY;
                    startTime = frameAnim.running ? frameAnim.currentTime : now;
                    if (!frameAnim.running) {
                        frameAnim.currentTime = now;
                        frameAnim.running = true;
                    }
                }
            }

            // CPU-side scroll position - computed once per frame instead of per-pixel in shader
            // Initialize at (0, 0) to avoid pillarbox flash; first update will snap to correct position
            property real currentScrollX: 0.0
            property real currentScrollY: 0.0

            function publishScrollPosition() {
                if (effectiveScrolling) {
                    SessionData.setMonitorScrollPosition(modelData.name, currentScrollX, currentScrollY);
                } else {
                    // Not scrolling - publish centered (50, 50)
                    SessionData.setMonitorScrollPosition(modelData.name, 50, 50);
                }
            }

            FrameAnimation {
                id: frameAnim
                running: false

                property real currentTime: 0

                onRunningChanged: {
                    if (running) {
                        currentTime = Date.now() / 1000.0;
                    } else {
                        root.publishScrollPosition();
                        root.invalidate();
                    }
                }

                onTriggered: {
                    // Clamp huge frameTime from a paused-render-loop wakeup;
                    // otherwise the spring's `t` jumps past settling.
                    const dt = frameTime > 0.1 ? 0.0 : frameTime;
                    currentTime += dt;

                    const t = currentTime - scrollAnim.startTime;
                    root.currentScrollX = scrollAnim.springPositionJS(t, scrollAnim.startX, scrollAnim.targetX);
                    root.currentScrollY = scrollAnim.springPositionJS(t, scrollAnim.startY, scrollAnim.targetY);

                    const settledX = Math.abs(scrollAnim.targetX - root.currentScrollX) < 0.01;
                    const settledY = Math.abs(scrollAnim.targetY - root.currentScrollY) < 0.01;

                    if (settledX && settledY) {
                        running = false;
                    }
                }
            }

            // Switches once the frame exists, or once it never will (extraction failed, no ffmpeg).
            function syncSource() {
                if (resolvedSource || !framePending)
                    source = resolvedSource;
            }

            onResolvedSourceChanged: syncSource()
            onFramePendingChanged: syncSource()

            Component.onCompleted: {
                source = resolvedSource;
                isInitialized = true;
                if (!source || isColorSource) {
                    contentReady = true;
                }

                if (scrollingEnabled) {
                    updateWorkspaceData();
                }

                Qt.callLater(publishScrollPosition);

                // Detect rebind via _seenScreens; schedule surface re-attach
                // (deferred to unlock if locked).
                const wasSeen = variants._seenScreens[modelData.name] === true;
                variants._seenScreens[modelData.name] = true;
                // If currently locked, the unlock handler will re-attach;
                // otherwise re-attach now.
                if (wasSeen && root.effectiveScrolling && !IdleService.isShellLocked) {
                    surfaceReattach.restart();
                }
            }

            Component.onDestruction: {
                SessionData.clearMonitorScrollPosition(modelData.name);
                ConfigProfileService.holdSwitch(modelData.name, false);
            }

            onScrollingEnabledChanged: {
                if (scrollingEnabled) {
                    if (root.currentSource && !currentWallpaper.source.toString())
                        currentWallpaper.source = root.currentSource;
                    firstScrollUpdate = true;
                    updateWorkspaceData();
                } else {
                    frameAnim.stop();
                }
            }

            onEffectiveScrollingChanged: {
                publishScrollPosition();
                if (effectiveScrolling) {
                    root.frozenValid = false;
                    root._freezeWaitFrames = 0;
                } else if (isInitialized) {
                    root.regenerate();
                }
            }

            onSourceChanged: {
                invalidate();
                if (!source || source.startsWith("#")) {
                    setWallpaperImmediate("");
                    return;
                }

                root.changePending = true;

                const formattedSource = source.startsWith("file://") ? source : encodeFileUrl(source);

                if (!isInitialized || !root.currentSource) {
                    if (!CompositorService.randrReady) {
                        _deferredSource = formattedSource;
                        return;
                    }
                    setWallpaperImmediate(formattedSource);
                    return;
                }
                if (CompositorService.isNiri && SessionData.isSwitchingMode) {
                    setWallpaperImmediate(formattedSource);
                    return;
                }
                changeWallpaper(formattedSource);
            }

            function setWallpaperImmediate(newSource) {
                positionFreezeTimer.stop();
                root._positionDirty = false;
                root.pendingWallpaper = "";
                root._deferredSource = "";
                root._freezeWaitFrames = 0;
                transitionDelayTimer.stop();
                transitionAnimation.stop();
                root.transitionProgress = 0.0;
                root.effectActive = false;
                root.screenScale = CompositorService.getScreenScale(modelData);
                nextWallpaper.source = "";
                resetScrollState();
                if (!newSource) {
                    root.currentSource = "";
                    root.frozenValid = false;
                    root.changePending = false;
                    root.contentReady = true;
                    currentWallpaper.source = "";
                    return;
                }
                if (root.currentSource === newSource && root.frozenValid) {
                    root.changePending = false;
                    root.contentReady = true;
                    return;
                }
                currentWallpaper.source = newSource;
                if (currentWallpaper.readyForDisplay) {
                    root.currentSource = currentWallpaper.source.toString();
                    root.changePending = false;
                    root.contentReady = true;
                    root.scheduleFreeze();
                } else if (currentWallpaper.status === Image.Error) {
                    root.changePending = false;
                    root.contentReady = true;
                }
            }

            function resetScrollState() {
                if (!scrollingEnabled)
                    return;
                firstScrollUpdate = true;
                currentScrollX = 0.0;
                currentScrollY = 0.0;
                scrollAnim.startX = 0.0;
                scrollAnim.startY = 0.0;
                scrollAnim.targetX = 0.0;
                scrollAnim.targetY = 0.0;
            }

            function startTransition() {
                root.useNextForEffect = true;
                root.effectActive = true;
                if (!root.frozenValid && currentWallpaper.source.toString() && currentWallpaper.readyForDisplay) {
                    root._frozenTextureSize = Qt.size(Math.max(1, root.textureWidth), Math.max(1, root.textureHeight));
                    srcCurrent.scheduleUpdate();
                }
                srcNext.scheduleUpdate();
                invalidate();
                transitionDelayTimer.start();
            }

            Timer {
                id: transitionDelayTimer
                interval: Timing.frame
                repeat: false
                onTriggered: transitionAnimation.start()
            }

            function changeWallpaper(newPath) {
                const expectedSource = root.source.startsWith("file://") ? root.source : encodeFileUrl(root.source);
                if (newPath !== expectedSource)
                    return;
                if (!newPath || newPath.startsWith("#")) {
                    root.changePending = false;
                    return;
                }
                root.screenScale = CompositorService.getScreenScale(modelData);
                if (ConfigProfileService.switching) {
                    setWallpaperImmediate(newPath);
                    return;
                }
                if (root.transitioning || root.effectActive) {
                    root.pendingWallpaper = newPath;
                    return;
                }
                if (newPath === root.currentSource) {
                    if (nextWallpaper.source.toString()) {
                        setWallpaperImmediate(newPath);
                        return;
                    }
                    root.changePending = false;
                    return;
                }
                if (!root.currentSource) {
                    setWallpaperImmediate(newPath);
                    return;
                }

                if (root.effectiveScrolling) {
                    setWallpaperImmediate(newPath);
                    return;
                }

                if (root.transitionType === "random")
                    root.actualTransitionType = WallpaperTransitions.pick(root.transitionType, SessionData.includedTransitions);

                if (root.actualTransitionType === "none") {
                    setWallpaperImmediate(newPath);
                    return;
                }

                root.transitionParams = WallpaperTransitions.params(root.actualTransitionType);
                positionFreezeTimer.stop();
                root._positionDirty = false;

                nextWallpaper.source = newPath;

                if (nextWallpaper.readyForDisplay && !root.transitioning && !root.effectActive)
                    root.startTransition();
            }

            Loader {
                id: backdropLoader
                anchors.fill: parent
                active: root.showsBackdrop
                asynchronous: true

                sourceComponent: DBackdrop {
                    screenName: modelData.name
                    onInvalidated: root.invalidate()
                }
            }

            readonly property int maxTextureSize: 8192
            property real screenScale: 1
            property int textureWidth: Math.min(Math.round(modelData.width * screenScale), maxTextureSize)
            property int textureHeight: Math.min(Math.round(modelData.height * screenScale), maxTextureSize)

            LockScrollSampler {
                id: lockScrollSampler
                screen: modelData
            }

            QtObject {
                id: imageMetrics
                readonly property var _cachedDims: root.currentSource ? SessionData.getWallpaperDimensions(root.currentSource) : null
                readonly property real nativeWidth: currentWallpaper.hasNativeSize ? currentWallpaper.nativeWidth : (_cachedDims?.width ?? 0)
                readonly property real nativeHeight: currentWallpaper.hasNativeSize ? currentWallpaper.nativeHeight : (_cachedDims?.height ?? 0)
                readonly property bool ready: nativeWidth > 0 && nativeHeight > 0

                readonly property real canvasWidth: {
                    if (!ready || !root.effectiveScrolling)
                        return root.textureWidth;
                    const imageAspect = nativeWidth / nativeHeight;
                    const screenAspect = root.textureWidth / root.textureHeight;
                    if (imageAspect < screenAspect) {
                        return root.textureWidth;
                    } else {
                        return root.textureHeight * imageAspect;
                    }
                }

                readonly property real canvasHeight: {
                    if (!ready || !root.effectiveScrolling)
                        return root.textureHeight;
                    const imageAspect = nativeWidth / nativeHeight;
                    const screenAspect = root.textureWidth / root.textureHeight;
                    if (imageAspect < screenAspect) {
                        return root.textureWidth / imageAspect;
                    } else {
                        return root.textureHeight;
                    }
                }
            }

            PositionedWallpaper {
                id: currentWallpaper

                readonly property string activePath: source.toString() || root.currentSource || root.wallpaperSource
                readonly property var wallpaperPos: {
                    SessionData.wallpaperPositions;
                    SettingsUiState.liveWallpaperPosition;
                    SessionData.perMonitorWallpaper;
                    return SettingsUiState.getLiveWallpaperPosition(modelData.name, activePath);
                }

                anchors.fill: parent
                visible: !root.effectiveScrolling
                opacity: 1
                asynchronous: true
                retainWhileLoading: true
                smooth: true
                cache: true
                viewportWidth: root.width > 0 ? root.width : modelData.width
                viewportHeight: root.height > 0 ? root.height : modelData.height
                bypassPosition: root.effectiveScrolling
                fillModeName: root.activeFillMode
                posX: wallpaperPos.x
                posY: wallpaperPos.y
                zoomScale: wallpaperPos.scale
                deferSourceResize: root.livePositionActive
                pixelRatio: root.screenScale
                maxTextureSize: root.maxTextureSize

                onPosXChanged: root.handlePositionChanged()
                onPosYChanged: root.handlePositionChanged()
                onZoomScaleChanged: root.handlePositionChanged()

                onReadyForDisplayChanged: {
                    if (!readyForDisplay)
                        return;
                    if (root.effectActive && !root.transitioning && !transitionDelayTimer.running && nextWallpaper.source.toString() !== "" && source.toString() === nextWallpaper.source.toString()) {
                        root.currentSource = source.toString();
                        root.frozenValid = false;
                        root.contentReady = true;
                        root.finishTransition();
                        return;
                    }
                    root.currentSource = source.toString();
                    if (positionFreezeTimer.running || root._positionDirty) {
                        root._positionDirty = false;
                        root.frozenValid = false;
                        positionFreezeTimer.restart();
                        root.invalidate();
                    } else {
                        root.scheduleFreeze();
                    }
                    root.changePending = false;
                    root.contentReady = true;
                }

                onStatusChanged: {
                    if (status === Image.Error) {
                        log.warn("failed to load active wallpaper for", modelData.name + ":", source);
                        if (root.effectActive && !root.transitioning && !transitionDelayTimer.running && nextWallpaper.source.toString() !== "" && source.toString() === nextWallpaper.source.toString()) {
                            root.frozenValid = false;
                            root.contentReady = true;
                            root.finishTransition();
                            return;
                        }
                        root.changePending = false;
                        root.contentReady = true;
                    }
                }
            }

            PositionedWallpaper {
                id: nextWallpaper

                readonly property string nextPath: source.toString() || root.wallpaperSource
                readonly property var wallpaperPos: {
                    SessionData.wallpaperPositions;
                    SessionData.perMonitorWallpaper;
                    return SessionData.getWallpaperPosition(modelData.name, nextPath);
                }

                anchors.fill: parent
                visible: root.effectActive
                opacity: 1
                asynchronous: true
                retainWhileLoading: true
                smooth: true
                cache: true
                viewportWidth: root.width > 0 ? root.width : modelData.width
                viewportHeight: root.height > 0 ? root.height : modelData.height
                bypassPosition: root.effectiveScrolling
                fillModeName: root.activeFillMode
                posX: wallpaperPos.x
                posY: wallpaperPos.y
                zoomScale: wallpaperPos.scale
                pixelRatio: root.screenScale
                maxTextureSize: root.maxTextureSize

                onReadyForDisplayChanged: {
                    if (!readyForDisplay)
                        return;
                    if (root.actualTransitionType === "none") {
                        root.setWallpaperImmediate(source.toString());
                    } else if (!root.transitioning && !root.effectActive) {
                        root.startTransition();
                    }
                }

                onStatusChanged: {
                    if (status === Image.Error)
                        root.handleTransitionLoadError(source);
                }
            }

            ShaderEffectSource {
                id: srcCurrent
                anchors.fill: parent
                // Keep behind live image during 3-frame grab (z: -1) so Qt runs updatePaintNode() without flashing a stale FBO.
                z: root.frozenValid ? 0 : -1
                sourceItem: currentWallpaper
                visible: (root.frozenValid || root._freezeWaitFrames > 0 || root.effectActive) && !root.effectiveScrolling
                hideSource: false
                live: false
                smooth: true
                mipmap: false
                recursive: false
                textureSize: root._frozenTextureSize
            }

            ShaderEffectSource {
                id: srcNext
                sourceItem: root.effectActive ? nextWallpaper : null
                hideSource: root.effectActive
                live: root.effectActive
                mipmap: false
                recursive: false
                textureSize: Qt.size(root.textureWidth, root.textureHeight)
            }

            Rectangle {
                id: dummyRect
                width: 1
                height: 1
                visible: false
                color: "transparent"
            }

            ShaderEffectSource {
                id: srcDummy
                sourceItem: dummyRect
                hideSource: true
                live: false
                mipmap: false
                recursive: false
            }

            // Parallax scrolling pipeline — bypasses transition machinery.
            Image {
                id: parallaxImage
                visible: false
                width: imageMetrics.canvasWidth
                height: imageMetrics.canvasHeight
                source: root.effectiveScrolling ? root.currentSource : ""
                asynchronous: true
                smooth: true
                cache: true
                sourceSize: Qt.size(imageMetrics.canvasWidth, imageMetrics.canvasHeight)
                fillMode: Image.Stretch
            }

            ShaderEffectSource {
                id: srcParallax
                sourceItem: root.effectiveScrolling && imageMetrics.ready && parallaxImage.status === Image.Ready ? parallaxImage : null
                hideSource: false
                live: true
                mipmap: false
                recursive: false
                textureSize: Qt.size(imageMetrics.canvasWidth, imageMetrics.canvasHeight)
            }

            // Pre-computed UV parameters for shader
            QtObject {
                id: parallaxUV
                readonly property real imageAspect: imageMetrics.ready ? imageMetrics.canvasWidth / imageMetrics.canvasHeight : 1.0
                readonly property real screenAspect: root.textureWidth / root.textureHeight

                // Scale factor to fit image to screen (preserving aspect, cropping excess)
                readonly property real scale: Math.max(root.textureWidth / imageMetrics.canvasWidth, root.textureHeight / imageMetrics.canvasHeight)
                readonly property real scaledWidth: imageMetrics.canvasWidth * scale
                readonly property real scaledHeight: imageMetrics.canvasHeight * scale

                // UV scale: portion of texture visible on screen
                readonly property real uvScaleX: root.textureWidth / scaledWidth
                readonly property real uvScaleY: root.textureHeight / scaledHeight

                // Scroll range: how much UV space we can scroll through
                // Only allow scrolling in the dimension where image exceeds screen
                readonly property real scrollRangeX: imageAspect > screenAspect + 0.01 ? (1.0 - uvScaleX) : (1.0 - uvScaleX) * 0.5
                readonly property real scrollRangeY: imageAspect < screenAspect - 0.01 ? (1.0 - uvScaleY) : (1.0 - uvScaleY) * 0.5
                readonly property bool scrollsHorizontal: imageAspect > screenAspect + 0.01
                readonly property bool scrollsVertical: imageAspect < screenAspect - 0.01
            }

            Loader {
                id: parallaxLoader
                anchors.fill: parent
                active: root.effectiveScrolling && !root.effectActive && imageMetrics.ready && parallaxImage.status === Image.Ready
                sourceComponent: parallaxScrollComp

                // Rebuild after a rebind orphans the texture; callLater defeats
                // sourceComponent coalescing.
                function rebuild() {
                    if (!active)
                        return;
                    sourceComponent = null;
                    Qt.callLater(() => {
                        sourceComponent = parallaxScrollComp;
                    });
                }
            }

            Component {
                id: parallaxScrollComp
                ShaderEffect {
                    anchors.fill: parent

                    property variant source: srcParallax.sourceItem ? srcParallax : srcDummy

                    property real scrollX: root.currentScrollX
                    property real scrollY: root.currentScrollY
                    property real uvScaleX: parallaxUV.uvScaleX
                    property real uvScaleY: parallaxUV.uvScaleY
                    property real scrollRangeX: parallaxUV.scrollsHorizontal ? parallaxUV.scrollRangeX : 0.0
                    property real scrollRangeY: parallaxUV.scrollsVertical ? parallaxUV.scrollRangeY : 0.0

                    fragmentShader: Qt.resolvedUrl("../Shaders/qsb/wp_parallax_scroll.frag.qsb")
                }
            }

            Loader {
                id: effectLoader
                anchors.fill: parent
                active: root.effectActive && root.actualTransitionType !== "none"

                sourceComponent: WallpaperTransitionEffect {
                    anchors.fill: parent
                    type: root.actualTransitionType
                    params: root.transitionParams
                    source1: srcCurrent
                    source2: root.useNextForEffect ? srcNext : srcDummy
                    progress: root.transitionProgress
                    smoothness: root.edgeSmoothness
                    fillMode: root.shaderFillMode
                    fillColor: root.fillColor
                    screenWidth: modelData.width
                    screenHeight: modelData.height
                }
            }

            NumberAnimation {
                id: transitionAnimation
                target: root
                property: "transitionProgress"
                from: 0.0
                to: 1.0
                duration: root.actualTransitionType === "none" ? 0 : SessionData.wallpaperTransitionDuration
                easing.type: Easing.InOutCubic
                onFinished: {
                    if (!nextWallpaper.source.toString() || nextWallpaper.status === Image.Error) {
                        root.finishTransition();
                        return;
                    }
                    currentWallpaper.source = nextWallpaper.source;
                    if (root._freezeWaitFrames === 0 && currentWallpaper.readyForDisplay)
                        root.finishTransition();
                }
            }

            Loader {
                id: videoLoader
                anchors.fill: parent
                // Stays loaded until the outgoing video has faded off the still frame below.
                active: root.isVideoSource || (item?.opacity ?? 0) > 0
                // By url, so without QtMultimedia only this layer fails and the still frame stays.
                source: "VideoWallpaperLayer.qml"
                onStatusChanged: {
                    if (status === Loader.Error)
                        log.warn("QtMultimedia not available, video wallpapers show their still frame");
                }

                Binding {
                    target: videoLoader.item
                    property: "screenName"
                    value: modelData.name
                    when: videoLoader.item !== null
                }

                Binding {
                    target: videoLoader.item
                    property: "wantedSource"
                    value: root.wallpaperSource
                    when: videoLoader.item !== null
                }

                Binding {
                    target: videoLoader.item
                    property: "fillMode"
                    value: SessionData.getMonitorWallpaperFillMode(modelData.name)
                    when: videoLoader.item !== null
                }

                Binding {
                    target: videoLoader.item
                    property: "settled"
                    value: !root.transitioning && !root.effectActive && !root.changePending
                    when: videoLoader.item !== null
                }

                Binding {
                    target: videoLoader.item
                    property: "shouldPlay"
                    value: root.videoShouldPlay
                    when: videoLoader.item !== null
                }
            }

            Loader {
                id: overviewBlurLoader
                anchors.fill: parent
                active: root.overviewBlurActive

                sourceComponent: MultiEffect {
                    anchors.fill: parent
                    source: root.showsBackdrop ? backdropLoader.item : (effectLoader.active ? effectLoader.item : (parallaxLoader.active ? parallaxLoader.item : (root.frozenValid ? srcCurrent : currentWallpaper)))
                    blurEnabled: true
                    blur: 0.8
                    blurMax: 75
                    autoPaddingEnabled: false
                }
            }
        }
    }
}
