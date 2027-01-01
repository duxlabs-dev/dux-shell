pragma ComponentBehavior: Bound

import qs.Modules.SurfaceWidgets
import QtQuick
import Quickshell
import qs.Common
import qs.Modules.DDash
import qs.Modules.DIsland.Activities
import qs.Services
import qs.Widgets
import "../../Common/IslandActivities.js" as Activities

Item {
    id: root

    required property IslandController controller
    required property var mediaModel
    required property var systemModel
    required property var notificationModel
    required property var launcherController
    property var launcherTransientSurfaceTracker: null
    property var effectiveScreen: null
    property bool reducedMotion: false
    property real springStiffness: 600
    property real springDamping: 49
    property real springMass: 1
    property real hostOriginX: 0
    property real hostOriginY: 0
    property string palette: "default"
    property bool highContrast: false
    property real transparency: 1
    property color surfaceBase: Theme.hostSurface
    property string requestedWindow: ""
    property string requestedScreenshotMode: ""
    property bool freeMode: false
    property bool anchorSnaps: false
    property point anchor
    // Velocity the next applyTarget seeds the spring with; a released drag flings from it.
    property var flingSeed: null
    property real freeMargin: 8
    // Measured from the band centre, not the band start.
    property real anchorAlong: 0
    property real nearInset: 0
    property real bandAlongStart: 0
    property real bandAlongEnd: root.alongExtent
    // Hosted: false while the bar window is still band sized, so the sheet never starts inside a window that clips it.
    property bool hostReady: true
    property bool targetPending: false
    onHostReadyChanged: {
        if (!root.hostReady || !root.targetPending)
            return;
        root.targetPending = false;
        root.applyTarget();
    }
    property Component compactFaceOverride: null
    // "own" paints the palette; "band" wears the host bar's colour with join corners; "none" paints nothing and leaves the silhouette to the frame SDF.
    property string chrome: "own"
    // Flush with the screen edge, with concave flares where it meets it.
    property bool notch: false
    property real notchRadius: Theme.windowRadius
    property color bandColor: Theme.hostSurface
    property bool compactBackground: false
    property color compactBackgroundColor: "transparent"
    readonly property bool embedded: root.chrome !== "own"
    readonly property bool chromeless: root.chrome === "none"

    readonly property color surfaceColor: {
        if (root.highContrast)
            return Theme.highContrastSurface;
        switch (root.palette) {
        case "bright":
            return Theme.surfaceBright;
        case "dim":
            return Theme.surfaceDim;
        }
        return root.surfaceBase;
    }
    readonly property bool popupStyled: root.controller.expanded
    readonly property real islandOpacity: Math.max(0, Math.min(1, root.transparency))
    readonly property bool activityColors: SettingsData.islandSetting(root.controller.barConfig, "islandActivityColors")
    readonly property var liveActivity: root.controller.liveActive ? root.controller.liveEntry : null
    readonly property string activityRole: {
        if (!root.activityColors)
            return "";
        const override = root.controller.expanded ? (root.liveActivity?.expandedBackground || root.liveActivity?.background) : root.liveActivity?.background;
        if (override)
            return override;
        if (root.controller.notificationActive && root.notificationModel.critical)
            return "error";
        return Activities.severityRole(root.liveActivity?.severity);
    }
    readonly property string configuredRole: Activities.surfaceRole(SettingsData.islandSetting(root.controller.barConfig, root.controller.expanded ? "islandExpandedColor" : "islandCompactColor"))
    // Black only while compact: expanded pages are built on the theme surface.
    readonly property string notchRole: root.controller.notchWraps && !root.controller.expanded && SettingsData.islandSetting(root.controller.barConfig, "islandNotchBlend") ? "notch" : ""
    readonly property string surfaceRole: root.highContrast ? "" : (root.activityRole || root.configuredRole || root.notchRole)
    readonly property bool ownColor: root.surfaceRole !== ""
    readonly property color surfaceForeground: root.ownColor ? root.controller.roleForeground(root.surfaceRole) : Theme.surfaceText
    readonly property color activityForeground: !root.highContrast && root.activityColors && root.liveActivity?.foreground ? root.controller.roleForeground(root.liveActivity.foreground) : root.surfaceForeground
    readonly property color effectiveSurfaceColor: {
        if (root.ownColor)
            return Theme.withAlpha(root.controller.roleFill(root.surfaceRole), root.islandOpacity);
        return root.embedded ? root.bandColor : root.highContrast ? Theme.highContrastSurface : Theme.withAlpha(root.surfaceColor, root.islandOpacity);
    }
    readonly property real surfaceOpacity: root.effectiveSurfaceColor.a
    readonly property bool shadowEnabled: !root.chromeless && root.surfaceOpacity > 0 && Theme.elevationEnabled && SettingsData.barElevationEnabled
    readonly property real shadowAlpha: shadowEnabled ? Theme.elevationShadowAlpha(Theme.elevationLevel2) : 0
    readonly property string autoBarShadowDirection: root.controller.edge
    readonly property string effectiveShadowDirection: Theme.elevationLightDirection === "autoBar" ? autoBarShadowDirection : Theme.elevationLightDirection
    readonly property real currentSurfaceRadius: Math.max(0, motion.currentTopLeftRadius, motion.currentBottomLeftRadius)
    readonly property color notificationAccentColor: {
        if (!root.controller.notificationActive)
            return "transparent";
        if (root.notificationModel.critical)
            return Theme.error;
        if (root.notificationModel.important)
            return Theme.warning;
        return "transparent";
    }

    signal scrollWheel(var wheel)

    readonly property alias inputMaskItem: inputEnvelope
    readonly property alias fittsStripItem: fittsStrip
    readonly property alias surfaceMotion: motion
    readonly property bool motionRunning: motion.running
    onMotionRunningChanged: {
        if (!motionRunning && requestedWindow)
            openWindow.restart();
        if (motionRunning) {
            motionStartBounds = Qt.rect(currentVisualX, currentVisualY, currentVisualWidth, currentVisualHeight);
            return;
        }
        controller.releaseIdleVisuals();
    }
    readonly property real springTimeConstantMs: motion.timeConstantMs
    property real trackedCrossExtent: 0
    property real fadeCompactCross: 48
    property real fadeExpandedCross: 352
    property rect motionStartBounds: Qt.rect(0, 0, 0, 0)
    readonly property bool isVertical: root.controller.isVertical
    readonly property bool farEdge: root.controller.edge === "bottom" || root.controller.edge === "right"
    readonly property real alongExtent: root.isVertical ? root.height : root.width
    readonly property real crossExtent: root.isVertical ? root.width : root.height
    readonly property bool snapsAlongEdges: root.notch || (root.embedded && !root.chromeless)
    readonly property real dpr: CompositorService.getScreenScale(root.effectiveScreen)
    readonly property real motionAlong: isVertical ? motion.currentHeight : motion.currentWidth
    readonly property real motionAlongPos: (alongExtent - motionAlong) / 2 + motion.currentOffsetAlong
    readonly property real currentAlongPos: snapsAlongEdges ? Theme.snap(motionAlongPos, dpr) : motionAlongPos
    readonly property real currentVisualAlong: snapsAlongEdges ? Theme.snap(motionAlongPos + motionAlong, dpr) - currentAlongPos : motionAlong
    readonly property real currentVisualWidth: isVertical ? motion.currentWidth : currentVisualAlong
    readonly property real currentVisualHeight: isVertical ? currentVisualAlong : motion.currentHeight
    readonly property real currentVisualCross: isVertical ? motion.currentWidth : motion.currentHeight
    readonly property real currentCrossPos: farEdge ? crossExtent - motion.currentOffsetCross - currentVisualCross : motion.currentOffsetCross
    readonly property real currentVisualX: isVertical ? currentCrossPos : currentAlongPos
    readonly property real currentVisualY: isVertical ? currentAlongPos : currentCrossPos
    readonly property real targetAlongPos: Math.round((alongExtent - (isVertical ? motion.targetHeight : motion.targetWidth)) / 2 + motion.targetOffsetAlong)
    readonly property real targetCrossPos: farEdge ? crossExtent - Math.round(motion.targetOffsetCross) - (isVertical ? motion.targetWidth : motion.targetHeight) : Math.round(motion.targetOffsetCross)
    readonly property real targetVisualX: isVertical ? targetCrossPos : targetAlongPos
    readonly property real targetVisualY: isVertical ? targetAlongPos : targetCrossPos
    readonly property real targetScreenX: targetVisualX + root.hostOriginX
    readonly property real targetScreenY: targetVisualY + root.hostOriginY
    readonly property real targetVisualWidth: motion.targetWidth
    readonly property real currentScreenX: currentVisualX + root.hostOriginX
    readonly property real currentScreenY: currentVisualY + root.hostOriginY
    readonly property real targetVisualHeight: motion.targetHeight
    readonly property real targetVisualAlong: isVertical ? motion.targetHeight : motion.targetWidth
    readonly property real morphProgress: {
        const span = fadeExpandedCross - fadeCompactCross;
        if (Math.abs(span) < 1)
            return controller.expanded ? 1 : 0;
        return Math.max(0, Math.min(1, (currentVisualCross - fadeCompactCross) / span));
    }

    // Where expanded content starts on screen: past the camera notch when the island wraps it.
    readonly property QtObject resizeGeometry: QtObject {
        readonly property real renderedX: root.currentScreenX
        readonly property real renderedY: root.currentScreenY + (root.controller.expandedTarget?.faceInset ?? 0)

        function controlCenterXFor(width) {
            const target = root.resolveTarget(root.controller.controlCenterTargetFor(width));
            if (!root.isVertical)
                return Math.round((root.alongExtent - target.width) / 2 + target.offsetAlong) + root.hostOriginX;
            return (root.farEdge ? root.crossExtent - Math.round(target.offsetCross) - target.width : Math.round(target.offsetCross)) + root.hostOriginX;
        }

        function controlCenterYFor(height) {
            const target = root.resolveTarget(root.controller.controlCenterTargetFor(root.controller.controlCenterSheetWidth + root.controller.controlCenterSheetInset, height));
            if (root.isVertical)
                return Math.round((root.alongExtent - target.height) / 2 + target.offsetAlong) + root.hostOriginY;
            return (root.farEdge ? root.crossExtent - Math.round(target.offsetCross) - target.height : Math.round(target.offsetCross)) + root.hostOriginY + (target.faceInset ?? 0);
        }

        function screenXFor(width) {
            if (!root.isVertical)
                return Math.round((root.alongExtent - width) / 2 + (root.embedded ? root.clampAnchored(root.controller.alongOffset + root.anchorAlong, width) : motion.targetOffsetAlong)) + root.hostOriginX;
            const cross = Math.round(motion.targetOffsetCross);
            return (root.farEdge ? root.crossExtent - cross - width : cross) + root.hostOriginX;
        }
    }

    function openAfterCollapse(windowName, screenshotMode = "") {
        requestedScreenshotMode = screenshotMode;
        requestedWindow = windowName;
        controller.requestCollapse();
        openWindow.restart();
    }

    DeferredAction {
        id: openWindow

        onTriggered: {
            if (root.motionRunning || root.controller.expanded)
                return;
            const requested = root.requestedWindow;
            root.requestedWindow = "";
            switch (requested) {
            case "settings":
                PopoutService.focusOrToggleSettings();
                break;
            case "accounts":
                PopoutService.openSettingsWithTab("user_accounts");
                break;
            case "colorPicker":
                PopoutService.showColorPicker();
                break;
            case "screenshot":
                if (root.requestedScreenshotMode) {
                    const mode = root.requestedScreenshotMode;
                    root.requestedScreenshotMode = "";
                    Quickshell.execDetached([Proc.dmsBin, "screenshot", mode]);
                }
                break;
            }
        }
    }

    function descriptorCross(target) {
        return root.isVertical ? target.width : target.height;
    }

    function descriptorAlong(target) {
        return root.isVertical ? target.height : target.width;
    }

    // Free mode re-centres the target on the anchor and clamps it on screen, so the centre glides
    // between the compact and expanded positions instead of pinning the top-left corner.
    function clampFree(value, size, extent) {
        const limit = extent - size - root.freeMargin;
        if (limit <= root.freeMargin)
            return Math.round((extent - size) / 2);
        return Math.round(Math.max(root.freeMargin, Math.min(value, limit)));
    }

    // A compact face keeps its slot right up to the band edge; only a sheet that outgrows the slot keeps a margin.
    function clampAnchored(offset, size) {
        const margin = size > root.descriptorAlong(root.controller.compactTarget) ? Theme.spacingS : 0;
        const centre = root.alongExtent / 2;
        const low = root.bandAlongStart + margin + size / 2 - centre;
        const high = root.bandAlongEnd - margin - size / 2 - centre;
        return low > high ? (root.bandAlongStart + root.bandAlongEnd) / 2 - centre : Math.max(low, Math.min(offset, high));
    }

    function resolveTarget(target) {
        if (root.embedded && !root.freeMode) {
            const inset = target.sheet ? root.nearInset : 0;
            return Object.assign({}, target, {
                "offsetAlong": root.clampAnchored(target.offsetAlong + root.anchorAlong, root.descriptorAlong(target)),
                "width": target.width + (root.isVertical ? inset : 0),
                "height": target.height + (root.isVertical ? 0 : inset)
            });
        }
        if (!root.freeMode) {
            if (target.centerOffsetX === undefined || root.isVertical)
                return target;
            return Object.assign({}, target, {
                "offsetAlong": root.clampAnchored(target.offsetAlong, target.width)
            });
        }
        const x = root.clampFree(root.anchor.x - target.width / 2 + (target.centerOffsetX ?? 0), target.width, root.width);
        const y = root.clampFree(root.anchor.y - target.height / 2, target.height, root.height);
        return Object.assign({}, target, {
            "offsetAlong": root.isVertical ? y + target.height / 2 - root.height / 2 : x + target.width / 2 - root.width / 2,
            "offsetCross": root.isVertical ? x : y
        });
    }

    function applyTarget(seedVelocity) {
        root.targetPending = controller.expanded && !root.hostReady;
        if (root.targetPending)
            return;
        if (controller.expanded)
            fadeExpandedCross = root.descriptorCross(root.resolveTarget(controller.expandedTarget));
        else
            fadeCompactCross = root.descriptorCross(controller.compactTarget);
        if (motion.running)
            root.unionMotionStartBounds();
        const seed = seedVelocity ?? root.flingSeed;
        root.flingSeed = null;
        motion.setTarget(root.resolveTarget(controller.targetDescriptor), seed);
        if (!motion.running)
            root.controller.releaseIdleVisuals();
    }

    // Neighbours re-layout without animation, so a settled collapsed pill snaps with them; a size change or an open sheet springs.
    function syncAnchor() {
        if (!root.freeMode && !root.embedded)
            return;
        if (root.anchorSnaps) {
            motion.snapTo(root.resolveTarget(controller.targetDescriptor));
            return;
        }
        // targetDescriptor may not have updated yet when the slot resizes, compactTarget has.
        const compact = root.resolveTarget(controller.compactTarget);
        const settledCompact = root.embedded && !motion.running && !controller.expanded && compact.width === motion.targetWidth && compact.height === motion.targetHeight;
        if (settledCompact) {
            motion.snapTo(compact);
            return;
        }
        root.applyTarget();
    }

    onAnchorChanged: root.syncAnchor()
    onAnchorAlongChanged: root.syncAnchor()
    onAlongExtentChanged: root.syncAnchor()
    onBandAlongStartChanged: root.syncAnchor()
    onBandAlongEndChanged: root.syncAnchor()

    function unionMotionStartBounds() {
        const b = root.motionStartBounds;
        const left = Math.min(b.x, root.currentVisualX);
        const top = Math.min(b.y, root.currentVisualY);
        const right = Math.max(b.x + b.width, root.currentVisualX + root.currentVisualWidth);
        const bottom = Math.max(b.y + b.height, root.currentVisualY + root.currentVisualHeight);
        root.motionStartBounds = Qt.rect(left, top, right - left, bottom - top);
    }

    // Without a face to swap to, a right-click falls through to the bar's own right-click action.
    function acceptsClick(button) {
        return button !== Qt.RightButton || root.controller.mediaFaceToggleAvailable;
    }

    function handleClick(button) {
        SettingsData.recordBarInteraction(root.effectiveScreen, root.controller.barConfig?.id);
        if (button === Qt.RightButton)
            root.controller.toggleMediaFace();
        else if (root.controller.hoverExpandBlocked)
            root.controller.blockingPopoutDismissRequested();
        else
            root.controller.requestToggle(true);
    }

    function requestActivityFocus() {
        contentHost.requestActivityFocus();
    }

    Component.onCompleted: {
        trackedCrossExtent = crossExtent;
        fadeCompactCross = root.descriptorCross(controller.compactTarget);
        fadeExpandedCross = root.descriptorCross(root.resolveTarget(controller.expandedTarget));
        motion.snapTo(root.resolveTarget(controller.targetDescriptor));
    }

    // On a far edge the cross coordinate is measured from the far side, so a host resize
    // shifts everything already in flight by the same delta.
    onCrossExtentChanged: {
        const delta = crossExtent - trackedCrossExtent;
        trackedCrossExtent = crossExtent;
        if (root.freeMode) {
            root.syncAnchor();
            return;
        }
        if (!farEdge || !motion.running || delta === 0)
            return;
        const b = motionStartBounds;
        motionStartBounds = isVertical ? Qt.rect(b.x + delta, b.y, b.width, b.height) : Qt.rect(b.x, b.y + delta, b.width, b.height);
    }

    Connections {
        target: root.controller

        function onTargetDescriptorChanged() {
            root.applyTarget();
        }

        function onExpandedChanged() {
            if (!root.controller.expanded)
                return;
            openWindow.cancel();
            root.requestedWindow = "";
            root.requestedScreenshotMode = "";
        }
    }

    VectorSpringMotion {
        id: motion

        reducedMotion: root.reducedMotion || root.controller.panelResizing
        stiffness: root.springStiffness
        damping: root.springDamping
        mass: root.springMass
    }

    // Host and surface are band-sized when embedded; the sheet grows past them after the pill was hovered at rest.
    PointerOverflowMarker {}

    // Frozen start/target union so the Wayland mask is not rewritten every spring frame.
    Item {
        id: inputEnvelope

        readonly property real editPadding: root.controller.editingActivity === "controlcenter" || root.controller.dashDockReserve > 0 ? PopoutMetrics.editOverflow : 0
        readonly property real inputPadding: overshootBudget + editPadding
        readonly property real overshootBudget: {
            if (!motion.running)
                return 0;
            const zeta = motion.damping / (2 * Math.sqrt(Math.max(1, motion.stiffness * motion.mass)));
            if (zeta >= 1)
                return 0;
            const spanX = Math.abs(root.targetVisualX - root.motionStartBounds.x);
            const spanY = Math.abs(root.targetVisualY - root.motionStartBounds.y);
            const spanW = Math.abs(motion.targetWidth - root.motionStartBounds.width);
            const spanH = Math.abs(motion.targetHeight - root.motionStartBounds.height);
            const span = Math.max(spanX, spanY, spanW, spanH);
            return Math.ceil(span * Math.exp(-Math.PI * zeta / Math.sqrt(1 - zeta * zeta)));
        }

        // Keep the grab inside the Wayland input region while it travels beyond either resize edge.
        x: root.controller.panelResizing ? -root.hostOriginX : (motion.running ? Math.min(root.motionStartBounds.x, root.targetVisualX) : root.targetVisualX) - inputPadding
        y: root.controller.panelResizing ? -root.hostOriginY : (motion.running ? Math.min(root.motionStartBounds.y, root.targetVisualY) : root.targetVisualY) - inputPadding
        width: root.controller.panelResizing ? (root.effectiveScreen?.width ?? root.width) : (motion.running ? Math.max(root.motionStartBounds.x + root.motionStartBounds.width, root.targetVisualX + motion.targetWidth) : root.targetVisualX + motion.targetWidth) + inputPadding - x
        height: root.controller.panelResizing ? (root.effectiveScreen?.height ?? root.height) : (motion.running ? Math.max(root.motionStartBounds.y + root.motionStartBounds.height, root.targetVisualY + motion.targetHeight) : root.targetVisualY + motion.targetHeight) + inputPadding - y
    }

    Loader {
        anchors.fill: island
        z: island.z - 1
        active: root.shadowEnabled && !root.embedded
        sourceComponent: shadowComponent
    }

    MorphSurface {
        id: island
        motion: root.surfaceMotion
        maskSafe: true
        shadowAlpha: !root.embedded || (root.ownColor && root.embeddedOverhang > 0) ? root.shadowAlpha : 0
        // With a color of its own the overhang paints the same edge again.
        layers: root.embedded && root.ownColor && root.embeddedOverhang > 0 ? 2 : 1

        x: root.currentVisualX
        y: root.currentVisualY
        width: root.currentVisualWidth
        height: root.currentVisualHeight
        // Embedded, the band already paints the in-band strip; overhangFill draws the rest, so a translucent band never double-alphas.
        color: root.embedded && !root.ownColor ? "transparent" : root.effectiveSurfaceColor
        border.width: root.notificationAccentColor !== "transparent" ? 1.5 : root.embedded ? 0 : (root.highContrast ? 2 : (root.popupStyled && !root.notch ? BlurService.borderWidth : 0))
        border.color: root.notificationAccentColor !== "transparent" ? root.notificationAccentColor : (root.highContrast ? Theme.outlineStrong : (root.popupStyled && !root.notch ? BlurService.borderOver(root.effectiveSurfaceColor, BlurService.borderColor) : "transparent"))

        Behavior on color {
            ColorAnimation {
                duration: root.reducedMotion ? 0 : Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        Behavior on border.color {
            ColorAnimation {
                duration: root.reducedMotion ? 0 : Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        MaskedRectangle {
            maskSafe: true
            anchors.fill: parent
            visible: root.compactBackground && !root.ownColor && opacity > 0
            opacity: 1 - root.morphProgress
            color: root.compactBackgroundColor
            topLeftRadius: parent.topLeftRadius
            topRightRadius: parent.topRightRadius
            bottomLeftRadius: parent.bottomLeftRadius
            bottomRightRadius: parent.bottomRightRadius
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: mouse => mouse.accepted = root.acceptsClick(mouse.button)
            enabled: !root.controller.expanded || !root.controller.activityOwnsBlankClicks
            onClicked: mouse => root.handleClick(mouse.button)
            onWheel: wheel => {
                if (root.controller.expanded) {
                    wheel.accepted = false;
                    return;
                }
                root.scrollWheel(wheel);
                wheel.accepted = true;
            }
        }

        IslandContentHost {
            id: contentHost

            controller: root.controller
            surfaceColor: root.effectiveSurfaceColor
            freeMode: root.freeMode
            compactFaceOverride: root.compactFaceOverride
            resolveTarget: target => root.resolveTarget(target)
            expandedInset: root.embedded && !root.freeMode ? root.nearInset : 0
            islandX: root.currentVisualX
            islandY: root.currentVisualY
            hostWidth: root.width
            hostHeight: root.height
            dpr: root.dpr
            springTimeConstantMs: root.springTimeConstantMs
            morphProgress: root.morphProgress
            expanded: root.controller.expanded
            pointerInside: root.controller.pointerInside
            activityId: root.controller.activeActivity
            foreground: root.surfaceForeground
            liveCompactComponent: compactLiveComponent
            liveExpandedComponent: expandedLiveComponent
            homeCompactComponent: compactHomeComponent
            homeExpandedComponent: expandedHomeComponent
            mediaCompactComponent: compactMediaComponent
            mediaExpandedComponent: expandedMediaComponent
            launcherCompactComponent: compactLauncherComponent
            launcherExpandedComponent: expandedLauncherComponent
            controlCenterCompactComponent: compactControlCenterComponent
            controlCenterExpandedComponent: expandedControlCenterComponent
            wallpaperCompactComponent: compactWallpaperComponent
            wallpaperExpandedComponent: expandedWallpaperComponent
            weatherCompactComponent: compactWeatherComponent
            weatherExpandedComponent: expandedWeatherComponent
            wellbeingCompactComponent: compactWellbeingComponent
            wellbeingExpandedComponent: expandedWellbeingComponent
            systemCompactComponent: compactSystemComponent
            systemExpandedComponent: expandedSystemComponent
            notificationCompactComponent: compactNotificationComponent
            notificationExpandedComponent: expandedNotificationComponent
            notificationCenterCompactComponent: compactNotificationCenterComponent
            notificationCenterExpandedComponent: expandedNotificationCenterComponent
            clipboardCompactComponent: compactClipboardComponent
            clipboardExpandedComponent: expandedClipboardComponent
            powerMenuCompactComponent: compactPowerMenuComponent
            powerMenuExpandedComponent: expandedPowerMenuComponent
            profilesCompactComponent: compactProfilesComponent
            profilesExpandedComponent: expandedProfilesComponent
            pluginCompactComponent: compactPluginComponent
            pluginExpandedComponent: expandedPluginComponent
        }

        HoverHandler {
            id: islandHover

            onHoveredChanged: root.updateFittsPointerInside()
            onPointChanged: root.updatePointer(point.scenePosition)
        }

        // Above the content so the face takes focus before the pressed control; a handler on the parent runs after it.
        Item {
            anchors.fill: parent

            PointHandler {
                target: null
                onActiveChanged: {
                    if (active)
                        root.controller.promoteHoverToActive();
                }
            }
        }
    }

    function updateFittsPointerInside() {
        const p = (islandHover.hovered ? islandHover : stripHover).point.scenePosition;
        root.controller.updatePointerInside(islandHover.hovered || stripHover.hovered, p.x + root.controller.sectionOriginX, p.y + root.controller.sectionOriginY);
    }

    function updatePointer(p) {
        root.controller.pointerMoved(p.x + root.controller.sectionOriginX, p.y + root.controller.sectionOriginY);
    }

    // Fitts zone from the island edge to the screen edge — hover/click count as island.
    // Bounds follow the spring target, never the per-frame value, so the Wayland mask is not
    // rewritten every frame and the strip never shrinks out from under the cursor mid-open.
    Item {
        id: fittsStrip

        readonly property real targetCross: root.isVertical ? motion.targetWidth : motion.targetHeight
        readonly property real span: Math.max(root.descriptorAlong(root.controller.compactTarget), root.isVertical ? motion.targetHeight : motion.targetWidth)
        readonly property real edgeGap: root.farEdge ? Math.max(0, root.crossExtent - (root.targetCrossPos + targetCross)) : Math.max(0, root.targetCrossPos)
        readonly property real alongPos: Math.round((root.alongExtent - span) / 2 + motion.targetOffsetAlong)
        readonly property real crossPos: root.farEdge ? root.targetCrossPos + targetCross : 0

        x: root.isVertical ? crossPos : alongPos
        y: root.isVertical ? alongPos : crossPos
        width: root.isVertical ? edgeGap : span
        height: root.isVertical ? span : edgeGap
        visible: !root.freeMode && !root.embedded && edgeGap > 0 && span > 0

        HoverHandler {
            id: stripHover

            onHoveredChanged: root.updateFittsPointerInside()
            onPointChanged: root.updatePointer(point.scenePosition)
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: mouse => mouse.accepted = root.acceptsClick(mouse.button)
            onClicked: mouse => root.handleClick(mouse.button)
            onWheel: wheel => {
                root.scrollWheel(wheel);
                wheel.accepted = true;
            }
        }
    }

    // crossExtent is the band here, so the overhang is how far the sheet has left the bar.
    readonly property real embeddedOverhang: !root.embedded || root.chromeless ? 0 : Math.max(0, root.farEdge ? -(root.isVertical ? root.currentVisualX : root.currentVisualY) : (root.isVertical ? root.currentVisualX + root.currentVisualWidth : root.currentVisualY + root.currentVisualHeight) - root.crossExtent)
    readonly property real joinRadius: root.notch ? root.notchRadius : Math.min(Theme.connectedCornerRadius, root.embeddedOverhang)
    // Depth is capped so the flare never passes the pill's far corner; the slider still drives the along radius.
    readonly property real joinCrossRadius: root.notch ? Math.max(0, Math.min(root.joinRadius, root.controller.compactFaceThickness - Math.min(root.controller.compactFaceThickness / 2, root.controller.pillRadius))) : root.joinRadius
    // Where the join corners sit: the band's inner edge when embedded, the screen edge for a notch.
    readonly property real joinCross: root.notch === root.farEdge ? root.crossExtent : 0
    // With a color of its own the island is painted over its overhang, and the corners take the tone of both.
    readonly property color joinColor: root.embeddedOverhang > 0 ? BlurService.borderOver(root.effectiveSurfaceColor, island.color) : root.effectiveSurfaceColor
    readonly property var joinCorners: joinChrome.item ? [joinChrome.item.leadingCorner, joinChrome.item.trailingCorner] : []

    // A Loader, not visible:, so islands and dots skip these per-frame motion bindings.
    Loader {
        id: joinChrome

        active: (root.embedded && !root.chromeless) || root.notch
        z: island.z - 1
        sourceComponent: Item {
            readonly property alias leadingCorner: leadingCorner
            readonly property alias trailingCorner: trailingCorner

            Loader {
                active: root.embedded
                sourceComponent: Item {
                    id: overhangClip
                    readonly property real shadowPad: root.shadowEnabled ? Theme.elevationRenderPadding(Theme.elevationLevel2, root.effectiveShadowDirection, Theme.spacingXS, Theme.spacingS, Theme.spacingL) : 0

                    visible: root.embeddedOverhang > 0
                    clip: true
                    x: root.isVertical ? (root.farEdge ? -root.embeddedOverhang - shadowPad : root.crossExtent) : -shadowPad
                    y: root.isVertical ? -shadowPad : (root.farEdge ? -root.embeddedOverhang - shadowPad : root.crossExtent)
                    width: root.isVertical ? root.embeddedOverhang + shadowPad : root.width + 2 * shadowPad
                    height: root.isVertical ? root.height + 2 * shadowPad : root.embeddedOverhang + shadowPad

                    Loader {
                        anchors.fill: overhang
                        active: root.shadowEnabled
                        sourceComponent: shadowComponent
                    }

                    MorphSurface {
                        id: overhang

                        motion: root.surfaceMotion
                        maskSafe: true
                        shadowAlpha: root.shadowAlpha
                        layers: root.ownColor ? 2 : 1
                        x: root.currentVisualX - overhangClip.x
                        y: root.currentVisualY - overhangClip.y
                        width: root.currentVisualWidth
                        height: root.currentVisualHeight
                        color: root.effectiveSurfaceColor
                    }
                }
            }

            GothCorner {
                id: leadingCorner

                maskSafe: true
                shadowAlpha: root.shadowAlpha
                outerShadow: island.color.a > 0 && root.embeddedOverhang > 0
                visible: root.joinRadius > 0 && root.joinCrossRadius > 0
                radiusX: root.isVertical ? root.joinCrossRadius : root.joinRadius
                radiusY: root.isVertical ? root.joinRadius : root.joinCrossRadius
                color: root.joinColor
                corner: root.isVertical ? (root.farEdge ? "topLeft" : "topRight") : (root.farEdge ? "topLeft" : "bottomLeft")
                x: root.isVertical ? (root.farEdge ? root.joinCross - radiusX : root.joinCross) : root.currentVisualX - radiusX
                y: root.isVertical ? root.currentVisualY - radiusY : (root.farEdge ? root.joinCross - radiusY : root.joinCross)
            }

            GothCorner {
                id: trailingCorner

                maskSafe: true
                shadowAlpha: root.shadowAlpha
                outerShadow: island.color.a > 0 && root.embeddedOverhang > 0
                visible: root.joinRadius > 0 && root.joinCrossRadius > 0
                radiusX: root.isVertical ? root.joinCrossRadius : root.joinRadius
                radiusY: root.isVertical ? root.joinRadius : root.joinCrossRadius
                color: root.joinColor
                corner: root.isVertical ? (root.farEdge ? "bottomLeft" : "bottomRight") : (root.farEdge ? "topRight" : "bottomRight")
                x: root.isVertical ? (root.farEdge ? root.joinCross - radiusX : root.joinCross) : root.currentVisualX + root.currentVisualWidth
                y: root.isVertical ? root.currentVisualY + root.currentVisualHeight : (root.farEdge ? root.joinCross - radiusY : root.joinCross)
            }
        }
    }

    Component {
        id: shadowComponent

        ElevationShadow {
            level: Theme.elevationLevel2
            direction: root.effectiveShadowDirection
            fallbackOffset: Theme.spacingXS
            targetColor: "transparent"
            topLeftRadius: island.topLeftRadius
            topRightRadius: island.topRightRadius
            bottomLeftRadius: island.bottomLeftRadius
            bottomRightRadius: island.bottomRightRadius
        }
    }

    Component {
        id: compactHomeComponent

        HomeCompact {
            controller: root.controller
            systemModel: root.systemModel
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: expandedHomeComponent

        HomeExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactLiveComponent
        LiveActivityFace {
            controller: root.controller
            activity: root.controller.liveEntry
            foreground: root.activityForeground
        }
    }

    Component {
        id: expandedLiveComponent
        LiveActivityFace {
            controller: root.controller
            activity: root.controller.liveEntry
            foreground: root.activityForeground
            expanded: true
        }
    }

    Component {
        id: compactMediaComponent

        MediaCompact {
            mediaModel: root.mediaModel
            controller: root.controller
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: expandedMediaComponent

        MediaExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactLauncherComponent

        DestinationCompact {
            id: launcherFace

            readonly property var launcherEntry: SettingsData.barWidgetEntry(root.controller.barConfig, "launcherButton")

            function opt(key) {
                return SettingsData.widgetOption("launcherButton", launcherFace.launcherEntry, key);
            }

            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "launcher"
            label: I18n.tr("Launcher", "island compact face: launcher label")
            leading: LauncherLogo {
                id: faceLogo

                mode: launcherFace.opt("launcherLogoMode")
                size: Math.max(12, Theme.iconSizeSmall + launcherFace.opt("launcherLogoSizeOffset"))
                appsIconColor: faceLogo.resolvedColor
                colorOverride: {
                    const mode = launcherFace.opt("launcherLogoColorOverride") || "surface";
                    return mode === "surface" ? launcherFace.foreground.toString() : mode;
                }
                brightness: launcherFace.opt("launcherLogoBrightness")
                contrast: launcherFace.opt("launcherLogoContrast")
                customPath: launcherFace.opt("launcherLogoCustomPath")
                fallbackToApps: true
            }
        }
    }

    Component {
        id: expandedLauncherComponent

        LauncherExpanded {
            controller: root.controller
            launcherController: root.launcherController
            transientSurfaceTracker: root.launcherTransientSurfaceTracker
            effectiveScreen: root.effectiveScreen
            alignedX: root.targetScreenX
            alignedY: root.targetScreenY + (root.controller.launcherExpandedTarget.faceInset ?? 0)
        }
    }

    Component {
        id: compactControlCenterComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "controlcenter"
            iconName: "tune"
            label: I18n.tr("Control Center", "island compact face: control center label")
        }
    }

    Component {
        id: expandedControlCenterComponent

        ControlCenterExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            onScreenshotRequested: mode => root.openAfterCollapse("screenshot", mode)
            effectiveScreen: root.effectiveScreen
            alignedX: root.targetScreenX
            alignedY: root.targetScreenY + (root.controller.controlCenterExpandedTarget.faceInset ?? 0)
            alignedWidth: root.targetVisualWidth
            alignedHeight: root.targetVisualHeight - (root.controller.controlCenterExpandedTarget.faceInset ?? 0)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactWallpaperComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "wallpaper"
            iconName: "wallpaper"
            label: I18n.tr("Wallpaper", "island compact face: wallpaper picker label")
        }
    }

    Component {
        id: expandedWallpaperComponent

        WallpaperExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
            effectiveScreen: root.effectiveScreen
        }
    }

    Component {
        id: compactWeatherComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "weather"
            iconName: "partly_cloudy_day"
            label: I18n.tr("Weather", "island compact face: weather label")
        }
    }

    Component {
        id: expandedWeatherComponent

        WeatherExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactWellbeingComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "wellbeing"
            iconName: "digital_wellbeing"
            label: I18n.tr("Screen time", "dashboard card and settings card title, time spent in apps")
        }
    }

    Component {
        id: expandedWellbeingComponent

        WellbeingExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactSystemComponent

        Loader {
            sourceComponent: root.systemModel.levelActivity ? compactSystemLevelComponent : root.systemModel.kind === "breakreminder" ? compactBreakReminderComponent : root.systemModel.kind === "mediaplayback" ? compactMediaPlaybackComponent : compactSystemStateComponent
        }
    }

    Component {
        id: compactMediaPlaybackComponent

        MediaPlaybackCompact {
            systemModel: root.systemModel
            controller: root.controller
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: compactBreakReminderComponent

        BreakReminderCompact {
            systemModel: root.systemModel
            controller: root.controller
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: compactSystemLevelComponent

        SystemLevelCompact {
            systemModel: root.systemModel
            controller: root.controller
            foreground: root.surfaceForeground
            isVertical: root.isVertical
            iconSize: root.controller.compactIconSize
        }
    }

    Component {
        id: compactSystemStateComponent

        SystemStateCompact {
            systemModel: root.systemModel
            controller: root.controller
            foreground: root.surfaceForeground
        }
    }

    Component {
        id: expandedSystemComponent

        SystemLevelExpanded {
            systemModel: root.systemModel
        }
    }

    Component {
        id: compactNotificationComponent

        NotificationCompact {
            foreground: root.activityForeground
            secondaryForeground: Theme.withAlpha(root.activityForeground, Theme.surfaceTextSecondary.a)
            notificationModel: root.notificationModel
            controller: root.controller
            dense: root.controller.compactDense
            iconSize: root.controller.compactIconSize
        }
    }

    Component {
        id: compactNotificationCenterComponent

        DestinationCompact {
            id: notificationCenterFace

            readonly property int unreadCount: NotificationService.notifications.length

            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "notificationcenter"
            iconName: notificationCenterFace.unreadCount > 0 ? "notifications_active" : "notifications"
            label: notificationCenterFace.unreadCount > 0 ? I18n.tr("%1 notifications", "island compact face: unread notification count").arg(notificationCenterFace.unreadCount) : I18n.tr("Notifications", "island compact face: notification center label")
        }
    }

    Component {
        id: expandedNotificationCenterComponent

        NotificationCenterExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
        }
    }

    Component {
        id: compactClipboardComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "clipboard"
            iconName: "content_paste"
            label: I18n.tr("Clipboard")
        }
    }

    Component {
        id: expandedClipboardComponent

        ClipboardExpanded {
            controller: root.controller
            transientSurfaceTracker: root.launcherTransientSurfaceTracker
            effectiveScreen: root.effectiveScreen
            alignedX: root.targetScreenX
            alignedY: root.targetScreenY + (root.controller.clipboardExpandedTarget.faceInset ?? 0)
        }
    }

    Component {
        id: compactPowerMenuComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "powermenu"
            iconName: "power_settings_new"
            label: I18n.tr("Power menu", "island compact face: power menu label")
        }
    }

    Component {
        id: expandedPowerMenuComponent

        PowerMenuExpanded {
            controller: root.controller
        }
    }

    Component {
        id: compactProfilesComponent

        DestinationCompact {
            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "profiles"
            iconName: "style"
            label: I18n.tr("Profiles", "island compact face: config profile picker label")
        }
    }

    Component {
        id: expandedProfilesComponent

        ProfilePickerExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
            effectiveScreen: root.effectiveScreen
        }
    }

    Component {
        id: compactPluginComponent

        DestinationCompact {
            readonly property var entry: DashRegistry.entry(root.controller.pluginTabId)

            controller: root.controller
            foreground: root.surfaceForeground
            activityId: "plugin"
            iconName: entry?.icon ?? ""
            label: entry?.text ?? ""
        }
    }

    Component {
        id: expandedPluginComponent

        PluginTabExpanded {
            controller: root.controller
            onWindowRequested: windowName => root.openAfterCollapse(windowName)
            resizeGeometry: root.resizeGeometry
            effectiveScreen: root.effectiveScreen
        }
    }

    Component {
        id: expandedNotificationComponent

        NotificationExpanded {
            foreground: root.activityForeground
            secondaryForeground: Theme.withAlpha(root.activityForeground, Theme.surfaceTextSecondary.a)
            bodyForeground: Theme.withAlpha(root.activityForeground, Theme.surfaceTextMedium.a)
            notificationModel: root.notificationModel
        }
    }
}
