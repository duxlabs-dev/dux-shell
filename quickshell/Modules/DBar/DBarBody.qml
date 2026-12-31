import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Modules.DIsland
import qs.Modules.SurfaceWidgets
import qs.Services
import qs.Widgets
import "../../Common/NotchMenubar.js" as NotchMenubar

Item {
    id: barWindow
    readonly property var log: Log.scoped("DBarBody")

    required property var hostWindow
    required property var rootWindow
    required property var barConfig
    required property var modelData
    readonly property var screen: modelData
    property var hyprlandOverviewLoader: rootWindow ? rootWindow.hyprlandOverviewLoader : null

    property var leftWidgetsModel
    property var centerWidgetsModel
    property var rightWidgetsModel

    readonly property bool barRevealed: inputMask.showing
    // Not editMode: SurfaceContext forwards that name to the dock strip's own edit chrome.
    readonly property bool editingWidgets: !isIsland && BarWidgetService.editingBarId === _barId && BarWidgetService.editingScreenName === screenName
    readonly property bool autoHideActive: topBarCore.autoHide
    readonly property bool fullscreenAutoHide: !barWindow.isIsland && !usesFrameBarChrome && (barConfig?.hideOnFullscreen ?? false) && hostWindow?.dBarLayer === WlrLayer.Overlay && CompositorService.isNiri && !CompositorService.overviewActiveOnScreen(screenName) && CompositorService.visibleNiriFullscreenToplevelOnScreen(screen)

    readonly property bool isIsland: barConfig?.island === true
    // Resolver-owned so the body, the frame and the dismiss window agree during the frame latch.
    readonly property var layoutInstance: ShellLayout.forConfig(screen, _barId)
    readonly property bool hostsIsland: isIsland || (layoutInstance?.hostsIsland ?? false)
    readonly property string islandChromeMode: isIsland ? "own" : usesConnectedFrameChrome && frameHosted ? "none" : "band"
    readonly property bool frameHosted: layoutInstance?.kind === "frame"
    property real hostOffsetX: 0
    property real hostOffsetY: 0
    // A free island's pill lives in IslandFreeHostWindow; this window only carries its satellites.
    readonly property bool islandFree: isIsland && SettingsData.islandFreePlacement(barConfig)
    readonly property bool islandOverlay: isIsland && (islandHost?.floating ?? SettingsData.islandSetting(barConfig, "islandFloating")) && !islandFree
    readonly property var islandHost: islandLoader.item
    readonly property real islandNotchHeight: isIsland ? ShellLayout.islandNotchHeight(screen, _dpr, barConfig) : 0
    readonly property real islandStripThickness: isIsland ? SettingsData.islandStripThickness(barConfig, islandNotchHeight) : 0
    readonly property string islandSatellitePosition: isIsland ? SettingsData.islandSetting(barConfig, "islandSatellitePosition") : "edges"
    readonly property bool islandSatellitesEnabled: !isIsland || SettingsData.islandSetting(barConfig, "islandSatellitesEnabled")
    readonly property bool islandSatellitesHugIsland: isIsland && islandSatellitePosition === "island"
    readonly property real islandSatelliteGap: isIsland ? SettingsData.islandSetting(barConfig, "islandSatelliteGap") : 0
    readonly property bool islandSatelliteBackground: isIsland && SettingsData.islandSetting(barConfig, "islandSatelliteBackground")
    readonly property real islandGothRadius: isIsland ? _wingR : 0
    readonly property color islandSurfaceColor: {
        if (islandHost)
            return islandHost.surfaceColor;
        if (!isIsland)
            return Theme.hostSurface;
        return BarMetrics.islandSurface(barConfig);
    }
    readonly property real islandSatelliteOpacity: isIsland ? SettingsData.islandSatelliteTransparency(barConfig) : 1
    readonly property real islandChromePad: isIsland ? Theme.snap((barConfig?.innerPadding ?? SettingsData.barInnerPaddingDefault) + Theme.spacingXS, _dpr) : 0
    readonly property real islandChromeInset: islandSatelliteBackground ? islandChromePad : 0
    readonly property real islandSatelliteSweep: islandSatelliteBackground && SettingsData.islandSetting(barConfig, "islandSatelliteGothCorners") ? islandGothRadius : 0
    readonly property real islandFlareClearance: ((islandHost?.notch ?? false) ? islandHost.surface.joinRadius * 2.5 : 0) + islandSatelliteSweep
    // Satellites centre on the idle pill face, not the strip; backed ones reach its far edge instead.
    readonly property bool islandSatellitesTrackPill: isIsland && !!islandHost && !islandFree
    readonly property real islandPillFace: islandSatellitesTrackPill ? islandHost.islandController.compactCross : 0
    readonly property real islandSatelliteDepth: islandSatellitesTrackPill ? Theme.px(Math.min(islandStripThickness, islandHost.outerGap + islandPillFace), _dpr) : islandStripThickness
    readonly property real islandSatelliteCrossCenter: !islandSatellitesTrackPill || islandSatelliteBackground ? islandSatelliteDepth / 2 : islandHost.outerGap + islandPillFace / 2
    readonly property real islandSatelliteCrossShift: Theme.px(islandSatelliteCrossCenter - islandStripThickness / 2, _dpr) * (axis.isFar ? -1 : 1)
    readonly property bool islandSatellitesClipToIsland: islandSatelliteBackground && !islandSatellitesHugIsland && !!islandHost
    readonly property bool islandMotionRunning: islandHost?.motionRunning ?? false
    onIslandMotionRunningChanged: {
        if (islandMotionRunning)
            return;
        _blurRebuildTimer.restart();
        topBarContent.invalidateHoverCandidateCache();
    }
    readonly property bool islandBandInteractive: isIsland && !!islandHost && !islandHost.inputSuspended && ((islandHost.scrollEnabled && islandHost.scrollEmptyStrip && !islandHost.floating) || islandHost.satelliteSurfacesOpen)
    readonly property bool scrollExtendToEdge: !isIsland && !usesFrameBarChrome && (barConfig?.scrollExtendToEdge ?? true)
    readonly property real islandAlongStart: islandSatellitesHugIsland && islandHost ? Math.round(islandHost.currentAlongPos) : 0
    readonly property real islandAlongEnd: islandSatellitesHugIsland && islandHost ? Math.round(islandHost.currentAlongPos + islandHost.currentVisualAlong) : 0
    readonly property real islandFrozenStart: !islandHost ? 0 : Math.min(isVertical ? islandHost.motionStartBounds.y : islandHost.motionStartBounds.x, islandHost.targetAlongPos)
    readonly property real islandFrozenEnd: !islandHost ? 0 : Math.max((isVertical ? islandHost.motionStartBounds.y + islandHost.motionStartBounds.height : islandHost.motionStartBounds.x + islandHost.motionStartBounds.width), islandHost.targetAlongPos + islandHost.targetVisualAlong)
    readonly property bool islandReservesStrip: isIsland && !!islandHost
    readonly property real islandStripClearance: islandSatelliteGap + islandFlareClearance + islandChromeInset
    // Target, not live extent, so widgets return as the sheet starts closing rather than after the spring settles.
    readonly property real islandReachStart: islandReservesStrip ? islandHost.targetAlongPos : 0
    readonly property real islandReachEnd: islandReservesStrip ? islandHost.targetAlongPos + islandHost.targetVisualAlong : 0
    readonly property real islandLeadingSpread: islandMotionRunning ? Math.max(0, islandAlongStart - islandFrozenStart) : 0
    readonly property real islandTrailingSpread: islandMotionRunning ? Math.max(0, islandFrozenEnd - islandAlongEnd) : 0
    readonly property real contentAlongStart: (isVertical ? barUnitInset.y + topBarContent.anchors.topMargin : barUnitInset.x + topBarContent.anchors.leftMargin)
    readonly property real contentAlongEnd: (isVertical ? barUnitInset.y + barUnitInset.height - topBarContent.anchors.bottomMargin : barUnitInset.x + barUnitInset.width - topBarContent.anchors.rightMargin)
    readonly property real leadingSectionSize: _leftSection ? (isVertical ? _leftSection.implicitHeight : _leftSection.implicitWidth) : 0
    readonly property real trailingSectionSize: _rightSection ? (isVertical ? _rightSection.implicitHeight : _rightSection.implicitWidth) : 0
    readonly property real freeSatelliteSeparation: leadingSectionSize > 0 && trailingSectionSize > 0 ? islandSatelliteGap + (islandChromeInset + islandSatelliteSweep) * 2 : 0
    readonly property real freeSatelliteStart: ((isVertical ? height : width) - leadingSectionSize - freeSatelliteSeparation - trailingSectionSize) / 2
    readonly property real islandLeadingOffset: !islandSatellitesHugIsland ? 0 : Math.max(0, islandFree ? freeSatelliteStart - contentAlongStart : islandAlongStart - islandSatelliteGap - islandFlareClearance - islandChromeInset - leadingSectionSize - contentAlongStart)
    readonly property real islandTrailingOffset: !islandSatellitesHugIsland ? 0 : Math.max(0, contentAlongEnd - (islandFree ? freeSatelliteStart + leadingSectionSize + freeSatelliteSeparation + trailingSectionSize : islandAlongEnd + islandSatelliteGap + islandFlareClearance + islandChromeInset + trailingSectionSize))
    // The band moves inside the window when a far-edge bar grows for the sheet; mapToItem alone would not notice.
    readonly property real _bandOrigin: topBarMouseArea.x + topBarMouseArea.y
    // Section rects feed the input masks and the dismiss-window holes; nothing reads them while neither is live.
    readonly property bool sectionRectsLive: clickThroughEnabled || islandSheetOut || (isIsland && !(islandHost?.inputSuspended ?? false))
    readonly property var leadingSectionRect: sectionRectsLive ? sectionRect(_leftSection, false, _revealProgress + islandLeadingOffset + islandTrailingOffset + _bandOrigin) : null
    readonly property var trailingSectionRect: sectionRectsLive ? sectionRect(_rightSection, false, _revealProgress + islandLeadingOffset + islandTrailingOffset + _bandOrigin) : null
    readonly property var centerSectionRect: sectionRectsLive ? sectionRect(_centerSection, true, _revealProgress + _bandOrigin) : null
    property Item islandSlot: null
    readonly property bool configVisible: barConfig?.visible ?? true
    onConfigVisibleChanged: {
        if (!configVisible)
            islandHost?.islandController.requestCollapse();
    }

    function processScrollWheel(wheel) {
        scrollArea.processWheel(wheel);
    }

    function pointerMovedToIsland() {
        topBarContent.pointerMovedToIsland();
    }

    function pointInActiveHoverSafeZone(gx, gy) {
        return topBarContent.pointInActiveHoverSafeZone(gx, gy);
    }

    function pointInIslandSatellite(sourceItem, x, y) {
        if (!islandSatellitesEnabled)
            return false;
        const sections = [_leftSection, _rightSection];
        for (let i = 0; i < sections.length; i++) {
            const section = sections[i];
            if (!section || !section.visible || section.implicitWidth <= 0 || section.implicitHeight <= 0)
                continue;
            const p = sourceItem.mapToItem(section, x, y);
            if (p.x >= 0 && p.x < section.implicitWidth && p.y >= 0 && p.y < section.implicitHeight)
                return true;
        }
        return false;
    }

    property var controlCenterButtonRef: null
    property var clockButtonRef: null
    property var systemUpdateButtonRef: null

    function revealWidgetItem(item) {
        topBarCore.revealSticky = true;
        topBarCore.evaluateReveal();
    }

    function widgetForType(widgetId) {
        return BarWidgetService.resolveWidget(widgetId, {
            screenName: screen?.name,
            barId: barConfig?.id,
            kind: "bar"
        })?.item ?? null;
    }

    function triggerSystemUpdate() {
        if (BarWidgetService.triggerWidgetPopout("systemUpdate", {
            screenName: screen?.name,
            barId: barConfig?.id,
            kind: "bar"
        }))
            return;
        const loader = PopoutService.systemUpdateLoader;
        if (!loader)
            return;
        loader.active = true;
        if (!loader.item)
            return;
        loader.item.screen = screen;
        positionUnresolvedPopout(loader.item, systemUpdateButtonRef);
        PopoutManager.requestPopout(loader.item, undefined, "systemUpdate");
    }

    function positionUnresolvedPopout(popout, item) {
        const section = item?.section || "right";
        const anchor = item ?? dashSectionItem(section);
        if (anchor)
            topBarContent.surfaceContext.positionPopout(popout, anchor, section);
    }

    function triggerControlCenter() {
        if (BarWidgetService.triggerWidgetPopout("controlCenterButton", {
            screenName: screen?.name,
            barId: barConfig?.id,
            kind: "bar"
        }))
            return;
        const loader = PopoutService.controlCenterLoader;
        if (!loader)
            return;
        loader.active = true;
        if (!loader.item)
            return;
        loader.item.triggerScreen = screen;
        positionUnresolvedPopout(loader.item, controlCenterButtonRef);
        loader.item.toggle();
        if (loader.item.shouldBeVisible && NetworkService.wifiEnabled)
            NetworkService.scanWifi();
    }

    function runBarClickAction(action, clickItem, clickX, clickY) {
        switch (action) {
        case "control-center":
            if ((barConfig?.clickActionFollowMouse ?? false) && triggerControlCenterAt(clickItem, clickX, clickY))
                return true;
            triggerControlCenter();
            return true;
        case "spotlight":
            PopoutService.toggleDankLauncherV2();
            return true;
        case "close-window":
            ToplevelManager.activeToplevel?.close();
            return true;
        case "settings":
            PopoutService.toggleSettings();
            return true;
        case "edit-widgets":
            if (isIsland)
                return false;
            PopoutManager.dismissAllForScreen(screenName);
            BarWidgetService.startBarEdit(_barId, screenName);
            return true;
        case "toggle-mute":
            if (!AudioService.sink?.audio)
                return false;
            AudioService.toggleMute();
            return true;
        }
        return false;
    }

    function handleEmptyBarClick(button, clickItem, clickX, clickY) {
        let action = "";
        if (button === Qt.MiddleButton)
            action = barConfig?.middleClickAction ?? "none";
        else if (button === Qt.RightButton)
            action = barConfig?.rightClickAction ?? "edit-widgets";
        return action ? runBarClickAction(action, clickItem, clickX, clickY) : false;
    }

    function triggerControlCenterAt(clickItem, clickX, clickY) {
        const loader = PopoutService.controlCenterLoader;
        if (!loader)
            return false;
        loader.active = true;
        if (!loader.item)
            return false;
        const popout = PopoutService.controlCenterPopout ?? loader.item;
        const context = topBarContent.surfaceContext;
        const point = context?.screenPoint(clickItem, clickX, clickY) ?? null;
        if (popout?.setTriggerPosition && point) {
            const thickness = context.thickness;
            const spacing = barWindow.effectiveSpacing;
            const position = barConfig?.position ?? 0;
            const trigger = SettingsData.getPopupTriggerPosition(point, screen, thickness, 1, spacing, position, barConfig);
            popout.setTriggerPosition(trigger.x, trigger.y, trigger.width, "center", screen, position, thickness, spacing, barConfig, clickItem);
        }
        loader.item.triggerScreen = screen;
        loader.item.toggle();
        if (loader.item.shouldBeVisible && NetworkService.wifiEnabled)
            NetworkService.scanWifi();
        return true;
    }

    function dashSectionItem(section) {
        const vertical = barWindow.isVertical;
        switch (section) {
        case "left":
            return vertical ? topBarContent.vLeftSection : topBarContent.hLeftSection;
        case "right":
            return vertical ? topBarContent.vRightSection : topBarContent.hRightSection;
        default:
            return vertical ? topBarContent.vCenterSection : topBarContent.hCenterSection;
        }
    }

    function positionDash(popout, position) {
        const clock = widgetForType("clock");
        const explicit = position === "left" || position === "center" || position === "right";
        const section = explicit ? position : (clock?.section || "center");
        const sectionItem = dashSectionItem(section);
        const anchorClock = clock && (!explicit && (section !== "center" || (hostsIsland && SettingsData.islandWidgetSection(barConfig) === "center")) || !sectionItem);
        const item = anchorClock ? clock : sectionItem;
        if (!item || !topBarContent.surfaceContext.positionPopout(popout, item, section, anchorClock ? undefined : sectionItem))
            popout.triggerScreen = barWindow.screen;
        return section;
    }

    function triggerDashTab(tabId, position) {
        const loader = PopoutService.dankDashPopoutLoader;
        if (!loader)
            return false;
        loader.active = true;
        if (!loader.item) {
            return false;
        }

        revealWidgetItem(null);
        const section = positionDash(loader.item, position);
        if (loader.item.requestTab)
            loader.item.requestTab(tabId);
        PopoutManager.requestPopout(loader.item, undefined, (barConfig?.id ?? "default") + "-" + section + "-" + tabId);
        return true;
    }

    function triggerWallpaperBrowser() {
        triggerDashTab("wallpaper");
    }

    property var blurRegion: null
    property var _blurWidgetItems: []
    // Alpha of what the pills sit on (bar or island satellites), 0 if nothing.
    readonly property real _blurSurfaceAlpha: !isIsland ? _backgroundAlpha : islandSatelliteBackground && islandSatellitesEnabled ? islandSatelliteOpacity : 0
    readonly property real blurShadowAlpha: isIsland ? 0 : barBackground.shadowAlpha
    // With nothing behind a pill, the blur mask hides its blur until an opacity fade is nearly done.
    readonly property bool pillFadeHidesBlur: _blurSurfaceAlpha <= 0 && BarMetrics.widgetFill(barConfig).a > 0 && BarMetrics.widgetFill(barConfig).a < 1 && BlurService.maskCut(hostWindow) > 0
    readonly property real _islandExpandedAlpha: SettingsData.islandSetting(barConfig, "islandExpandedOpacity")
    // From a clear compact fill, the color animation fades the expanded one in. A hosted island needs its own color to paint one.
    readonly property bool blurFadesIn: hostsIsland && !islandFree && _backgroundAlpha <= 0 && _islandExpandedAlpha > 0 && _islandExpandedAlpha < 1 && (isIsland ? !SettingsData.islandSetting(barConfig, "islandHighContrast") : !!(SettingsData.islandSetting(barConfig, "islandExpandedColor") || SettingsData.islandSetting(barConfig, "islandActivityColors")))
    // Lowest settled alpha among the translucent fills blurRegion covers, 1 without any.
    readonly property real blurFillAlpha: {
        if (FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome)
            return 1;
        const setting = key => SettingsData.islandSetting(barConfig, key);
        const alphas = [_blurSurfaceAlpha];
        if (hostsIsland && !islandFree && !(isIsland && setting("islandHighContrast"))) {
            alphas.push(SettingsData.barTransparency(barConfig));
            // Without a color of its own, an island in a normal bar wears the bar's fill.
            if (isIsland || setting("islandExpandedColor") || setting("islandActivityColors"))
                alphas.push(setting("islandExpandedOpacity"));
        }
        if (_blurSurfaceAlpha <= 0 && _blurWidgetItems.length > 0)
            alphas.push(BarMetrics.widgetFill(barConfig).a);
        return BlurService.lowestAlpha(alphas);
    }

    function registerBlurWidget(item) {
        if (_blurWidgetItems.indexOf(item) >= 0)
            return;
        _blurWidgetItems = _blurWidgetItems.concat([item]);
        _blurRebuildTimer.restart();
    }

    function unregisterBlurWidget(item) {
        const idx = _blurWidgetItems.indexOf(item);
        if (idx < 0)
            return;
        const arr = _blurWidgetItems.slice();
        arr.splice(idx, 1);
        _blurWidgetItems = arr;
        _blurRebuildTimer.restart();
    }

    function refreshBlurRegion() {
        if (!blurRegion)
            return;
        blurRegion.changed();
    }

    Timer {
        id: _blurRebuildTimer
        interval: 0
        onTriggered: barBlur.rebuild()
    }

    onUsesConnectedFrameChromeChanged: _blurRebuildTimer.restart()
    // Rebuild immediately so the bar region never overlaps FrameWindow's during chrome handoff
    onUsesFrameBarChromeChanged: barBlur.rebuild()
    onBarRevealedChanged: {
        barBlur.rebuild();
        if (!barRevealed && editingWidgets)
            BarWidgetService.stopBarEdit();
    }

    component SurfaceBlurRegion: BlurRegion {
        targetWindow: barWindow.hostWindow
        fillAlpha: barWindow._blurSurfaceAlpha
        shadowAlpha: barWindow.blurShadowAlpha
    }

    Component {
        id: blurRegionComp
        Region {}
    }

    Component {
        id: blurBarRegionComp

        SurfaceBlurRegion {
            maskSafe: !barChromeLoader.joined && !(barWindow.barConfig?.borderEnabled ?? false)
            x: topBarMouseArea.x + barUnitInset.x + topBarSlide.x
            y: topBarMouseArea.y + barUnitInset.y + topBarSlide.y
            width: barUnitInset.width
            height: barUnitInset.height
            radius: barBackground.rt
        }
    }

    Component {
        id: blurSubRegionComp
        BlurRegion {
            property Item w

            targetWindow: barWindow.hostWindow
            fillAlpha: BarMetrics.widgetFill(barWindow.barConfig).a
            backdropAlpha: barWindow._blurSurfaceAlpha
            item: w
            radius: w?.blurRadius ?? Theme.cornerRadius
            topLeftRadius: w?.blurTopLeftRadius ?? radius
            topRightRadius: w?.blurTopRightRadius ?? radius
            bottomLeftRadius: w?.blurBottomLeftRadius ?? radius
            bottomRightRadius: w?.blurBottomRightRadius ?? radius
        }
    }

    Component {
        id: blurWingRegionComp

        SurfaceBlurRegion {
            id: wingRegion

            property var wing
            maskSafe: !barChromeLoader.joined && !(barWindow.barConfig?.borderEnabled ?? false)

            readonly property real sx: topBarMouseArea.x + barUnitInset.x + topBarSlide.x + barBackground.x
            readonly property real sy: topBarMouseArea.y + barUnitInset.y + topBarSlide.y + barBackground.y

            x: sx + wing.x
            y: sy + wing.y
            width: wing.shaped ? wing.width : 0
            height: wing.height

            Region {
                intersection: Intersection.Subtract
                shape: RegionShape.Ellipse
                x: wingRegion.x + wingRegion.wing.discRect.x
                y: wingRegion.y + wingRegion.wing.discRect.y
                width: wingRegion.wing.discRect.width
                height: wingRegion.wing.discRect.height
            }
        }
    }

    Component {
        id: blurIslandRegionComp

        // Region geometry is int; round inward so the region stays inside the antialiased fill.
        SurfaceBlurRegion {
            fillAlpha: barWindow.islandHost?.surfaceOpacity ?? 1
            maskSafe: !barChromeLoader.joined

            readonly property real left: topBarMouseArea.x + islandLoader.x + topBarSlide.x + (barWindow.islandHost?.currentVisualX ?? 0)
            readonly property real top: topBarMouseArea.y + islandLoader.y + topBarSlide.y + (barWindow.islandHost?.currentVisualY ?? 0)

            x: Math.ceil(left)
            y: Math.ceil(top)
            width: Math.max(0, Math.floor(left + (barWindow.islandHost?.currentVisualWidth ?? 0)) - x)
            height: Math.max(0, Math.floor(top + (barWindow.islandHost?.currentVisualHeight ?? 0)) - y)
            topLeftRadius: Math.ceil(barWindow.islandHost?.surface.surfaceMotion.currentTopLeftRadius ?? 0)
            topRightRadius: Math.ceil(barWindow.islandHost?.surface.surfaceMotion.currentTopRightRadius ?? 0)
            bottomLeftRadius: Math.ceil(barWindow.islandHost?.surface.surfaceMotion.currentBottomLeftRadius ?? 0)
            bottomRightRadius: Math.ceil(barWindow.islandHost?.surface.surfaceMotion.currentBottomRightRadius ?? 0)
        }
    }

    Component {
        id: blurIslandJoinRegionComp

        // Overlaps the island body by a pixel on the join side so the body's inward rounding leaves no unblurred seam.
        SurfaceBlurRegion {
            id: joinRegion

            fillAlpha: corner?.color.a ?? 1
            maskSafe: !barChromeLoader.joined

            property GothCorner corner
            property bool trailing: false

            readonly property real cx: topBarMouseArea.x + islandLoader.x + topBarSlide.x + corner.x
            readonly property real cy: topBarMouseArea.y + islandLoader.y + topBarSlide.y + corner.y
            readonly property bool vertical: barWindow.isVertical
            readonly property real alongFrom: vertical ? cy : cx
            readonly property real alongTo: vertical ? cy + corner.height : cx + corner.width
            readonly property real crossFrom: vertical ? cx : cy
            readonly property real crossTo: vertical ? cx + corner.width : cy + corner.height
            readonly property int alongStart: trailing ? Math.floor(alongFrom) - 1 : Math.ceil(alongFrom)
            readonly property int alongEnd: trailing ? Math.floor(alongTo) : Math.ceil(alongTo) + 1
            readonly property int crossStart: Math.ceil(crossFrom)
            readonly property int crossEnd: Math.floor(crossTo)

            x: vertical ? crossStart : alongStart
            y: vertical ? alongStart : crossStart
            width: Math.max(0, vertical ? crossEnd - crossStart : alongEnd - alongStart)
            height: Math.max(0, vertical ? alongEnd - alongStart : crossEnd - crossStart)

            Region {
                intersection: Intersection.Subtract
                shape: RegionShape.Ellipse
                x: Math.round(joinRegion.cx + joinRegion.corner.discRect.x)
                y: Math.round(joinRegion.cy + joinRegion.corner.discRect.y)
                width: Math.round(joinRegion.corner.discRect.width)
                height: Math.round(joinRegion.corner.discRect.height)
            }
        }
    }

    Component {
        id: blurChromeRegionComp

        SurfaceBlurRegion {
            property Item chrome
            property string rectKey
            property string cornerKey

            // Before the popout emerges the satellites' own rounded regions cover them.
            readonly property vector4d rect: chrome?.emerged > 0 ? chrome[rectKey] : Qt.vector4d(0, 0, 0, 0)
            readonly property vector4d corner: chrome?.[cornerKey] ?? Qt.vector4d(0, 0, 0, 0)

            x: Math.round(rect.x + topBarSlide.x)
            y: Math.round(rect.y + topBarSlide.y)
            width: Math.round(rect.x + rect.z + topBarSlide.x) - x
            height: Math.round(rect.y + rect.w + topBarSlide.y) - y
            // The shader rounds a corner no further than half the rect's short side.
            readonly property real cap: Math.min(width, height) / 2

            topLeftRadius: Math.round(Math.min(corner.x, cap))
            topRightRadius: Math.round(Math.min(corner.y, cap))
            bottomRightRadius: Math.round(Math.min(corner.z, cap))
            bottomLeftRadius: Math.round(Math.min(corner.w, cap))
        }
    }

    Component {
        id: blurChromeFilletComp

        SurfaceBlurRegion {
            property Item chrome
            property string filletKey

            readonly property var fillet: chrome?.[filletKey]
            readonly property vector4d square: fillet?.square ?? Qt.vector4d(0, 0, 0, 0)
            readonly property vector4d disc: fillet?.disc ?? Qt.vector4d(0, 0, 0, 0)

            x: Math.round(square.x + topBarSlide.x)
            y: Math.round(square.y + topBarSlide.y)
            width: Math.round(square.x + square.z + topBarSlide.x) - x
            height: Math.round(square.y + square.w + topBarSlide.y) - y

            Region {
                intersection: Intersection.Subtract
                shape: RegionShape.Ellipse
                x: Math.round(disc.x + topBarSlide.x)
                y: Math.round(disc.y + topBarSlide.y)
                width: Math.round(disc.x + disc.z + topBarSlide.x) - x
                height: Math.round(disc.y + disc.w + topBarSlide.y) - y
            }
        }
    }

    Component {
        id: blurSatelliteRegionComp

        // Sweeps hang off the body's integer bounds; converting each rect on its own could open a seam between them.
        SurfaceBlurRegion {
            id: satelliteRegion

            property Item surface
            maskSafe: !barWindow.barPaintsPopouts

            readonly property real sx: topBarMouseArea.x + barUnitInset.x + topBarSlide.x + surface.x
            readonly property real sy: topBarMouseArea.y + barUnitInset.y + topBarSlide.y + surface.y
            readonly property bool horizontal: !surface.isVertical
            readonly property bool far: surface.crossFar
            readonly property int startR: Math.round(surface.alongStartRadius)
            readonly property int endR: Math.round(surface.alongEndRadius)
            readonly property int alongStart: Math.ceil(horizontal ? sx : sy)
            readonly property int along: Math.max(0, Math.floor(horizontal ? sx + surface.width : sy + surface.height) - alongStart)
            readonly property int crossStart: Math.ceil(horizontal ? sy : sx)
            readonly property int cross: Math.max(0, Math.floor(horizontal ? sy + surface.height : sx + surface.width) - crossStart)
            readonly property int startAlongR: Math.round(surface.startAlongR)
            readonly property int startCrossR: Math.round(surface.startCrossR)
            readonly property int endAlongR: Math.round(surface.endAlongR)
            readonly property int endCrossR: Math.round(surface.endCrossR)
            readonly property rect startSweep: localRect(surface.startAttached ? 0 : -startAlongR, surface.startAttached ? cross : 0, startAlongR, startCrossR)
            readonly property rect startDisc: localRect(surface.startAttached ? 0 : -startAlongR * 2, surface.startAttached ? cross : 0, startAlongR * 2, startCrossR * 2)
            readonly property rect endSweep: localRect(surface.endAttached ? along - endAlongR : along, surface.endAttached ? cross : 0, endAlongR, endCrossR)
            readonly property rect endDisc: localRect(surface.endAttached ? along - endAlongR * 2 : along, surface.endAttached ? cross : 0, endAlongR * 2, endCrossR * 2)

            function localRect(cx, cy, cw, ch) {
                if (horizontal)
                    return far ? Qt.rect(alongStart + cx, crossStart + cross - cy - ch, cw, ch) : Qt.rect(alongStart + cx, crossStart + cy, cw, ch);
                return far ? Qt.rect(crossStart + cross - cy - ch, alongStart + cx, ch, cw) : Qt.rect(crossStart + cy, alongStart + along - cx - cw, ch, cw);
            }

            x: horizontal ? alongStart : crossStart
            y: horizontal ? crossStart : alongStart
            width: horizontal ? along : cross
            height: horizontal ? cross : along
            topLeftRadius: far ? startR : 0
            topRightRadius: horizontal ? (far ? endR : 0) : (far ? 0 : startR)
            bottomLeftRadius: horizontal ? (far ? 0 : startR) : (far ? endR : 0)
            bottomRightRadius: far ? 0 : endR

            Region {
                x: satelliteRegion.startSweep.x
                y: satelliteRegion.startSweep.y
                width: satelliteRegion.startSweep.width
                height: satelliteRegion.startSweep.height

                Region {
                    intersection: Intersection.Subtract
                    shape: RegionShape.Ellipse
                    x: satelliteRegion.startDisc.x
                    y: satelliteRegion.startDisc.y
                    width: satelliteRegion.startDisc.width
                    height: satelliteRegion.startDisc.height
                }
            }

            Region {
                x: satelliteRegion.endSweep.x
                y: satelliteRegion.endSweep.y
                width: satelliteRegion.endSweep.width
                height: satelliteRegion.endSweep.height

                Region {
                    intersection: Intersection.Subtract
                    shape: RegionShape.Ellipse
                    x: satelliteRegion.endDisc.x
                    y: satelliteRegion.endDisc.y
                    width: satelliteRegion.endDisc.width
                    height: satelliteRegion.endDisc.height
                }
            }
        }
    }

    Component {
        id: blurCornerRegionComp

        // The surface paints square corners at the attached edge and the wing roots (#2975); re-add what the body radius rounds off
        SurfaceBlurRegion {
            id: cornerRegion

            property bool atRight: false
            property bool atBottom: false
            maskSafe: !barChromeLoader.joined && !(barWindow.barConfig?.borderEnabled ?? false)

            readonly property real r: barBackground.rt
            readonly property bool attachedEdgeCorner: (barBackground.isTop && !atBottom) || (barBackground.isBottom && atBottom) || (barBackground.isLeft && !atRight) || (barBackground.isRight && atRight)
            readonly property bool wingEdgeCorner: (barBackground.isTop && atBottom) || (barBackground.isBottom && !atBottom) || (barBackground.isLeft && atRight) || (barBackground.isRight && !atRight)
            readonly property bool gothCorner: barBackground.alongWings ? attachedEdgeCorner : wingEdgeCorner
            readonly property bool squared: (barBackground.edgeAttached && attachedEdgeCorner) || (barBackground.gothEnabled && gothCorner)

            // Whole pixels covering the full corner box, since the body's fractional radius is cut inward.
            readonly property int box: Math.ceil(r)

            x: Math.trunc(topBarMouseArea.x + barUnitInset.x + topBarSlide.x) + (atRight ? Math.trunc(barUnitInset.width) - box : 0)
            y: Math.trunc(topBarMouseArea.y + barUnitInset.y + topBarSlide.y) + (atBottom ? Math.trunc(barUnitInset.height) - box : 0)
            width: squared ? box : 0
            height: squared ? box : 0
        }
    }

    Item {
        id: barBlur
        visible: false

        readonly property bool barHasTransparency: !barWindow.isIsland && barWindow._backgroundAlpha > 0 && barWindow._backgroundAlpha < 1
        readonly property bool islandTranslucent: !!barWindow.islandHost && barWindow.islandHost.surfaceOpacity > 0 && barWindow.islandHost.surfaceOpacity < 1
        readonly property list<Item> islandJoinCorners: barWindow.islandHost?.surface.joinCorners ?? []
        readonly property bool satelliteTranslucent: barWindow.isIsland && barWindow._blurSurfaceAlpha > 0 && barWindow._blurSurfaceAlpha < 1

        function rebuild() {
            teardown();
            if (!BlurService.enabled || !BlurService.available)
                return;
            if (!barWindow.barRevealed && CompositorService.isHyprland)
                return;
            // FrameWindow owns the blur region for the whole edge while the bar wears frame chrome
            if (FrameTransitionState.effectiveFrameEnabled && barWindow.usesFrameBarChrome)
                return;

            const widgets = barWindow.contentRevealed ? barWindow._blurWidgetItems.filter(w => w && w.visible && w.width > 0 && w.height > 0) : [];
            const hasBar = barHasTransparency;
            if (!hasBar && widgets.length === 0 && !islandTranslucent && !satelliteTranslucent)
                return;

            const region = blurRegionComp.createObject(barWindow);
            if (!region) {
                log.warn("BarBlur: Failed to create blur region");
                return;
            }

            const subRegions = [];
            if (hasBar)
                subRegions.push(blurBarRegionComp.createObject(region));
            if (islandTranslucent) {
                const islandSub = blurIslandRegionComp.createObject(region);
                if (islandSub)
                    subRegions.push(islandSub);
                for (let i = 0; i < islandJoinCorners.length; i++) {
                    const sub = blurIslandJoinRegionComp.createObject(region, {
                        corner: islandJoinCorners[i],
                        trailing: i === 1
                    });
                    if (sub)
                        subRegions.push(sub);
                }
            }
            if (satelliteTranslucent) {
                for (const surface of [leadingSatelliteSurface, trailingSatelliteSurface]) {
                    const sub = blurSatelliteRegionComp.createObject(region, {
                        surface: surface
                    });
                    if (sub)
                        subRegions.push(sub);
                }
            }
            if ((satelliteTranslucent || hasBar) && barChromeLoader.item) {
                for (const key of ["startFillet", "endFillet", "startWing", "endWing"]) {
                    const sub = blurChromeFilletComp.createObject(region, {
                        chrome: barChromeLoader.item,
                        filletKey: key
                    });
                    if (sub)
                        subRegions.push(sub);
                }
                for (const key of ["lead", "trail", "body"]) {
                    const sub = blurChromeRegionComp.createObject(region, {
                        chrome: barChromeLoader.item,
                        rectKey: key + "Rect",
                        cornerKey: key + "Corner"
                    });
                    if (sub)
                        subRegions.push(sub);
                }
            }
            for (let i = 0; i < widgets.length; i++) {
                const sub = blurSubRegionComp.createObject(region, {
                    w: widgets[i]
                });
                if (sub)
                    subRegions.push(sub);
            }

            if (hasBar && barBackground.gothEnabled && barWindow._wingR > 0) {
                for (const wingItem of [barBackground.leadingWing, barBackground.trailingWing]) {
                    const wing = blurWingRegionComp.createObject(region, {
                        wing: wingItem
                    });
                    if (wing)
                        subRegions.push(wing);
                }
            }

            if (hasBar) {
                for (const atRight of [false, true]) {
                    for (const atBottom of [false, true]) {
                        const corner = blurCornerRegionComp.createObject(region, {
                            atRight: atRight,
                            atBottom: atBottom
                        });
                        if (corner)
                            subRegions.push(corner);
                    }
                }
            }

            region.regions = subRegions;

            barWindow.blurRegion = region;
        }

        function teardown() {
            const old = barWindow.blurRegion;
            if (!old)
                return;
            barWindow.blurRegion = null;
            old.destroy();
        }

        onBarHasTransparencyChanged: _blurRebuildTimer.restart()
        onIslandTranslucentChanged: _blurRebuildTimer.restart()
        onIslandJoinCornersChanged: _blurRebuildTimer.restart()
        onSatelliteTranslucentChanged: _blurRebuildTimer.restart()

        readonly property bool blurServiceEnabled: BlurService.enabled
        readonly property bool frameEffectiveEnabled: FrameTransitionState.effectiveFrameEnabled

        onBlurServiceEnabledChanged: rebuild()
        onFrameEffectiveEnabledChanged: rebuild()

        Component.onCompleted: rebuild()
        Component.onDestruction: teardown()
    }

    property alias axis: axis

    AxisContext {
        id: axis
        edge: {
            switch (barConfig?.position ?? 0) {
            case SettingsData.Position.Top:
                return "top";
            case SettingsData.Position.Bottom:
                return "bottom";
            case SettingsData.Position.Left:
                return "left";
            case SettingsData.Position.Right:
                return "right";
            default:
                return "top";
            }
        }
    }

    readonly property bool isVertical: axis.isVertical

    readonly property var _rawScreenNotch: !isVertical && !isIsland && barPos === SettingsData.Position.Top ? DMSService.notchCutout(screen, _dpr) : null
    readonly property bool notchBlackoutActive: !(FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome) && NotchMenubar.isActive(barConfig, _rawScreenNotch) && (layoutInstance?.rowOffset ?? 0) < (_rawScreenNotch?.height ?? 0)
    readonly property bool notchTopCornersActive: notchBlackoutActive && NotchMenubar.cornersActive(barConfig, _rawScreenNotch)
    readonly property real notchCornerRadius: notchTopCornersActive ? NotchMenubar.cornerRadius(barConfig, _dpr) : 0

    readonly property color _hostSurface: notchBlackoutActive ? Theme.notchSurface : SettingsData.barSurfaceColor(barConfig)
    readonly property string _barId: barConfig?.id ?? "default"
    readonly property real _backgroundAlpha: notchBlackoutActive ? 1.0 : SettingsData.barTransparency(barConfig)
    readonly property color _bgColor: (FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome) ? Theme.frameSurfaceColor : Theme.withAlpha(_hostSurface, _backgroundAlpha)
    readonly property real _dpr: CompositorService.getScreenScale(barWindow.screen)

    property string screenName: modelData?.name ?? ""

    readonly property bool usesConnectedFrameChrome: CompositorService.usesConnectedFrameChromeForScreen(screenName)
    readonly property bool usesFrameBarChrome: CompositorService.frameWindowVisibleForScreen(screenName)
    readonly property var renderBarConfig: SettingsData.effectiveBarConfigForRender(barConfig, usesFrameBarChrome)

    property bool gothCornersEnabled: renderBarConfig?.gothCornersEnabled ?? false
    readonly property real _wingR: BarMetrics.gothRadius(renderBarConfig)

    // Shadow buffer: extra window space for shadow to render beyond bar bounds
    readonly property bool _shadowActive: !notchBlackoutActive && Theme.elevationEnabled && (typeof SettingsData !== "undefined" ? (SettingsData.barElevationEnabled ?? true) : false)
    readonly property real _shadowBuffer: {
        if (!_shadowActive)
            return 0;
        const hasOverride = (renderBarConfig?.shadowIntensity ?? 0) > 0;
        if (hasOverride) {
            const blur = (renderBarConfig.shadowIntensity ?? 0) * 0.2;
            const offset = blur * 0.5;
            return Theme.snap(Math.max(16, blur + offset + 8), _dpr);
        }
        return Theme.snap(Theme.elevationRenderPadding(Theme.elevationLevel2, "top", 4, 8, 16), _dpr);
    }

    // Flatten/spacing collapse for maximized windows only applies to frame-integrated layout
    readonly property bool flattenForMaximizedWindow: !FrameTransitionState.effectiveFrameEnabled || usesFrameBarChrome

    property bool hasMaximizedToplevel: false
    property bool shouldHideForWindows: false

    function _updateHasMaximizedToplevel() {
        hasMaximizedToplevel = (barConfig?.maximizeDetection ?? true) && CompositorService.maximizedWindowOnScreen(screenName);
    }

    function _updateShouldHideForWindows() {
        if (!(barConfig?.showOnWindowsOpen ?? false) || !(barConfig?.autoHide ?? false)) {
            shouldHideForWindows = false;
            return;
        }
        shouldHideForWindows = CompositorService.windowsHideBar(screenName, barConfig?.position ?? 0, barWindow.effectiveBarThickness + (barConfig?.spacing ?? 4), barWindow.screen?.width ?? 0, barWindow.screen?.height ?? 0);
    }

    readonly property bool edgeAttached: (notchBlackoutActive || (barConfig?.attachToScreenEdge ?? false)) && !(FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome)
    readonly property string barLengthMode: isIsland || notchBlackoutActive || (FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome) ? "full" : (barConfig?.barLengthMode ?? "full")
    readonly property bool fitToWidgets: barLengthMode === "fit"
    readonly property bool spansEdge: barLengthMode === "full" && (notchBlackoutActive || (FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome) || (barConfig?.barLengthPadding ?? 0) <= 0)
    property bool _fitSettled: false
    property real effectiveSpacing: isIsland || notchBlackoutActive || (FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome) ? 0 : ((edgeAttached || (flattenForMaximizedWindow && hasMaximizedToplevel)) ? 0 : (barConfig?.spacing ?? 4))

    property real renderedSpacing: effectiveSpacing
    readonly property real surfaceSpacing: Math.max(effectiveSpacing, renderedSpacing)

    Behavior on renderedSpacing {
        enabled: (barWindow.hostWindow?.visible ?? false) && !Theme.reduceMotion
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
        }
    }

    readonly property int notificationCount: NotificationService.notifications.length
    readonly property real effectiveBarThickness: (FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome) ? SettingsData.frameBarSize : notchBlackoutActive ? NotchMenubar.thickness(barConfig, _rawScreenNotch, _dpr) : Theme.barThickness(barConfig?.innerPadding ?? SettingsData.barInnerPaddingDefault, _dpr)
    readonly property real effectiveBarLengthPadding: {
        if (notchBlackoutActive)
            return 0;
        if (barLengthMode === "percent") {
            const percent = Math.min(100, Math.max(10, barConfig?.barLengthPercent ?? 80));
            return fittedAvailableLength * (1 - percent / 100) / 2;
        }
        if ((FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome) || (flattenForMaximizedWindow && hasMaximizedToplevel))
            return 0;
        const pad = Math.max(0, barConfig?.barLengthPadding ?? 0);
        const length = isVertical ? height : width;
        return length > 0 ? Math.min(pad, Math.max(0, length / 2 - renderedSpacing)) : pad;
    }
    readonly property real fittedAvailableLength: {
        const length = isVertical ? topBarMouseArea.height : topBarMouseArea.width;
        const startGap = isVertical && hasAdjacentTopBar ? 0 : renderedSpacing;
        const endGap = isVertical && hasAdjacentBottomBar ? 0 : renderedSpacing;
        return Math.max(0, length - startGap - endGap);
    }
    property real fittedLeadingPad: fitToWidgets ? Math.max(0, topBarContent.fittedLeadingPad) : 0
    property real fittedTrailingPad: fitToWidgets ? Math.max(0, topBarContent.fittedTrailingPad) : 0
    readonly property int lengthPaddingStartPx: Theme.px(fitToWidgets ? fittedLeadingPad : effectiveBarLengthPadding, _dpr)
    readonly property int lengthPaddingEndPx: Theme.px(fitToWidgets ? fittedTrailingPad : effectiveBarLengthPadding, _dpr)
    readonly property bool fitAnimated: fitToWidgets && _fitSettled && (hostWindow?.visible ?? false) && !Theme.reduceMotion

    Behavior on fittedLeadingPad {
        enabled: barWindow.fitAnimated
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
        }
    }

    Behavior on fittedTrailingPad {
        enabled: barWindow.fitAnimated
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
        }
    }

    DeferredAction {
        id: fitSettle
        onTriggered: barWindow._fitSettled = true
    }
    readonly property bool effectiveOpenOnOverview: (FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome) ? SettingsData.frameShowOnOverview : (barConfig?.openOnOverview ?? false)
    readonly property real widgetThickness: notchBlackoutActive ? NotchMenubar.widgetThickness(effectiveBarThickness, Theme.barWidgetThickness(barConfig?.innerPadding ?? SettingsData.barInnerPaddingDefault, _dpr), _dpr) : Theme.barWidgetThickness(barConfig?.innerPadding ?? SettingsData.barInnerPaddingDefault, _dpr)

    readonly property bool hasAdjacentTopBar: isVertical && ShellLayout.adjacentBar(screen, "top", barConfig) !== null
    readonly property bool hasAdjacentBottomBar: isVertical && ShellLayout.adjacentBar(screen, "bottom", barConfig) !== null
    readonly property bool hasAdjacentLeftBar: !isVertical && ShellLayout.adjacentBar(screen, "left", barConfig) !== null
    readonly property bool hasAdjacentRightBar: !isVertical && ShellLayout.adjacentBar(screen, "right", barConfig) !== null

    readonly property real taskbarStartInset: SettingsData.taskbarInsetForEdge(screen, isVertical ? "top" : "left")
    readonly property real taskbarEndInset: SettingsData.taskbarInsetForEdge(screen, isVertical ? "bottom" : "right")

    readonly property real _gothWingHeight: !notchTopCornersActive && (renderBarConfig?.gothCornersEnabled ?? false) && !hasMaximizedToplevel && spansEdge ? _wingR : 0
    readonly property real barSurfaceThickness: Theme.px(effectiveBarThickness + surfaceSpacing + Math.max(_gothWingHeight, Math.ceil(notchCornerRadius)), _dpr) + _shadowBuffer
    readonly property bool islandSheetOut: islandHost?.sheetOut ?? false
    readonly property real islandSatelliteShadowBuffer: isIsland && islandSatellitesEnabled && !islandSatelliteBackground ? _shadowBuffer : 0
    // A grown layer surface jumps to its new origin before the client draws at the new size, so a far-edge host never grows for the sheet.
    readonly property bool islandReservesSheet: !!islandHost && axis.isFar
    readonly property bool barPaintsPopouts: SettingsData.barConnectsPopouts(barConfig)
    readonly property string popoutRoomKey: ConnectedModeState.barRoomKey(screenName, _barId)
    readonly property string popoutRoomState: ConnectedModeState.barRooms[popoutRoomKey] ?? ""
    readonly property bool popoutOut: barChromeLoader.item?.popoutActive ?? false
    // A far-edge window would jump while growing, above, so it keeps room.
    readonly property bool popoutRoomAlwaysHeld: axis.isFar
    readonly property bool popoutRoomHeld: barPaintsPopouts && (popoutRoomAlwaysHeld || popoutOut || popoutRoomState !== "")
    readonly property real popoutHostThickness: !popoutRoomHeld ? 0 : ((isVertical ? modelData?.width : modelData?.height) ?? 0) - (layoutInstance?.manualPlacement ? layoutInstance.rowOffset : 0)
    readonly property bool popoutRoomFits: popoutRoomHeld && (isVertical ? hostWindow.width : hostWindow.height) >= popoutHostThickness - 1
    readonly property real idleHostThickness: isIsland ? Math.max(islandHost?.hostThickness ?? 0, islandStripThickness + islandSatelliteShadowBuffer) : Math.max(barSurfaceThickness, islandSheetOut || islandReservesSheet ? islandHost?.hostThickness ?? 0 : 0)
    readonly property real hostThickness: Math.max(idleHostThickness, popoutHostThickness)

    // A window that already has the room draws nothing on its own, and the grant below waits for a frame.
    onPopoutRoomStateChanged: {
        if (barPaintsPopouts && popoutRoomState === "wanted")
            barWindow.Window.window?.update();
    }
    Component.onDestruction: ConnectedModeState.setBarRoom(popoutRoomKey, "")

    Connections {
        target: barWindow.Window.window
        enabled: barWindow.popoutRoomState === "wanted" && barWindow.popoutRoomFits

        function onFrameSwapped() {
            ConnectedModeState.setBarRoom(barWindow.popoutRoomKey, "ready");
        }
    }

    // Outlives the close so moving between popouts doesn't resize the window.
    Timer {
        interval: Timing.settleSlow
        running: barWindow.popoutRoomState !== "" && !barWindow.popoutOut
        onTriggered: ConnectedModeState.setBarRoom(barWindow.popoutRoomKey, "")
    }
    // The host reserves the expanded island's height, so sliding by it would move a compact island off-screen within a frame.
    readonly property real islandCompactThickness: Math.max(islandStripThickness + islandSatelliteShadowBuffer, (islandHost?.outerGap ?? 0) + (islandHost?.compactThickness ?? 0) + (islandHost?.shadowPadding ?? 0))
    readonly property real hideSlideThickness: isIsland ? islandCompactThickness : barSurfaceThickness
    readonly property real surfaceImplicitHeight: !isVertical ? hostThickness : 0
    readonly property real surfaceImplicitWidth: isVertical ? hostThickness : 0

    Component.onCompleted: {
        _updateHasMaximizedToplevel();
        _updateShouldHideForWindows();
        fitSettle.schedule();
    }

    Connections {
        target: PluginService
        function onPluginLoaded(pluginId) {
            log.info("DankBar: Plugin loaded:", pluginId);
            SettingsData.widgetDataChanged();
        }
        function onPluginUnloaded(pluginId) {
            log.info("DankBar: Plugin unloaded:", pluginId);
            SettingsData.widgetDataChanged();
        }
    }

    readonly property var rootWindowBarConfig: rootWindow.barConfig

    onRootWindowBarConfigChanged: {
        _updateHasMaximizedToplevel();
        _updateShouldHideForWindows();
    }

    Connections {
        target: CompositorService
        function onToplevelsChanged() {
            barWindow._updateHasMaximizedToplevel();
            barWindow._updateShouldHideForWindows();
        }
        function onWorkspaceStateChanged() {
            barWindow._updateHasMaximizedToplevel();
            barWindow._updateShouldHideForWindows();
        }
    }

    readonly property int barPos: barConfig?.position ?? 0

    readonly property bool reserveExclusiveWhenAutoHidden: FrameTransitionState.effectiveFrameEnabled && usesFrameBarChrome && !!barWindow.screen && SettingsData.isScreenInPreferences(barWindow.screen, SettingsData.frameScreenPreferences)

    readonly property real surfaceExclusiveZone: {
        if (isIsland)
            return (islandFree || (islandHost?.floating ?? SettingsData.islandSetting(barConfig, "islandFloating"))) ? 0 : SettingsData.islandReserveThickness(barConfig, islandNotchHeight);
        if (!(barConfig?.visible ?? true) || ((barConfig?.autoHide ?? false) && !barWindow.reserveExclusiveWhenAutoHidden))
            return -1;
        const zone = barWindow.effectiveBarThickness + effectiveSpacing + (usesFrameBarChrome ? 0 : (barConfig?.bottomGap ?? 0));
        const floor = layoutInstance?.notchFloor ?? 0;
        return floor > 0 && zone >= 0 ? Math.max(zone, floor) : zone;
    }

    readonly property var screenNotch: (notchBlackoutActive || (barConfig?.avoidNotch ?? true)) ? _rawScreenNotch : null
    // A bar stacked below the first row already clears the notch.
    readonly property var topNotch: screenNotch && (layoutInstance?.rowOffset ?? 0) < screenNotch.height ? screenNotch : null
    // A fitted bar's center section is pinned to the start of its free length.
    readonly property real notchOrigin: !topNotch ? 0 : ShellLayout.surfaceOrigin(screen, hostWindow.width, hostWindow.height, hostWindow.anchors, hostWindow.margins).x + hostOffsetX + topBarMouseArea.x + (fitToWidgets ? barUnitInset.spacingPx : contentAlongStart)
    readonly property real notchGapStart: topNotch ? topNotch.start - Theme.spacingS - notchOrigin : NaN
    readonly property real notchGapEnd: topNotch ? topNotch.end + Theme.spacingS - notchOrigin : NaN

    readonly property alias inputMaskItem: inputMask

    Item {
        id: inputMask

        readonly property int barThickness: Theme.px(barWindow.isIsland ? barWindow.islandStripThickness : barWindow.effectiveBarThickness + barWindow.surfaceSpacing, barWindow._dpr)
        readonly property bool inOverviewWithShow: CompositorService.overviewActiveOnScreen(barWindow.screenName) && barWindow.effectiveOpenOnOverview
        readonly property bool effectiveVisible: (barConfig?.visible ?? true) || inOverviewWithShow || topBarCore.islandPinsReveal
        readonly property bool showing: effectiveVisible && (topBarCore.reveal || inOverviewWithShow)

        readonly property int maskThickness: showing ? barThickness : 1

        x: {
            if (!axis.isVertical) {
                return barWindow.lengthPaddingStartPx + barWindow.taskbarStartInset;
            } else {
                switch (barPos) {
                case SettingsData.Position.Left:
                    return 0;
                case SettingsData.Position.Right:
                    return parent.width - maskThickness;
                default:
                    return 0;
                }
            }
        }
        y: {
            if (axis.isVertical) {
                return barWindow.lengthPaddingStartPx + barWindow.taskbarStartInset;
            } else {
                switch (barPos) {
                case SettingsData.Position.Top:
                    return 0;
                case SettingsData.Position.Bottom:
                    return parent.height - maskThickness;
                default:
                    return 0;
                }
            }
        }
        width: axis.isVertical ? maskThickness : Math.max(0, parent.width - barWindow.lengthPaddingStartPx - barWindow.lengthPaddingEndPx - barWindow.taskbarStartInset - barWindow.taskbarEndInset)
        height: axis.isVertical ? Math.max(0, parent.height - barWindow.lengthPaddingStartPx - barWindow.lengthPaddingEndPx - barWindow.taskbarStartInset - barWindow.taskbarEndInset) : maskThickness
    }

    readonly property bool clickThroughEnabled: SettingsData.barClicksThrough(barConfig)

    readonly property var _leftSection: topBarContent ? (barWindow.isVertical ? topBarContent.vLeftSection : topBarContent.hLeftSection) : null
    readonly property var _centerSection: topBarContent ? (barWindow.isVertical ? topBarContent.vCenterSection : topBarContent.hCenterSection) : null
    readonly property var _rightSection: topBarContent ? (barWindow.isVertical ? topBarContent.vRightSection : topBarContent.hRightSection) : null
    readonly property bool sectionsPopulated: !!_leftSection?.populated && !!_centerSection?.populated && !!_rightSection?.populated
    property bool contentRevealed: false
    onSectionsPopulatedChanged: {
        if (sectionsPopulated)
            contentRevealed = true;
    }
    onContentRevealedChanged: _blurRebuildTimer.restart()

    readonly property real _revealProgress: topBarSlide.x + topBarSlide.y

    function containsGlobalPoint(gx, gy, padding) {
        const pad = padding !== undefined ? padding : 16;
        if (!inputMask.showing)
            return false;
        const topLeft = topBarContent.surfaceContext.screenPoint(inputMask, 0, 0);
        return gx >= topLeft.x - pad && gx < topLeft.x + inputMask.width + pad && gy >= topLeft.y - pad && gy < topLeft.y + inputMask.height + pad;
    }

    // On-demand read for fixtures; the bound rects are null while nothing consumes them.
    function sectionRectFor(sectionId) {
        return sectionId === "center" ? sectionRect(_centerSection, true, 0) : sectionRect(sectionId === "left" ? _leftSection : _rightSection, false, 0);
    }

    function sectionRect(section, isCenter, _dep) {
        if (!section)
            return {
                "x": 0,
                "y": 0,
                "w": 0,
                "h": 0
            };

        const pos = section.mapToItem(barWindow.hostWindow.contentItem, 0, 0);
        const implW = section.implicitWidth || 0;
        const implH = section.implicitHeight || 0;
        const contentSize = isCenter ? (section.contentSize || 0) : 0;
        const spread = !barWindow.islandSatellitesHugIsland || isCenter ? 0 : (section === barWindow._leftSection ? barWindow.islandLeadingSpread : barWindow.islandTrailingSpread);
        const spreadBefore = section === barWindow._rightSection ? spread : 0;

        let offsetX = isCenter && !barWindow.isVertical ? (section.width - implW) / 2 : 0;
        let offsetY = !barWindow.isVertical ? (section.height - implH) / 2 : (isCenter ? (section.height - implH) / 2 : 0);
        let w = implW;
        let h = implH;

        // index centering lays content out asymmetrically; use the real extent
        if (contentSize > 0) {
            if (barWindow.isVertical) {
                offsetY = section.contentStart;
                h = contentSize;
            } else {
                offsetX = section.contentStart;
                w = contentSize;
            }
        }

        const edgePad = Theme.spacingXXS;
        return {
            "x": pos.x + offsetX - edgePad - (barWindow.isVertical ? 0 : spreadBefore),
            "y": pos.y + offsetY - edgePad - (barWindow.isVertical ? spreadBefore : 0),
            "w": w + edgePad * 2 + (barWindow.isVertical ? 0 : spread),
            "h": h + edgePad * 2 + (barWindow.isVertical ? spread : 0)
        };
    }

    Item {
        id: topBarCore
        anchors.fill: parent
        layer.enabled: false

        readonly property bool autoHide: ((!barWindow.isIsland || barWindow.islandOverlay) && (barConfig?.autoHide ?? false)) || barWindow.fullscreenAutoHide
        onAutoHideChanged: {
            if (!autoHide)
                SettingsData.setBarIpcReveal(barConfig?.id ?? "", false);
            evaluateReveal();
        }
        property bool revealSticky: false
        // In click-through mode the hidden bar's input mask covers the full
        // band while the revealed bar's mask covers only the widget sections,
        // so the pointer position is unknowable while it is over a gap. An
        // enter on the hidden bar therefore only reveals once the pointer
        // reaches a thin strip at the screen edge; anything else (including
        // the spurious enter generated by the mask expanding underneath a
        // resting pointer) keeps the bar hidden.
        property bool gapEnterSuppressed: false
        readonly property bool hoverReveal: topBarMouseArea.containsMouse && !gapEnterSuppressed
        readonly property bool ipcReveal: !!SettingsData.barIpcRevealStates[barConfig?.id ?? ""]

        onRevealChanged: {
            if (reveal && barWindow.clickThroughEnabled)
                revealSettle.restart();
        }

        // The input mask updates lag reveal transitions, generating spurious
        // enter/leave pairs. Hides are deferred until the transition settles;
        // the timer re-evaluates against the post-transition mask.
        Timer {
            id: revealSettle
            interval: Timing.settleSlow
            repeat: false
            onTriggered: topBarCore.evaluateReveal()
        }

        function inEdgeStrip(x, y) {
            const band = barWindow.isVertical ? topBarMouseArea.width : topBarMouseArea.height;
            const strip = Math.max(8, band * 0.15);
            switch (barPos) {
            case SettingsData.Position.Bottom:
                return y >= band - strip;
            case SettingsData.Position.Left:
                return x <= strip;
            case SettingsData.Position.Right:
                return x >= band - strip;
            default:
                return y <= strip;
            }
        }

        Timer {
            id: revealHold
            interval: barConfig?.autoHideDelay ?? 250
            repeat: false
            onTriggered: {
                if (!topBarCore.hoverReveal && !topBarCore.popoutPinsReveal && !topBarCore.islandPinsReveal)
                    topBarCore.revealSticky = false;
            }
        }

        property bool hasActivePopout: false

        readonly property bool popoutPinsReveal: barWindow.editingWidgets || !!(hasActivePopout && !(barConfig?.autoHideStrict ?? false))
        readonly property bool islandPinsReveal: !!barWindow.islandHost && (barWindow.islandHost.sheetOut || barWindow.islandHost.transientActive)

        onHasActivePopoutChanged: evaluateReveal()

        onPopoutPinsRevealChanged: evaluateReveal()

        onIslandPinsRevealChanged: evaluateReveal()

        function updateActivePopoutState() {
            if (!barWindow.screen)
                return;
            const screenName = barWindow.screen.name;
            const activePopout = PopoutManager.currentPopoutsByScreen[screenName];
            const activeTrayMenu = TrayMenuManager.activeTrayMenus[screenName];
            const trayOpen = rootWindow.systemTrayMenuOpen;

            const origin = activePopout?.sourceRegistration?.context;
            const hasVisiblePopout = activePopout?.shouldBeVisible && (!origin || (origin.kind === "bar" && origin.barId === barConfig?.id));
            topBarCore.hasActivePopout = !!(hasVisiblePopout || activeTrayMenu || trayOpen);
        }

        Connections {
            target: PopoutManager

            function onPopoutChanged() {
                topBarCore.updateActivePopoutState();
            }

            function onPopoutOpening() {
                topBarCore.evaluateReveal();
            }
        }

        readonly property var trayActiveMenus: TrayMenuManager.activeTrayMenus

        onTrayActiveMenusChanged: updateActivePopoutState()

        property bool reveal: {
            const inOverviewWithShow = CompositorService.overviewActiveOnScreen(barWindow.screenName) && barWindow.effectiveOpenOnOverview;
            if (inOverviewWithShow)
                return true;

            if (!barWindow.configVisible)
                return islandPinsReveal;

            if (barWindow.fullscreenAutoHide)
                return hoverReveal || popoutPinsReveal || revealSticky || ipcReveal;

            const showOnWindowsSetting = barConfig?.showOnWindowsOpen ?? false;
            if (showOnWindowsSetting && autoHide && CompositorService.windowOverlapSupported) {
                if (barWindow.shouldHideForWindows)
                    return hoverReveal || popoutPinsReveal || islandPinsReveal || revealSticky || ipcReveal;
                return true;
            }

            if (CompositorService.overviewActiveOnScreen(barWindow.screenName))
                return hoverReveal || popoutPinsReveal || islandPinsReveal || revealSticky || ipcReveal;

            return !autoHide || hoverReveal || popoutPinsReveal || islandPinsReveal || revealSticky || ipcReveal;
        }

        readonly property var rootWindowBarConfig: rootWindow.barConfig

        onRootWindowBarConfigChanged: {
            evaluateReveal();
        }

        Component.onCompleted: topBarCore.updateActivePopoutState()

        function evaluateReveal() {
            if (!autoHide) {
                revealHold.stop();
                revealSticky = false;
                return;
            }

            if (topBarMouseArea.containsMouse && !gapEnterSuppressed) {
                SettingsData.setBarIpcReveal(barConfig?.id ?? "", false);
                revealSticky = true;
                revealHold.stop();
                return;
            }

            if (popoutPinsReveal || islandPinsReveal) {
                revealSticky = true;
                revealHold.stop();
                return;
            }

            if (revealSettle.running)
                return;

            revealHold.interval = barConfig?.autoHideDelay ?? 250;
            revealHold.restart();
        }

        MouseArea {
            id: topBarMouseArea
            onContainsMouseChanged: {
                if (!containsMouse) {
                    topBarCore.gapEnterSuppressed = false;
                } else if (barWindow.clickThroughEnabled && !topBarCore.reveal) {
                    topBarCore.gapEnterSuppressed = true;
                }
                topBarCore.evaluateReveal();
            }
            // Switching stretch anchors can leave stale dimensions after an orientation change
            x: barWindow.isIsland ? 0 : !barWindow.isVertical ? barWindow.taskbarStartInset : barPos === SettingsData.Position.Right ? parent.width - width : 0
            y: barWindow.isIsland ? 0 : barWindow.isVertical ? barWindow.taskbarStartInset : barPos === SettingsData.Position.Bottom ? parent.height - height : 0
            width: barWindow.isIsland ? parent.width : barWindow.isVertical ? Theme.px(barWindow.effectiveBarThickness + barWindow.surfaceSpacing, barWindow._dpr) : Math.max(0, parent.width - barWindow.taskbarStartInset - barWindow.taskbarEndInset)
            height: barWindow.isIsland ? parent.height : !barWindow.isVertical ? Theme.px(barWindow.effectiveBarThickness + barWindow.surfaceSpacing, barWindow._dpr) : Math.max(0, parent.height - barWindow.taskbarStartInset - barWindow.taskbarEndInset)
            readonly property bool inOverview: CompositorService.overviewActiveOnScreen(barWindow.screenName) && barWindow.effectiveOpenOnOverview
            hoverEnabled: topBarCore.autoHide && !inOverview && !topBarCore.popoutPinsReveal
            acceptedButtons: barWindow.clickThroughEnabled || barWindow.isIsland ? Qt.NoButton : Qt.RightButton
            enabled: !inOverview && (topBarCore.autoHide || !barWindow.clickThroughEnabled)
            onPositionChanged: mouse => {
                if (!topBarCore.gapEnterSuppressed)
                    return;
                if (!topBarCore.inEdgeStrip(mouse.x, mouse.y))
                    return;
                topBarCore.gapEnterSuppressed = false;
                topBarCore.evaluateReveal();
            }

            Item {
                id: topBarContainer
                anchors.fill: parent

                transform: Translate {
                    id: topBarSlide
                    x: barWindow.isVertical ? Theme.snap(topBarCore.reveal ? 0 : (barPos === SettingsData.Position.Right ? barWindow.hideSlideThickness : -barWindow.hideSlideThickness), barWindow._dpr) : 0
                    y: !barWindow.isVertical ? Theme.snap(topBarCore.reveal ? 0 : (barPos === SettingsData.Position.Bottom ? barWindow.hideSlideThickness : -barWindow.hideSlideThickness), barWindow._dpr) : 0
                    onXChanged: barWindow.refreshBlurRegion()
                    onYChanged: barWindow.refreshBlurRegion()

                    Behavior on x {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveFastSpatial
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                        }
                    }

                    Behavior on y {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveFastSpatial
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                        }
                    }
                }

                // The chrome sizes itself to what it paints; the loader only fixes the window origin.
                Loader {
                    id: barChromeLoader
                    readonly property bool joined: !barWindow.isIsland && barWindow.popoutOut
                    readonly property bool touchesEdge: barWindow.renderedSpacing <= 0
                    readonly property real satelliteEdgeRadius: barWindow.isIsland && SettingsData.islandSetting(barConfig, "islandSatelliteGothCorners") ? barWindow.islandGothRadius : 0
                    readonly property var windowOrigin: active ? ShellLayout.surfaceOrigin(barWindow.screen, barWindow.width, barWindow.height, barWindow.hostWindow.anchors, barWindow.hostWindow.margins) : Qt.point(0, 0)
                    active: barWindow.barPaintsPopouts
                    x: -topBarMouseArea.x
                    y: -topBarMouseArea.y
                    onItemChanged: _blurRebuildTimer.restart()
                    sourceComponent: BarChrome {
                        leading: barWindow.isIsland ? leadingSatelliteSurface : barBackground
                        trailing: barWindow.isIsland ? trailingSatelliteSurface : null
                        alwaysPainted: barWindow.isIsland
                        screenName: barWindow.screenName
                        barSide: axis.edge
                        barId: barWindow._barId
                        originX: topBarMouseArea.x + barUnitInset.x
                        originY: topBarMouseArea.y + barUnitInset.y
                        windowX: barChromeLoader.windowOrigin.x + topBarSlide.x
                        windowY: barChromeLoader.windowOrigin.y + topBarSlide.y
                        windowWidth: barWindow.width
                        windowHeight: barWindow.height
                        alongExtent: barWindow.isVertical ? barUnitInset.height : barUnitInset.width
                        dpr: barWindow._dpr
                        fillColor: barWindow.isIsland ? Theme.withAlpha(barWindow.islandSurfaceColor, barWindow.islandSatelliteOpacity) : barWindow._bgColor
                        edgeRadius: barWindow.isIsland ? barChromeLoader.satelliteEdgeRadius : (barChromeLoader.touchesEdge ? barBackground.effectiveWing : 0)
                        endRadiusStart: barWindow.isIsland ? barChromeLoader.satelliteEdgeRadius : (!barBackground.alongWings && (barBackground.leadingWing.shaped || barBackground.notchTopCornersVisible) ? barBackground.effectiveWing : 0)
                        endRadiusEnd: barWindow.isIsland ? barChromeLoader.satelliteEdgeRadius : (!barBackground.alongWings && (barBackground.trailingWing.shaped || barBackground.notchTopCornersVisible) ? barBackground.effectiveWing : 0)
                        cornerRadius: barWindow.isIsland ? leadingSatelliteSurface.cornerR : barBackground.farRadius
                        nearRadius: barWindow.isIsland ? 0 : barBackground.nearRadius
                        outlineColor: barWindow.isIsland ? "transparent" : barBackground.borderColor
                        borderWidth: barWindow.isIsland ? 0 : barBackground.borderWidth
                    }
                }

                BarScrollArea {
                    id: scrollArea
                    anchors.fill: parent
                    anchors.leftMargin: {
                        if (!barWindow.scrollExtendToEdge)
                            return barUnitInset.anchors.leftMargin;
                        if (!barWindow.isVertical)
                            return barWindow.lengthPaddingStartPx;
                        return axis.edge === "left" ? 0 : barUnitInset.anchors.leftMargin;
                    }
                    anchors.rightMargin: {
                        if (!barWindow.scrollExtendToEdge)
                            return barUnitInset.anchors.rightMargin;
                        if (!barWindow.isVertical)
                            return barWindow.lengthPaddingEndPx;
                        return axis.edge === "right" ? 0 : barUnitInset.anchors.rightMargin;
                    }
                    anchors.topMargin: {
                        if (!barWindow.scrollExtendToEdge)
                            return barUnitInset.anchors.topMargin;
                        if (barWindow.isVertical)
                            return barWindow.lengthPaddingStartPx;
                        return axis.outerVisualEdge() === "bottom" ? barUnitInset.anchors.topMargin : 0;
                    }
                    anchors.bottomMargin: {
                        if (!barWindow.scrollExtendToEdge)
                            return barUnitInset.anchors.bottomMargin;
                        if (barWindow.isVertical)
                            return barWindow.lengthPaddingEndPx;
                        return axis.outerVisualEdge() === "bottom" ? 0 : barUnitInset.anchors.bottomMargin;
                    }
                    propagateComposedEvents: true
                    z: -1
                    scrollEnabled: barWindow.barConfig?.scrollEnabled ?? true
                    xBehavior: barWindow.barConfig?.scrollXBehavior ?? "focusWindow"
                    yBehavior: barWindow.barConfig?.scrollYBehavior ?? "workspace"
                    screenName: barWindow.screenName
                    screen: barWindow.screen
                    barConfig: barWindow.barConfig
                    onWorkspaceSwitchRequested: direction => topBarContent.switchWorkspace(direction)
                    onWheel: wheel => {
                        if (barWindow.isIsland && !(barWindow.islandHost?.scrollEmptyStrip ?? true) && !barWindow.pointInIslandSatellite(scrollArea, wheel.x, wheel.y))
                            return;
                        processWheel(wheel);
                    }
                }

                Item {
                    id: barUnitInset
                    property real spacingPx: Theme.px(barWindow.renderedSpacing, barWindow._dpr)
                    readonly property int islandBandPx: Theme.px(barWindow.islandStripThickness, barWindow._dpr)
                    anchors.fill: parent
                    anchors.leftMargin: barWindow.isIsland ? (barWindow.isVertical ? (axis.edge === "left" ? 0 : parent.width - islandBandPx) : barWindow.taskbarStartInset) : !barWindow.isVertical ? spacingPx + barWindow.lengthPaddingStartPx : (axis.edge === "left" ? spacingPx : 0)
                    anchors.rightMargin: barWindow.isIsland ? (barWindow.isVertical ? (axis.edge === "right" ? 0 : parent.width - islandBandPx) : barWindow.taskbarEndInset) : !barWindow.isVertical ? spacingPx + barWindow.lengthPaddingEndPx : (axis.edge === "right" ? spacingPx : 0)
                    anchors.topMargin: barWindow.isIsland ? (barWindow.isVertical ? barWindow.taskbarStartInset : (axis.edge === "top" ? 0 : parent.height - islandBandPx)) : barWindow.isVertical ? (barWindow.hasAdjacentTopBar ? 0 : spacingPx) + barWindow.lengthPaddingStartPx : (axis.outerVisualEdge() === "bottom" ? 0 : spacingPx)
                    anchors.bottomMargin: barWindow.isIsland ? (barWindow.isVertical ? barWindow.taskbarEndInset : (axis.edge === "bottom" ? 0 : parent.height - islandBandPx)) : barWindow.isVertical ? (barWindow.hasAdjacentBottomBar ? 0 : spacingPx) + barWindow.lengthPaddingEndPx : (axis.outerVisualEdge() === "bottom" ? spacingPx : 0)
                    onXChanged: barWindow.refreshBlurRegion()
                    onYChanged: barWindow.refreshBlurRegion()
                    onWidthChanged: barWindow.refreshBlurRegion()
                    onHeightChanged: barWindow.refreshBlurRegion()

                    BarSurface {
                        id: barBackground
                        barWindow: barWindow
                        axis: axis
                        barConfig: barWindow.renderBarConfig
                        visible: !frameShapesBar && !barWindow.isIsland
                        paintedElsewhere: barChromeLoader.joined
                        wingsPaintedElsewhere: barChromeLoader.joined && barChromeLoader.touchesEdge
                        shadowFade: barChromeLoader.joined ? barChromeLoader.item.emerged : 0
                        onGothEnabledChanged: _blurRebuildTimer.restart()
                        onWingChanged: barWindow.refreshBlurRegion()
                        onMotionRunningChanged: {
                            if (!motionRunning)
                                barWindow.refreshBlurRegion();
                        }
                    }

                    SectionSurface {
                        id: leadingSatelliteSurface
                        visible: barWindow.islandSatelliteBackground && barWindow.islandSatellitesEnabled && alongSize > 0
                        alongPos: barWindow.isVertical ? topBarContent.y + (barWindow._leftSection?.y ?? 0) : topBarContent.x + (barWindow._leftSection?.x ?? 0)
                        alongSize: barWindow.leadingSectionSize
                        alongExtent: barWindow.isVertical ? barUnitInset.height : barUnitInset.width
                        crossSize: barWindow.islandSatelliteDepth
                        crossExtent: barWindow.isVertical ? barUnitInset.width : barUnitInset.height
                        isVertical: barWindow.isVertical
                        crossFar: axis.isFar
                        edgeAligned: !barWindow.islandSatellitesHugIsland
                        paintedElsewhere: barWindow.barPaintsPopouts
                        pad: barWindow.islandChromePad
                        sweep: barWindow.islandGothRadius
                        gothEnabled: barWindow.isIsland && SettingsData.islandSetting(barConfig, "islandSatelliteGothCorners")
                        fillColor: Theme.withAlpha(barWindow.islandSurfaceColor, barWindow.islandSatelliteOpacity)
                        dpr: barWindow._dpr
                        clearEdge: barWindow.islandSatellitesClipToIsland ? barWindow.islandHost.currentAlongPos - barWindow.islandSatelliteGap - barWindow.islandFlareClearance - (barWindow.isVertical ? barUnitInset.y : barUnitInset.x) : NaN
                    }

                    SectionSurface {
                        id: trailingSatelliteSurface
                        visible: barWindow.islandSatelliteBackground && barWindow.islandSatellitesEnabled && alongSize > 0
                        trailing: true
                        alongPos: barWindow.isVertical ? topBarContent.y + (barWindow._rightSection?.y ?? 0) : topBarContent.x + (barWindow._rightSection?.x ?? 0)
                        alongSize: barWindow.trailingSectionSize
                        alongExtent: barWindow.isVertical ? barUnitInset.height : barUnitInset.width
                        crossSize: barWindow.islandSatelliteDepth
                        crossExtent: barWindow.isVertical ? barUnitInset.width : barUnitInset.height
                        isVertical: barWindow.isVertical
                        crossFar: axis.isFar
                        edgeAligned: !barWindow.islandSatellitesHugIsland
                        paintedElsewhere: barWindow.barPaintsPopouts
                        pad: barWindow.islandChromePad
                        sweep: barWindow.islandGothRadius
                        gothEnabled: barWindow.isIsland && SettingsData.islandSetting(barConfig, "islandSatelliteGothCorners")
                        fillColor: Theme.withAlpha(barWindow.islandSurfaceColor, barWindow.islandSatelliteOpacity)
                        dpr: barWindow._dpr
                        clearEdge: barWindow.islandSatellitesClipToIsland ? barWindow.islandHost.currentAlongPos + barWindow.islandHost.currentVisualAlong + barWindow.islandSatelliteGap + barWindow.islandFlareClearance - (barWindow.isVertical ? barUnitInset.y : barUnitInset.x) : NaN
                    }

                    MouseArea {
                        id: emptyBarClickArea
                        anchors.fill: parent
                        z: -2
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        onClicked: mouse => {
                            if (barWindow.handleEmptyBarClick(mouse.button, emptyBarClickArea, mouse.x, mouse.y))
                                return;
                            PopoutManager.dismissAllForScreen(barWindow.screen?.name);
                        }
                    }

                    DBarContent {
                        id: topBarContent
                        barWindow: barWindow
                        rootWindow: barWindow.rootWindow
                        barConfig: barWindow.barConfig
                        leftWidgetsModel: barWindow.leftWidgetsModel
                        centerWidgetsModel: barWindow.isIsland ? null : barWindow.centerWidgetsModel
                        rightWidgetsModel: barWindow.rightWidgetsModel
                        visible: barWindow.islandSatellitesEnabled
                        opacity: barWindow.contentRevealed ? 1 : 0
                        leadingSectionOffset: barWindow.islandLeadingOffset
                        trailingSectionOffset: barWindow.islandTrailingOffset
                        sectionCrossOffset: barWindow.islandSatelliteCrossShift
                        reservedStart: barWindow.islandReservesStrip ? barWindow.islandReachStart - barWindow.islandStripClearance - barWindow.contentAlongStart : NaN
                        reservedEnd: barWindow.islandReservesStrip ? barWindow.islandReachEnd + barWindow.islandStripClearance - barWindow.contentAlongStart : NaN
                        notchStart: barWindow.notchGapStart
                        notchEnd: barWindow.notchGapEnd
                    }

                    // Passive: tracks cursor without intercepting clicks or scroll
                    HoverHandler {
                        id: hoverPopoutHandler
                        enabled: topBarContent.hoverPopoutsEnabled && !barWindow.editingWidgets

                        property real lastGlobalX: 0
                        property real lastGlobalY: 0

                        onPointChanged: {
                            const gp = topBarContent.surfaceContext.screenPoint(barUnitInset, point.position.x, point.position.y);
                            lastGlobalX = gp.x;
                            lastGlobalY = gp.y;
                            topBarContent.queueHoverPopout(gp.x, gp.y);
                        }

                        onHoveredChanged: {
                            topBarContent.updateHoverBarHovered(hovered);
                        }
                    }
                }

                // Qt 6.11+ drops pointer delivery outside an ancestor's bounds once its clip cache is set
                // (QQuickItemPrivate::effectivelyClipsEventHandlingChildren), so an edge pill cannot reach the screen edge on its own.
                Repeater {
                    model: 2

                    MouseArea {
                        id: edgeStrip

                        required property int index
                        readonly property bool leading: index === 0
                        readonly property var section: leading ? barWindow._leftSection : barWindow._rightSection
                        readonly property var edgeItem: {
                            const item = leading ? section?.leadingInlineItem : section?.trailingInlineItem;
                            if (!item || !("handlePress" in item) || !item.enabled || !item.visible)
                                return null;
                            if (leading)
                                return item.isFirst && (barWindow.isVertical ? item.isTopBarEdge : item.isLeftBarEdge) ? item : null;
                            return item.isLast && (barWindow.isVertical ? item.isBottomBarEdge : item.isRightBarEdge) ? item : null;
                        }
                        readonly property real sectionStart: !section ? 0 : barWindow.isVertical ? barUnitInset.y + topBarContent.y + section.y : barUnitInset.x + topBarContent.x + section.x
                        readonly property real sectionEnd: !section ? 0 : sectionStart + (barWindow.isVertical ? section.height : section.width)

                        x: barWindow.isVertical || leading ? 0 : sectionEnd
                        y: barWindow.isVertical && !leading ? sectionEnd : 0
                        width: barWindow.isVertical ? parent.width : Math.max(0, leading ? sectionStart : parent.width - sectionEnd)
                        height: barWindow.isVertical ? Math.max(0, leading ? sectionStart : parent.height - sectionEnd) : parent.height
                        visible: !!edgeItem && width > 0 && height > 0
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: (edgeItem?.enableCursor ?? false) ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onPressed: mouse => edgeItem.handlePress(mouse, edgeStrip)
                        onWheel: wheelEvent => {
                            wheelEvent.accepted = false;
                            edgeItem.wheel(wheelEvent);
                            if (!wheelEvent.accepted) {
                                const sp = edgeStrip.mapToItem(scrollArea, wheelEvent.x, wheelEvent.y);
                                if (sp.x >= 0 && sp.x <= scrollArea.width && sp.y >= 0 && sp.y <= scrollArea.height && (!barWindow.isIsland || (barWindow.islandHost?.scrollEmptyStrip ?? true) || barWindow.pointInIslandSatellite(edgeStrip, wheelEvent.x, wheelEvent.y))) {
                                    scrollArea.processWheel(wheelEvent);
                                    wheelEvent.accepted = true;
                                }
                            }
                        }

                        Binding {
                            target: edgeStrip.edgeItem
                            property: edgeStrip.leading ? "edgeHovered" : "edgeHoveredTrailing"
                            value: edgeStrip.containsMouse
                            when: !!edgeStrip.edgeItem
                            restoreMode: Binding.RestoreBindingOrValue
                        }
                    }
                }

                Loader {
                    id: islandLoader
                    anchors.fill: parent
                    active: barWindow.hostsIsland && !barWindow.islandFree

                    // Band-sized and empty until the island loads; Qt's pointer-clip cache is already set by then.
                    PointerOverflowMarker {}

                    Component.onCompleted: setSource("DBarIslandHost.qml", {
                        body: barWindow,
                        originItem: topBarMouseArea,
                        slotLoader: islandLoader,
                        anchorItem: topBarContainer,
                        bandItem: barUnitInset,
                        scrollItem: scrollArea
                    })
                }

                Loader {
                    anchors.fill: parent
                    active: barWindow.editingWidgets
                    Component.onCompleted: setSource("BarEditor.qml", {
                        body: barWindow,
                        content: topBarContent
                    })
                }
            }
        }
    }
}
