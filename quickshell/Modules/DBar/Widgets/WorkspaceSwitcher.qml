import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import Quickshell.WindowManager
import qs.Common
import qs.Modules.DBar
import qs.Modules.Plugins
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets
import "../../../DCommon/Common/WheelInput.js" as WheelInput

BasePill {
    id: root

    // sized from its label and centered on the glyph box, since a digit's line box is off-center
    component CountBadge: Rectangle {
        property alias text: badgeLabel.text
        property alias textColor: badgeLabel.color

        height: Math.max(badgeLabel.font.pixelSize, Math.ceil(badgeMetrics.tightBoundingRect.height) + Theme.spacingXXS * 2)
        width: Math.max(height, Math.ceil(badgeMetrics.tightBoundingRect.width) + Theme.spacingXXS * 2)
        radius: height / 2
        color: Theme.primary

        StyledTextMetrics {
            id: badgeMetrics
            font: badgeLabel.font
            text: badgeLabel.text
        }

        StyledText {
            id: badgeLabel
            x: Math.round((parent.width - badgeMetrics.tightBoundingRect.width) / 2 - badgeMetrics.tightBoundingRect.x)
            y: Math.round((parent.height - badgeMetrics.tightBoundingRect.height) / 2 - baselineOffset - badgeMetrics.tightBoundingRect.y)
            font.pixelSize: BarMetrics.indicatorLabelMin
            font.weight: Theme.fontWeightMedium
            color: Theme.onPrimary
        }
    }

    component AppImage: IconImage {
        id: appImage

        backer.sourceSize: {
            const size = DCommon.Paths.iconLoadSize(appImage.source, root.appIconSize, Screen.devicePixelRatio);
            return Qt.size(size, size);
        }
    }

    component WorkspaceItemMetrics: QtObject {
        required property bool isActive
        required property bool hasLabel
        required property real contentImplicitWidth
        required property real contentImplicitHeight
        property real iconsExtraWidth: 0
        property real iconsExtraHeight: 0
        property bool contained: false

        readonly property real lineThickness: Math.max(Theme.spacingXXS, root.widgetThickness * (isActive ? root.activeSlimRatio : root.slimRatio))
        // a label scales the whole shape with the bar font, up to the widget thickness, so every style keeps its proportions
        readonly property bool labeled: !root.linesStyle && !root.opt("showWorkspaceApps") && hasLabel
        readonly property real slimBase: root.widgetThickness * (isActive ? root.activeSlimRatio : root.slimRatio)
        readonly property real labelScale: labeled ? Math.min(root.widgetThickness / slimBase, Math.max(root.expressiveStyle ? 1 : BarMetrics.indicatorLabelScale, Math.max(root.labelSize, BarMetrics.indicatorLabelMin) / BarMetrics.indicatorLabelRatio / slimBase)) : 1
        readonly property real crossBase: root.opt("showWorkspaceApps") ? Math.max(root.widgetThickness * root.compactRatio, root.appIconSize + Theme.spacingXS * 2) : slimBase * labelScale
        readonly property real primaryBase: root.dotsStyle ? crossBase : labelScale * (isActive ? Math.max(root.widgetThickness * root.activeRatio, root.appIconSize * root.activeIconRatio) : Math.max(root.widgetThickness * root.compactRatio, root.appIconSize * root.iconRatio))
        readonly property real baseWidth: root.isVertical ? (root.linesStyle ? lineThickness : crossBase) : primaryBase
        readonly property real baseHeight: root.isVertical ? primaryBase : (root.linesStyle ? lineThickness : crossBase)
        // the shape's margins stay whole pixels so it shares a center with its label
        readonly property real expressiveCross: {
            const wanted = Math.min(root.widgetThickness, Math.max(slimBase * labelScale, root.opt("showWorkspaceApps") ? root.appIconSize + Theme.spacingXS * 2 : 0));
            return root.widgetThickness - 2 * Math.round((root.widgetThickness - wanted) / 2);
        }
        readonly property real contentAlong: root.isVertical ? contentImplicitHeight : contentImplicitWidth
        readonly property real expressiveAlong: {
            const needed = Math.ceil(Math.max(contained ? expressiveCross : root.widgetThickness * root.compactRatio, contentAlong + Theme.spacingXS * 2));
            return contained ? needed : needed + Math.abs(expressiveCross - needed) % 2;
        }
        // lines can't hold content, so it sits beside the line as an M3 tab underline facing the screen
        readonly property bool underline: root.linesStyle && contentImplicitWidth > 0 && contentImplicitHeight > 0
        readonly property bool lineAfterContent: root.axis?.edge !== "bottom" && root.axis?.edge !== "right"
        readonly property real underlineContentShift: underline ? (lineThickness + Theme.spacingXXS) / 2 * (lineAfterContent ? -1 : 1) : 0
        readonly property real underlineLineShift: underline ? ((root.isVertical ? contentImplicitWidth : contentImplicitHeight) + Theme.spacingXXS) / 2 * (lineAfterContent ? 1 : -1) : 0
        readonly property real visualWidth: {
            if (root.expressiveStyle)
                return root.isVertical ? expressiveCross : expressiveAlong;
            if (contentImplicitWidth <= 0 || (underline && root.isVertical))
                return baseWidth + iconsExtraWidth;
            if (root.isVertical)
                return Math.min(root.widgetThickness, Math.max(baseWidth, contentImplicitWidth + Theme.spacingXS));
            return Math.max(baseWidth + iconsExtraWidth, contentImplicitWidth + Theme.spacingL);
        }
        // the row reserves icon height for each label, so a horizontal label must not set the thickness
        readonly property real visualHeight: {
            if (root.expressiveStyle)
                return root.isVertical ? expressiveAlong : expressiveCross;
            if (labeled && !root.isVertical)
                return baseHeight;
            if (contentImplicitHeight <= 0 || (underline && !root.isVertical))
                return baseHeight + iconsExtraHeight;
            const padding = root.isVertical && !labeled ? Theme.spacingS : Theme.spacingXS;
            return Math.max(baseHeight + iconsExtraHeight, contentImplicitHeight + padding);
        }
    }

    enableBackgroundHover: false

    property bool isVertical: axis?.isVertical ?? false
    property var widgetData: null
    property string screenName: ""
    property var hyprlandOverviewLoader: null
    property var surfaceContext: null
    readonly property string indicatorStyle: root.opt("workspaceIndicatorStyle")
    readonly property bool linesStyle: indicatorStyle === "lines"
    readonly property bool cardsStyle: indicatorStyle === "cards"
    readonly property bool dotsStyle: indicatorStyle === "dots"
    readonly property bool expressiveStyle: indicatorStyle === "expressive"
    readonly property real roundness: root.opt("workspaceIndicatorRoundness")
    readonly property bool compactIndicators: root.opt("workspaceIndicatorCompact")
    readonly property bool segmented: !linesStyle && !cardsStyle && !dotsStyle && !expressiveStyle && surfaceContext?.kind !== "dock" && BarMetrics.widgetStyle(barConfig) === "segments" && !noBackground
    readonly property real compactRatio: BarMetrics.indicatorRatio(indicatorStyle, "compact", compactIndicators)
    readonly property real slimRatio: BarMetrics.indicatorRatio(indicatorStyle, "slim", compactIndicators)
    readonly property real activeSlimRatio: BarMetrics.indicatorRatio(indicatorStyle, "activeSlim", compactIndicators)
    readonly property real activeRatio: BarMetrics.indicatorRatio(indicatorStyle, "active", compactIndicators)
    readonly property real compactScale: compactIndicators ? BarMetrics.indicatorCompactScale : 1
    readonly property real activeIconRatio: 1.6 * compactScale
    readonly property real iconRatio: 1.2 * compactScale
    readonly property real overviewTintAlpha: 0.18
    readonly property real dragOpacity: 0.8
    readonly property real hoverFadeAlpha: 0.7
    readonly property real inactiveLabelAlpha: 0.85
    readonly property real unfocusedAppAlpha: 0.7
    readonly property real hoveredAppAlpha: 0.85
    readonly property real cardWindowRatio: 0.45
    readonly property real baseLabelSize: Math.min(Theme.barTextSize(barThickness, barConfig?.fontScale, barConfig?.maximizeWidgetText), Math.floor(widgetThickness * BarMetrics.indicatorLabelRatio))
    readonly property real labelSize: compactIndicators ? Math.max(BarMetrics.indicatorLabelMin, Math.round(baseLabelSize * compactScale)) : baseLabelSize
    readonly property real indicatorDotSize: Math.max(Theme.spacingXS, Math.round(widgetThickness * slimRatio * BarMetrics.indicatorDotRatio))
    // a digit's line box is off-center, so an expressive label centers on the digit box
    readonly property real labelDigitShift: expressiveStyle ? Math.round(digitMetrics.boundingRect.y + digitMetrics.boundingRect.height / 2 - digitMetrics.tightBoundingRect.y - digitMetrics.tightBoundingRect.height / 2) : 0

    StyledTextMetrics {
        id: digitMetrics
        text: "0"
        font.pixelSize: root.labelSize
        font.weight: Theme.fontWeightMedium
    }
    property Item activeDelegate: null

    WorkspaceSwitcherModel {
        id: workspaces

        screenName: root.screenName
        screen: root.parentScreen
        followFocus: root.opt("workspaceFollowFocus")
        moveToOutput: root.opt("workspaceMoveToOutput")
        occupiedOnly: root.opt("showOccupiedWorkspacesOnly")
        showAllTags: root.opt("dwlShowAllTags")
        showPadding: root.opt("showWorkspacePadding")
        paddingCount: root.opt("workspacePaddingCount")
        showSpecial: root.opt("showSpecialWorkspaces")
        showEmpty: root.opt("showEmptyWorkspaces")
        reverseScrolling: root.opt("reverseScrolling")
    }

    readonly property bool useExtWorkspace: workspaces.useExtWorkspace
    readonly property bool useNativeWorkspaces: workspaces.useNativeWorkspaces
    readonly property string effectiveScreenName: workspaces.effectiveScreenName
    readonly property bool workspacesHiddenByOverview: workspaces.hiddenByOverview
    readonly property var currentWorkspace: workspaces.currentWorkspace
    readonly property var workspaceList: workspaces.workspaceList

    function opt(key) {
        return SettingsData.widgetOption("workspaceSwitcher", widgetData, key);
    }

    property int _desktopEntriesUpdateTrigger: 0

    readonly property bool isFocusedMonitor: {
        const focused = BarWidgetService.getFocusedScreenName();
        return focused === "" || root.screenName === "" || focused === root.screenName;
    }
    readonly property bool useUnfocusedAppearance: !isFocusedMonitor && root.opt("workspaceUnfocusedMonitorSeparateAppearance") && BarWidgetService.focusedScreenDetectionSupported

    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            _desktopEntriesUpdateTrigger++;
        }
    }

    function getWorkspaceIcons(ws) {
        _desktopEntriesUpdateTrigger;
        if (!root.opt("showWorkspaceApps") || !ws || !root.useNativeWorkspaces || ws.placeholder || !IconThemeService.ready) {
            return [];
        }

        const byApp = {};
        const isActiveWs = CompositorService.workspaceAppsActive(ws, root.currentWorkspace);

        CompositorService.windowsOnWorkspace(ws).forEach((w, i) => {
            const keyBase = (w.app_id || w.appId || w.class || w.windowClass || "unknown");
            const moddedId = Paths.moddedAppId(keyBase);
            const groupThisWs = root.opt("groupWorkspaceApps") && (!isActiveWs || root.opt("groupActiveWorkspaceApps"));
            const coreIcon = AppSearchService.windowIcon(keyBase, w);
            const key = groupThisWs ? moddedId + coreIcon : `${moddedId}_${i}`;

            if (!byApp[key]) {
                const isQuickshell = !coreIcon && Paths.isDmsAppId(keyBase);
                const isSteamApp = Paths.isSteamApp(moddedId);
                const desktopEntry = DesktopEntries.heuristicLookup(moddedId);
                const icon = coreIcon || Paths.getAppIcon(moddedId, desktopEntry);
                const appName = Paths.getAppName(moddedId, desktopEntry);
                byApp[key] = {
                    "type": "icon",
                    "icon": icon,
                    "isQuickshell": isQuickshell,
                    "isSteamApp": isSteamApp,
                    "active": !!(w.activated || w.is_focused),
                    "count": 1,
                    "windowId": w.address || w.id,
                    "fallbackText": appName || ""
                };
            } else {
                byApp[key].count++;
                if (w.activated || w.is_focused) {
                    byApp[key].active = true;
                }
            }
        });

        return Object.values(byApp);
    }

    function recordOf(entry) {
        return workspaces.recordOf(entry);
    }

    // the pill pads icons by spacingXS on each side and must fit the widget thickness
    readonly property real appIconSize: Math.max(0, Math.min(Theme.barIconSize(barThickness, -6 + root.opt("workspaceAppIconSizeOffset"), root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale), widgetThickness - Theme.spacingXS * 2))

    function getRealWorkspaces() {
        return workspaces.realWorkspaces;
    }

    function switchToWorkspaceByModelData(entry) {
        workspaces.switchTo(entry);
    }

    function toggleHyprlandOverview() {
        const overview = root.hyprlandOverviewLoader?.item;
        if (!overview)
            return;
        overview.overviewOpen = !overview.overviewOpen;
    }

    function findClosestWorkspaceIndex(localX, localY) {
        if (workspaceRepeater.count === 0)
            return -1;

        let closestIdx = -1;
        let closestDist = Infinity;

        for (let i = 0; i < workspaceRepeater.count; i++) {
            const item = workspaceRepeater.itemAt(i);
            if (!item || item.isPlaceholder || item.isLeaving)
                continue;
            const center = item.mapToItem(root, item.width / 2, item.height / 2);
            const dist = isVertical ? Math.abs(localY - center.y) : Math.abs(localX - center.x);
            if (dist < closestDist) {
                closestDist = dist;
                closestIdx = item.slot;
            }
        }
        return closestIdx;
    }

    function switchWorkspace(direction) {
        workspaces.step(direction);
    }

    function getWorkspaceIndexFallback(modelData, index) {
        if (root.useExtWorkspace)
            return index + 1;
        if (!root.useNativeWorkspaces)
            return modelData - 1;
        return modelData?.idx ?? modelData?.name ?? "";
    }

    function getWorkspaceIndex(modelData, index) {
        if (modelData?.placeholder === true)
            return index + 1;

        let workspaceName = "";
        if (root.opt("showWorkspaceName")) {
            workspaceName = modelData?.name ?? "";

            if (workspaceName && workspaceName !== "") {
                if (root.isVertical) {
                    workspaceName = workspaceName.charAt(0);
                }
            } else {
                workspaceName = "";
            }
        }

        if (workspaceName) {
            if (root.opt("showWorkspaceIndex")) {
                const indexLabel = getWorkspaceIndexFallback(modelData, index);
                return indexLabel ? `${indexLabel}: ${workspaceName}` : workspaceName;
            }
            return workspaceName;
        }

        return getWorkspaceIndexFallback(modelData, index);
    }

    property bool editingBar: false
    readonly property bool editingPlaceholder: editingBar && !workspaces.available
    readonly property bool shouldShow: workspaces.available || editingBar

    width: shouldShow ? (isVertical ? barThickness : visualWidth) : 0
    height: shouldShow ? (isVertical ? visualHeight : barThickness) : 0
    visible: shouldShow

    content: Component {
        Item {
            implicitWidth: root.editingPlaceholder ? placeholderGrid.implicitWidth : workspaceRow.implicitWidth
            implicitHeight: root.editingPlaceholder ? placeholderGrid.implicitHeight : workspaceRow.implicitHeight

            Grid {
                id: placeholderGrid
                anchors.centerIn: parent
                visible: root.editingPlaceholder
                columns: root.isVertical ? 1 : 3
                spacing: root.segmented ? BarMetrics.segmentGap : Theme.spacingS

                Repeater {
                    model: 3

                    Item {
                        id: placeholderDelegate
                        required property int index
                        readonly property bool isActive: index === 0
                        readonly property bool hasLabel: root.opt("showWorkspaceIndex")

                        WorkspaceItemMetrics {
                            id: placeholderMetrics
                            isActive: placeholderDelegate.isActive
                            hasLabel: placeholderDelegate.hasLabel
                            contentImplicitWidth: placeholderLabel.visible ? placeholderLabel.implicitWidth : (!placeholderDelegate.isActive && root.expressiveStyle && !placeholderDelegate.hasLabel ? root.indicatorDotSize : 0)
                            contentImplicitHeight: placeholderLabel.visible ? placeholderLabel.implicitHeight : (!placeholderDelegate.isActive && root.expressiveStyle && !placeholderDelegate.hasLabel ? root.indicatorDotSize : 0)
                        }

                        width: root.isVertical ? root.widgetThickness : placeholderMetrics.visualWidth
                        height: root.isVertical ? placeholderMetrics.visualHeight : root.widgetThickness

                        BarPillSurface {
                            width: placeholderMetrics.visualWidth
                            height: placeholderMetrics.visualHeight
                            x: root.isVertical ? (root.widgetThickness - width) / 2 + placeholderMetrics.underlineLineShift : (parent.width - width) / 2
                            y: root.isVertical ? (parent.height - height) / 2 : (root.widgetThickness - height) / 2 + placeholderMetrics.underlineLineShift
                            thickness: Math.min(width, height)
                            style: BarMetrics.widgetStyle(root.barConfig)
                            vertical: root.isVertical
                            joinedStart: root.segmented && placeholderDelegate.index > 0 && !placeholderDelegate.isActive
                            joinedEnd: root.segmented && placeholderDelegate.index < 2 && !placeholderDelegate.isActive
                            color: (root.cardsStyle && !placeholderDelegate.isActive) || (root.expressiveStyle && !placeholderDelegate.isActive) ? "transparent" : (placeholderDelegate.isActive ? Theme.primary : Theme.surfaceTextAlpha)
                            radiusOverride: BarMetrics.indicatorRadius(root.indicatorStyle, thickness, root.roundness)
                            border.width: root.cardsStyle && !placeholderDelegate.isActive ? Theme.outlineWidth : 0
                            border.color: placeholderDelegate.isActive ? Theme.primary : Theme.surfaceTextAlpha
                        }

                        StyledText {
                            id: placeholderLabel
                            visible: placeholderDelegate.hasLabel
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: root.isVertical ? placeholderMetrics.underlineContentShift : 0
                            anchors.verticalCenterOffset: root.isVertical ? 0 : placeholderMetrics.underlineContentShift
                            transform: Translate {
                                y: root.labelDigitShift
                            }
                            text: String(placeholderDelegate.index + 1)
                            font.pixelSize: root.labelSize
                            font.weight: placeholderDelegate.isActive ? Theme.fontWeightMedium : Theme.fontWeight
                            color: (root.linesStyle || (root.cardsStyle && !placeholderDelegate.isActive) || (root.expressiveStyle && !placeholderDelegate.isActive)) ? (placeholderDelegate.isActive ? Theme.primary : Theme.surfaceTextMedium) : (placeholderDelegate.isActive ? Theme.onPrimary : Theme.surfaceText)
                        }

                        Rectangle {
                            visible: root.expressiveStyle && !placeholderDelegate.isActive && !placeholderLabel.visible
                            anchors.centerIn: parent
                            width: root.indicatorDotSize
                            height: root.indicatorDotSize
                            radius: width / 2
                            color: Theme.surfaceTextMedium
                        }
                    }
                }
            }
        }
    }

    onRightClicked: {
        CompositorService.workspaceSecondaryAction(null, root.effectiveScreenName);
        root.toggleHyprlandOverview();
    }

    onPressedAt: (rootX, rootY) => {
        const idx = root.findClosestWorkspaceIndex(rootX, rootY);
        if (idx >= 0)
            root.switchToWorkspaceByModelData(root.workspaceList[idx]);
    }

    onWheel: wheel => {
        if (!root.opt("scrollEnabled") || WheelInput.isHorizontal(wheel))
            return;
        wheel.accepted = true;
        workspaces.handleWheel(wheel);
    }

    property int dragSourceIndex: -1
    property int dragTargetIndex: -1
    property bool suppressShiftAnimation: false
    // A drag that reorders through the compositor keeps its dropped layout until the new order arrives,
    // otherwise the pills flash back to the old order first.
    property bool reorderPending: false
    property string reorderSourceId: ""
    property int reorderDestination: -1
    signal reorderSettled()
    readonly property int outerHoveredIndex: root.outerHovered ? root.findClosestWorkspaceIndex(root.outerHoverX, root.outerHoverY) : -1

    function finishReorder() {
        reorderSettleTimer.stop();
        reorderPending = false;
        reorderSourceId = "";
        reorderDestination = -1;
        dragSourceIndex = -1;
        dragTargetIndex = -1;
        reorderSettled();
        Qt.callLater(() => suppressShiftAnimation = false);
    }

    Timer {
        id: reorderSettleTimer
        interval: 350
        onTriggered: {
            root.updateDisplay();
            root.finishReorder();
        }
    }

    onWorkspaceListChanged: {
        if (dragSourceIndex >= 0) {
            if (reorderPending) {
                const slot = workspaceList.findIndex(entry => root.recordOf(entry)?.id === reorderSourceId);
                if (slot !== reorderDestination)
                    return;
                root.updateDisplay();
                root.finishReorder();
            } else {
                dragSourceIndex = -1;
                dragTargetIndex = -1;
                suppressShiftAnimation = false;
            }
        }
        Qt.callLater(root.settleChanges);
        if (!motionAllowed()) {
            displayTimer.stop();
            updateDisplay();
            return;
        }
        displayTimer.restart();
    }

    // Moving a workspace takes niri several list updates; animate the burst once.
    Timer {
        id: displayTimer
        interval: Timing.debounceFast
        onTriggered: root.updateDisplay()
    }

    property string settledShape: ""
    property int settledCount: 0
    // a zero size would make the row skip the pill's spacing until its first frame
    readonly property real collapsedSize: 0.01
    property bool armed: false

    // a list that fills in steps at startup must not animate
    Timer {
        id: armTimer
        interval: Timing.settleSlow
        onTriggered: root.armed = true
    }

    // keeps the row at its old length while a pill comes or goes
    SpringMotion {
        id: lengthSpring
        positionEpsilon: 0.05
        velocityEpsilon: 0.05
        stiffness: Theme.springPreset("fastSpatial").stiffness
        damping: 2 * Math.sqrt(stiffness)
    }

    function listShape() {
        return [workspaces.occupiedOnly, workspaces.showAllTags, workspaces.showPadding, workspaces.paddingCount, workspaces.showSpecial, workspaces.showEmpty, workspaces.useExtWorkspace, workspaces.useNativeWorkspaces, workspaces.hiddenByOverview, workspaces.effectiveScreenName].join("|");
    }

    function offsetLength(length) {
        lengthSpring.snapTo(lengthSpring.value + length);
        lengthSpring.retarget(0);
    }

    function motionAllowed() {
        return !Theme.reduceMotion && armed && settledCount > 0 && listShape() === settledShape;
    }

    // Workspaces that left stay in the list as leaving pills until their exit ends
    property var displayList: []
    property var leaving: []

    function updateDisplay() {
        const next = workspaceList;
        const old = displayList;
        if (!motionAllowed()) {
            leaving = [];
            displayList = next;
            return;
        }
        const merged = next.slice();
        old.forEach((entry, k) => {
            if (next.includes(entry))
                return;
            let pos = 0;
            for (let j = k - 1; j >= 0; j--) {
                const at = merged.indexOf(old[j]);
                if (at >= 0) {
                    pos = at + 1;
                    break;
                }
            }
            merged.splice(pos, 0, entry);
        });
        leaving = old.filter(entry => !next.includes(entry));
        showDisplay(merged);
    }

    function dropLeaving(entry) {
        showDisplay(displayList.filter(other => other !== entry));
        leaving = leaving.filter(other => other !== entry);
        Qt.callLater(root.settleChanges);
    }

    // A pill coming or going holds only the share of its gap it has grown, so adding or dropping it moves nothing.
    property int pillRevision: 0
    readonly property var gapDebts: {
        // Pills incubate after the count changes; the revision re-reads them once they land.
        root.pillRevision;
        const debts = [0];
        let sum = 0;
        for (let i = 0; i < workspaceRepeater.count; i++) {
            const item = workspaceRepeater.itemAt(i);
            if (item?.settling) {
                const length = isVertical ? item.height : item.width;
                const full = isVertical ? item.visualHeight : item.visualWidth;
                const share = full > 0 ? Math.max(0, 1 - length / full) : 1;
                sum += Math.min(workspaceRow.spacing * share, workspaceRow.spacing + length);
            }
            debts.push(sum);
        }
        return debts;
    }

    function contentLength() {
        return (isVertical ? workspaceRow.implicitHeight : workspaceRow.implicitWidth) - lengthSpring.value;
    }

    // Pills slide from where they were drawn, so moves and bursts of changes chain instead of snapping.
    function showDisplay(list) {
        if (!motionAllowed()) {
            displayList = list;
            return;
        }
        workspaceRow.forceLayout();
        const drawn = new Map();
        displayList.forEach((entry, i) => {
            const item = workspaceRepeater.itemAt(i);
            if (item)
                drawn.set(entry, item.axisPosition());
        });
        const lengthBefore = contentLength();
        displayList = list;
        list.forEach((entry, i) => {
            if (!drawn.has(entry))
                workspaceRepeater.itemAt(i)?.enter();
        });
        workspaceRow.forceLayout();
        list.forEach((entry, i) => {
            const item = workspaceRepeater.itemAt(i);
            if (item && drawn.has(entry))
                item.slideFrom(drawn.get(entry) - item.axisPosition());
        });
        offsetLength(lengthBefore - contentLength());
    }

    function slotOf(index) {
        return displayList.slice(0, index).filter(entry => !leaving.includes(entry)).length;
    }

    Component.onCompleted: displayList = workspaceList

    function settleChanges() {
        const count = workspaceRepeater.count;
        settledShape = listShape();
        settledCount = count;
        if (!armed && count > 0)
            armTimer.restart();
    }

    Loader {
        x: workspaceRow.x
        y: workspaceRow.y
        active: root.expressiveStyle && !root.editingPlaceholder
        sourceComponent: WorkspaceActiveShape {
            target: root.activeDelegate
            vertical: root.isVertical
            barStyle: BarMetrics.widgetStyle(root.barConfig)
            roundness: root.roundness
        }
    }

    BarSegment {
        id: workspaceRow

        visible: !root.editingPlaceholder
        // centering on the pixel-snapped background shifts the pills by a device pixel while the row length animates
        anchors.left: root.isVertical ? undefined : root.visualContent.left
        anchors.leftMargin: root.horizontalPadding
        anchors.top: root.isVertical ? root.visualContent.top : undefined
        anchors.topMargin: root.horizontalPadding
        anchors.horizontalCenter: root.isVertical ? root.visualContent.horizontalCenter : undefined
        anchors.verticalCenter: root.isVertical ? undefined : root.visualContent.verticalCenter
        spacing: root.segmented ? BarMetrics.segmentGap : Theme.spacingS
        vertical: root.isVertical
        rightPadding: root.isVertical ? 0 : lengthSpring.value - root.gapDebts[root.gapDebts.length - 1]
        bottomPadding: root.isVertical ? lengthSpring.value - root.gapDebts[root.gapDebts.length - 1] : 0

        // mango reports active_tags=0 while the overview is open; surface it as a pill
        Item {
            id: overviewPill
            visible: CompositorService.workspacesHiddenByOverview(root.effectiveScreenName)
            width: root.isVertical ? root.widgetThickness : overviewBg.width
            height: root.isVertical ? overviewBg.height : root.widgetThickness

            Rectangle {
                id: overviewBg
                anchors.centerIn: parent
                width: root.isVertical ? Math.min(root.widgetThickness, Math.max(root.widgetThickness * root.compactRatio, overviewContent.implicitWidth + Theme.spacingS)) : (overviewContent.implicitWidth + Theme.spacingS * 2)
                height: root.isVertical ? Math.max(root.widgetThickness * root.slimRatio, overviewContent.implicitHeight + Theme.spacingXS) : Math.min(root.widgetThickness, Math.max(root.widgetThickness * root.slimRatio, overviewContent.implicitHeight + Theme.spacingXS))
                radius: BarMetrics.pillRadius(Math.min(width, height), BarMetrics.widgetStyle(root.barConfig))
                color: Theme.withAlpha(Theme.primary, root.overviewTintAlpha)

                Row {
                    id: overviewContent
                    anchors.centerIn: parent
                    spacing: Theme.spacingXS

                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "grid_view"
                        size: root.labelSize + 2
                        color: Theme.primary
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.isVertical
                        text: I18n.tr("Overview", "noun, niri compositor overview mode label")
                        color: Theme.primary
                        font.pixelSize: root.labelSize
                        font.weight: Theme.fontWeightMedium
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: CompositorService.toggleOverview(root.effectiveScreenName)
            }
        }

        Repeater {
            id: workspaceRepeater
            model: ScriptModel {
                values: root.displayList
            }

            onItemAdded: root.pillRevision++
            onItemRemoved: root.pillRevision++

            Item {
                id: delegateRoot

                readonly property bool isLeaving: root.leaving.includes(modelData) || !root.displayList.includes(modelData)
                readonly property int slot: root.slotOf(index)
                readonly property bool shrunk: collapsed || isLeaving
                property bool entering: false
                // pills coming and going settle without overshoot
                readonly property bool settling: isLeaving || entering
                readonly property var sizeCurve: settling ? Theme.expressiveCurves.expressiveEffects : Theme.expressiveCurves.expressiveFastSpatial
                readonly property int sizeDuration: settling ? Theme.expressiveDurations.expressiveEffects : Theme.expressiveDurations.expressiveFastSpatial

                enabled: !isLeaving
                onIsLeavingChanged: leaveTimer.running = isLeaving

                Timer {
                    id: leaveTimer
                    interval: Theme.expressiveDurations.expressiveEffects
                    onTriggered: root.dropLeaving(modelData)
                }

                property bool isDropTarget: root.dragTargetIndex === slot

                z: dragHandler.dragging ? 1000 : 1

                property real shiftOffset: {
                    if (isLeaving || root.dragSourceIndex < 0 || slot === root.dragSourceIndex)
                        return 0;
                    const dragIdx = root.dragSourceIndex;
                    const dropIdx = root.dragTargetIndex;
                    if (dropIdx < 0)
                        return 0;
                    const shiftAmount = delegateRoot.width + workspaceRow.spacing;
                    if (dragIdx < dropIdx && slot > dragIdx && slot <= dropIdx)
                        return -shiftAmount;
                    if (dragIdx > dropIdx && slot >= dropIdx && slot < dragIdx)
                        return shiftAmount;
                    return 0;
                }

                readonly property var shiftSpringParams: Theme.springPreset("fastSpatial")
                readonly property real shiftDamping: root.dragSourceIndex >= 0 ? shiftSpringParams.damping : 2 * Math.sqrt(shiftSpringParams.stiffness)
                readonly property real gapShift: -(root.gapDebts[index] ?? 0)

                SpringMotion {
                    id: shiftXSpring
                    enabled: !root.suppressShiftAnimation
                    positionEpsilon: 0.05
                    velocityEpsilon: 0.05
                    stiffness: delegateRoot.shiftSpringParams.stiffness
                    damping: delegateRoot.shiftDamping
                    value: delegateRoot.shiftOffset

                    Component.onCompleted: snapTo(delegateRoot.shiftOffset)
                }

                SpringMotion {
                    id: shiftYSpring
                    enabled: !root.suppressShiftAnimation
                    positionEpsilon: 0.05
                    velocityEpsilon: 0.05
                    stiffness: delegateRoot.shiftSpringParams.stiffness
                    damping: delegateRoot.shiftDamping
                    value: delegateRoot.shiftOffset

                    Component.onCompleted: snapTo(delegateRoot.shiftOffset)
                }

                onShiftOffsetChanged: {
                    shiftXSpring.retarget(shiftOffset);
                    shiftYSpring.retarget(shiftOffset);
                }

                function axisPosition() {
                    return (root.isVertical ? y + shiftYSpring.value : x + shiftXSpring.value) + gapShift;
                }

                function slideFrom(length) {
                    for (const spring of [shiftXSpring, shiftYSpring]) {
                        spring.snapTo(spring.value + length);
                        spring.retarget(shiftOffset);
                    }
                }

                function enter() {
                    entering = true;
                    snapping = true;
                    collapsed = true;
                    snapping = false;
                    collapsed = false;
                }

                transform: Translate {
                    x: root.isVertical ? 0 : shiftXSpring.value + delegateRoot.gapShift
                    y: root.isVertical ? shiftYSpring.value + delegateRoot.gapShift : 0
                }

                readonly property var record: root.recordOf(modelData)
                property bool isActive: {
                    if (isLeaving)
                        return false;
                    if (root.useExtWorkspace || !root.useNativeWorkspaces)
                        return modelData === root.currentWorkspace;
                    return CompositorService.isCurrentWorkspace(record, root.currentWorkspace);
                }
                onIsActiveChanged: {
                    if (!isActive)
                        return;
                    root.activeDelegate = delegateRoot;
                }
                property bool isOccupied: root.useNativeWorkspaces && CompositorService.workspaceOccupied(record)
                property bool isPlaceholder: !!(record && record.placeholder)
                property bool isHovered: pillHover.hovered || root.outerHoveredIndex === slot

                property bool loadedIsUrgent: false
                property bool isUrgent: root.useNativeWorkspaces ? CompositorService.workspaceUrgent(record, loadedIsUrgent) : (modelData?.urgent ?? false)
                readonly property var loadedIconData: {
                    if (isPlaceholder)
                        return null;
                    const name = record?.name;
                    if (!name)
                        return null;
                    const custom = SettingsData.getWorkspaceNameIcon(name);
                    if (custom || record.special !== true)
                        return custom;
                    return {
                        "type": "icon",
                        "value": "inbox"
                    };
                }
                readonly property bool loadedHasIcon: loadedIconData !== null
                property var loadedIcons: []

                readonly property int stableIconCount: {
                    if (!root.opt("showWorkspaceApps") || isPlaceholder)
                        return 0;

                    if (!root.useNativeWorkspaces)
                        return 0;

                    const wins = CompositorService.windowsOnWorkspace(delegateRoot.record);
                    const seen = {};
                    let groupedCount = 0;

                    for (let i = 0; i < wins.length; i++) {
                        const w = wins[i];
                        const appKey = w.app_id || w.appId || w.class || w.windowClass || "unknown";
                        if (!seen[appKey]) {
                            seen[appKey] = true;
                            groupedCount++;
                        }
                    }

                    return (root.opt("groupWorkspaceApps") && (!isActive || root.opt("groupActiveWorkspaceApps"))) ? groupedCount : wins.length;
                }

                readonly property bool hasLabel: root.opt("showWorkspaceIndex") || root.opt("showWorkspaceName") || loadedHasIcon
                readonly property bool iconic: root.opt("showWorkspaceApps") && isOccupied
                readonly property bool contained: root.expressiveStyle && (iconic || isUrgent || (isOccupied && occupiedColor.a > 0))
                readonly property int trailingDots: {
                    if (!root.expressiveStyle)
                        return 0;
                    const shownIcons = Math.min(loadedIcons.length, root.opt("maxWorkspaceIcons"));
                    if (shownIcons === 0)
                        return hasLabel ? 0 : 1;
                    const windowCount = loadedIcons.reduce((total, icon) => total + icon.count, 0);
                    return Math.min(BarMetrics.indicatorDotLimit, windowCount - shownIcons);
                }

                WorkspaceItemMetrics {
                    id: itemMetrics
                    isActive: delegateRoot.isActive
                    hasLabel: delegateRoot.hasLabel
                    contentImplicitWidth: delegateRoot.contentImplicitWidth
                    contentImplicitHeight: delegateRoot.contentImplicitHeight
                    iconsExtraWidth: delegateRoot.iconsExtraWidth
                    iconsExtraHeight: delegateRoot.iconsExtraHeight
                    contained: delegateRoot.contained
                }

                readonly property real lineThickness: itemMetrics.lineThickness
                readonly property bool labeled: itemMetrics.labeled
                readonly property real slimBase: itemMetrics.slimBase
                readonly property real labelScale: itemMetrics.labelScale
                readonly property real crossBase: itemMetrics.crossBase
                readonly property real primaryBase: itemMetrics.primaryBase
                readonly property real baseWidth: itemMetrics.baseWidth
                readonly property real baseHeight: itemMetrics.baseHeight
                readonly property real expressiveCross: itemMetrics.expressiveCross
                readonly property real contentAlong: itemMetrics.contentAlong
                readonly property real expressiveAlong: itemMetrics.expressiveAlong
                readonly property bool indicatorShaped: root.expressiveStyle && !iconic && contentAlong <= expressiveCross
                readonly property int indicatorSlot: slot
                readonly property string indicatorShape: BarMetrics.indicatorShape(indicatorSlot)
                readonly property real indicatorWidth: Math.max(visualContent.width, expressiveCross)
                readonly property real indicatorHeight: Math.max(visualContent.height, expressiveCross)
                readonly property real indicatorShift: (root.isVertical ? shiftYSpring : shiftXSpring).value + gapShift + (dragHandler.dragging ? dragHandler.dragAxisOffset : 0)
                readonly property bool hasWorkspaceName: root.opt("showWorkspaceName") && record?.name && record.name !== ""
                readonly property real contentImplicitWidth: appIconsLoader.item?.contentWidth ?? 0
                readonly property real contentImplicitHeight: appIconsLoader.item?.contentHeight ?? 0

                readonly property bool underline: itemMetrics.underline
                readonly property bool lineAfterContent: itemMetrics.lineAfterContent
                readonly property real underlineContentShift: itemMetrics.underlineContentShift
                readonly property real underlineLineShift: itemMetrics.underlineLineShift

                readonly property real iconsExtraWidth: {
                    if (!root.isVertical && root.opt("showWorkspaceApps") && stableIconCount > 0) {
                        const numIcons = Math.min(stableIconCount, root.opt("maxWorkspaceIcons"));
                        return numIcons * root.appIconSize + (numIcons > 0 ? (numIcons - 1) * Theme.spacingXS : 0) + (isActive ? Theme.spacingXS : 0);
                    }
                    return 0;
                }
                readonly property real iconsExtraHeight: {
                    if (root.isVertical && root.opt("showWorkspaceApps") && stableIconCount > 0) {
                        const numIcons = Math.min(stableIconCount, root.opt("maxWorkspaceIcons"));
                        return numIcons * root.appIconSize + (numIcons > 0 ? (numIcons - 1) * Theme.spacingXS : 0) + (isActive ? Theme.spacingXS : 0);
                    }
                    return 0;
                }

                readonly property real visualWidth: itemMetrics.visualWidth
                readonly property real visualHeight: itemMetrics.visualHeight

                function colorFromMode(mode, fallbackColor, customColor, customFallbackColor) {
                    switch (mode) {
                    case "primary":
                    case "pri":
                        return Theme.primary;
                    case "primaryContainer":
                        return Theme.primaryContainer;
                    case "secondary":
                    case "sec":
                        return Theme.secondary;
                    case "secondaryContainer":
                        return Theme.secondaryContainer;
                    case "tertiary":
                    case "ter":
                        return Theme.tertiary;
                    case "tertiaryContainer":
                        return Theme.tertiaryContainer;
                    case "surfaceText":
                        return Theme.surfaceText;
                    case "s":
                        return Theme.surface;
                    case "sc":
                        return Theme.surfaceContainer;
                    case "sch":
                        return Theme.surfaceContainerHigh;
                    case "schh":
                        return Theme.surfaceContainerHighest;
                    case "error":
                    case "err":
                        return Theme.error;
                    case "custom":
                        return Theme.safeColor(customColor, customFallbackColor);
                    default:
                        return fallbackColor;
                    }
                }

                function effectiveColorMode(focusedMode, unfocusedMode) {
                    return root.useUnfocusedAppearance ? unfocusedMode : focusedMode;
                }

                function effectiveCustomColor(focusedCustom, unfocusedCustom) {
                    return root.useUnfocusedAppearance ? unfocusedCustom : focusedCustom;
                }

                readonly property string unfocusedColorMode: effectiveColorMode(root.opt("workspaceUnfocusedColorMode"), root.opt("workspaceUnfocusedMonitorUnfocusedColorMode"))
                readonly property color unfocusedColor: colorFromMode(unfocusedColorMode, root.expressiveStyle ? Theme.withAlpha(Theme.surfaceText, 0) : Theme.surfaceTextAlpha, effectiveCustomColor(root.opt("workspaceUnfocusedCustomColor"), root.opt("workspaceUnfocusedMonitorUnfocusedCustomColor")), Theme.surfaceTextAlpha)

                readonly property string activeColorMode: effectiveColorMode(root.opt("workspaceColorMode"), root.opt("workspaceUnfocusedMonitorColorMode"))
                readonly property color activeColor: {
                    if (activeColorMode === "none")
                        return unfocusedColor;
                    return colorFromMode(activeColorMode, Theme.primary, effectiveCustomColor(root.opt("workspaceFocusedCustomColor"), root.opt("workspaceUnfocusedMonitorFocusedCustomColor")), Theme.primary);
                }

                readonly property string occupiedColorMode: effectiveColorMode(root.opt("workspaceOccupiedColorMode"), root.opt("workspaceUnfocusedMonitorOccupiedColorMode"))
                readonly property color occupiedColor: {
                    if (occupiedColorMode === "none")
                        return unfocusedColor;
                    return colorFromMode(occupiedColorMode, unfocusedColor, effectiveCustomColor(root.opt("workspaceOccupiedCustomColor"), root.opt("workspaceUnfocusedMonitorOccupiedCustomColor")), Theme.secondary);
                }

                readonly property string urgentColorMode: effectiveColorMode(root.opt("workspaceUrgentColorMode"), root.opt("workspaceUnfocusedMonitorUrgentColorMode"))
                readonly property color urgentColor: colorFromMode(urgentColorMode, Theme.error, effectiveCustomColor(root.opt("workspaceUrgentCustomColor"), root.opt("workspaceUnfocusedMonitorUrgentCustomColor")), Theme.error)

                readonly property color focusedBorderColor: colorFromMode(effectiveColorMode(root.opt("workspaceFocusedBorderColor"), root.opt("workspaceUnfocusedMonitorBorderColor")), Theme.primary, effectiveCustomColor(root.opt("workspaceFocusedBorderCustomColor"), root.opt("workspaceUnfocusedMonitorBorderCustomColor")), Theme.primary)

                readonly property bool focusedBorderEnabledForMonitor: !indicatorShaped && (root.useUnfocusedAppearance ? root.opt("workspaceUnfocusedMonitorBorderEnabled") : root.opt("workspaceFocusedBorderEnabled"))
                readonly property int focusedBorderThicknessForMonitor: root.useUnfocusedAppearance ? root.opt("workspaceUnfocusedMonitorBorderThickness") : root.opt("workspaceFocusedBorderThickness")

                function getContrastingIconColor(bgColor) {
                    return Theme.isLightColor(bgColor, 0.4) ? Qt.rgba(0.15, 0.15, 0.15, 1) : Qt.rgba(0.8, 0.8, 0.8, 1);
                }

                readonly property color quickshellIconActiveColor: root.linesStyle ? activeColor : getContrastingIconColor(activeColor)
                readonly property color quickshellIconInactiveColor: getContrastingIconColor(unfocusedColor)

                function inkFromMode(mode, fill, fallbackInk) {
                    switch (mode) {
                    case "primary":
                    case "pri":
                        return Theme.onPrimary;
                    case "primaryContainer":
                        return Theme.onPrimaryContainer;
                    case "secondaryContainer":
                        return Theme.onSecondaryContainer;
                    case "tertiaryContainer":
                        return Theme.onTertiaryContainer;
                    case "error":
                    case "err":
                        return Theme.onError;
                    case "s":
                    case "sc":
                    case "sch":
                    case "schh":
                        return Theme.onSurface;
                    case "secondary":
                    case "sec":
                    case "tertiary":
                    case "ter":
                    case "surfaceText":
                    case "custom":
                    case "none":
                        return getContrastingIconColor(fill);
                    default:
                        return fallbackInk;
                    }
                }

                readonly property color activeInk: inkFromMode(activeColorMode, activeColor, Theme.onPrimary)
                readonly property color filledInk: {
                    if (isActive)
                        return activeInk;
                    if (isUrgent)
                        return inkFromMode(urgentColorMode, urgentColor, Theme.onError);
                    const idleInk = Theme.withAlpha(Theme.surfaceText, root.inactiveLabelAlpha);
                    if (isOccupied && !isHovered && occupiedColorMode !== "none")
                        return inkFromMode(occupiedColorMode, occupiedColor, idleInk);
                    return inkFromMode(unfocusedColorMode, unfocusedColor, idleInk);
                }
                readonly property color contentInk: {
                    if (root.expressiveStyle && !isActive && !contained)
                        return isPlaceholder ? Theme.surfaceTextAlpha : isHovered || isOccupied ? Theme.surfaceText : Theme.surfaceTextMedium;
                    // lines and inactive cards draw no fill, so their label sits on the bar
                    if (root.linesStyle || (root.cardsStyle && !isActive))
                        return isActive ? activeColor : isUrgent ? urgentColor : isPlaceholder ? Theme.surfaceTextAlpha : Theme.surfaceTextMedium;
                    if (isPlaceholder && !isActive && !isUrgent)
                        return Theme.surfaceTextAlpha;
                    return filledInk;
                }

                // a translucent fill gains a state layer on hover, an opaque one fades
                readonly property color hoverColor: Theme.withAlpha(unfocusedColor, unfocusedColor.a < 1 ? Math.min(1, unfocusedColor.a + Theme.stateLayerFocus) : root.hoverFadeAlpha)
                // the travelling shape paints the active fill, and an expressive workspace without a container is a bare dot
                readonly property color requestedColor: root.expressiveStyle && (isActive || !contained) ? Theme.withAlpha(fillColor, 0) : fillColor
                readonly property color fillColor: isActive ? activeColor : isUrgent ? urgentColor : isPlaceholder ? Theme.surfaceTextLight : isHovered ? hoverColor : isOccupied ? occupiedColor : unfocusedColor

                property bool colorAnimationReady: false

                readonly property color displayColor: pillColor.value

                DColorAnimation {
                    id: pillColor
                    to: delegateRoot.requestedColor
                    animated: delegateRoot.colorAnimationReady
                }

                Item {
                    id: dragHandler
                    anchors.fill: parent
                    property bool dragging: false
                    property point dragStartPos: Qt.point(0, 0)
                    property real dragAxisOffset: 0
                    readonly property var rootWorkspaceList: root.workspaceList

                    onRootWorkspaceListChanged: {
                        if (!dragging || root.reorderPending)
                            return;
                        dragging = false;
                        dragAxisOffset = 0;
                        mouseArea.mousePressed = false;
                    }
                }

                Connections {
                    target: root
                    function onReorderSettled() {
                        dragHandler.dragging = false;
                        dragHandler.dragAxisOffset = 0;
                    }
                }

                HoverHandler {
                    id: pillHover
                    enabled: !isPlaceholder
                }

                MouseArea {
                    id: mouseArea
                    anchors.fill: parent
                    visible: !isPlaceholder
                    hoverEnabled: !isPlaceholder
                    cursorShape: dragHandler.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    enabled: !isPlaceholder
                    acceptedButtons: Qt.LeftButton | Qt.RightButton

                    property bool mousePressed: false

                    onPressed: mouse => {
                        if (mouse.button === Qt.LeftButton && CompositorService.workspaceReorderSupported && root.opt("workspaceDragReorder") && !isPlaceholder) {
                            mousePressed = true;
                            dragHandler.dragStartPos = Qt.point(mouse.x, mouse.y);
                        }
                    }

                    onPositionChanged: mouse => {
                        if (!mousePressed || !CompositorService.workspaceReorderSupported || !root.opt("workspaceDragReorder") || isPlaceholder)
                            return;

                        if (!dragHandler.dragging) {
                            const distance = root.isVertical ? Math.abs(mouse.y - dragHandler.dragStartPos.y) : Math.abs(mouse.x - dragHandler.dragStartPos.x);
                            if (distance > 5) {
                                dragHandler.dragging = true;
                                root.dragSourceIndex = slot;
                                root.dragTargetIndex = slot;
                            }
                        }

                        if (!dragHandler.dragging)
                            return;

                        const rawAxisOffset = root.isVertical ? (mouse.y - dragHandler.dragStartPos.y) : (mouse.x - dragHandler.dragStartPos.x);

                        const itemSize = (root.isVertical ? delegateRoot.height : delegateRoot.width) + workspaceRow.spacing;
                        const maxOffsetPositive = (root.workspaceList.length - 1 - slot) * itemSize;
                        const maxOffsetNegative = -slot * itemSize;
                        const axisOffset = Math.max(maxOffsetNegative, Math.min(maxOffsetPositive, rawAxisOffset));
                        dragHandler.dragAxisOffset = axisOffset;

                        const slotOffset = Math.round(axisOffset / itemSize);
                        const newTargetIndex = Math.max(0, Math.min(root.workspaceList.length - 1, slot + slotOffset));

                        if (newTargetIndex !== root.dragTargetIndex) {
                            root.dragTargetIndex = newTargetIndex;
                        }
                    }

                    onReleased: mouse => {
                        const wasDragging = dragHandler.dragging;
                        const didReorder = wasDragging && root.dragTargetIndex >= 0 && root.dragTargetIndex !== root.dragSourceIndex;

                        if (didReorder) {
                            const sourceWs = root.recordOf(root.workspaceList[root.dragSourceIndex]);
                            const targetWs = root.recordOf(root.workspaceList[root.dragTargetIndex]);

                            if (sourceWs && targetWs && sourceWs.id !== undefined && targetWs.idx !== undefined) {
                                root.suppressShiftAnimation = true;
                                const destinationIndex = CompositorService.moveWorkspace(sourceWs, targetWs);
                                if (typeof destinationIndex === "number" && destinationIndex >= 0) {
                                    const destination = root.workspaceList.findIndex(entry => root.recordOf(entry)?.idx === destinationIndex);
                                    const slot = destination >= 0 ? destination : root.dragTargetIndex;
                                    const itemSize = (root.isVertical ? delegateRoot.height : delegateRoot.width) + workspaceRow.spacing;
                                    root.dragTargetIndex = slot;
                                    dragHandler.dragAxisOffset = (slot - root.dragSourceIndex) * itemSize;
                                    root.reorderPending = true;
                                    root.reorderSourceId = sourceWs.id;
                                    root.reorderDestination = slot;
                                    reorderSettleTimer.restart();
                                    mousePressed = false;
                                    return;
                                }
                                Qt.callLater(() => root.suppressShiftAnimation = false);
                            }
                        }

                        mousePressed = false;
                        dragHandler.dragging = false;
                        dragHandler.dragAxisOffset = 0;
                        root.dragSourceIndex = -1;
                        root.dragTargetIndex = -1;

                        if (wasDragging || isPlaceholder)
                            return;

                        if (mouse.button === Qt.LeftButton) {
                            if (delegateRoot.focusWindowAt(mouse.x, mouse.y))
                                return;
                            root.switchToWorkspaceByModelData(modelData);
                        } else if (mouse.button === Qt.RightButton) {
                            CompositorService.workspaceSecondaryAction(record, root.effectiveScreenName);
                            root.toggleHyprlandOverview();
                        }
                    }
                }

                Timer {
                    id: dataUpdateTimer
                    interval: Timing.debounceFast
                    onTriggered: delegateRoot.loadData()
                }

                function loadData() {
                    if (isPlaceholder) {
                        delegateRoot.loadedIcons = [];
                        delegateRoot.loadedIsUrgent = false;
                        return;
                    }

                    delegateRoot.loadedIsUrgent = CompositorService.loadWorkspaceUrgent(delegateRoot.record);
                    delegateRoot.loadedIcons = root.opt("showWorkspaceApps") ? root.getWorkspaceIcons(delegateRoot.record) : [];
                }

                function updateAllData() {
                    dataUpdateTimer.restart();
                }

                function windowIdAt(x, y) {
                    const layout = appIconsLoader.item?.iconsLayout;
                    if (!layout)
                        return null;
                    const point = layout.mapFromItem(mouseArea, x, y);
                    const icon = layout.childAt(point.x, point.y);
                    return icon?.windowId ?? null;
                }

                function focusWindowAt(x, y) {
                    const winId = delegateRoot.windowIdAt(x, y);
                    if (!winId)
                        return false;
                    return CompositorService.focusWindow(winId);
                }

                property bool collapsed: false
                property bool snapping: false

                width: root.isVertical ? root.widgetThickness : (shrunk ? root.collapsedSize : visualWidth)
                height: root.isVertical ? (shrunk ? root.collapsedSize : visualHeight) : root.widgetThickness

                readonly property real outlineWidth: dragHandler.dragging || isUrgent || isDropTarget ? Theme.outlineWidthFocused : 0
                readonly property color outlineColor: dragHandler.dragging ? Theme.primary : (isUrgent ? urgentColor : (isDropTarget ? Theme.primary : Theme.withAlpha(Theme.primary, 0)))

                Behavior on width {
                    enabled: !Theme.reduceMotion && !delegateRoot.snapping
                    NumberAnimation {
                        duration: delegateRoot.sizeDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: delegateRoot.sizeCurve
                        onRunningChanged: if (!running)
                            delegateRoot.entering = false
                    }
                }

                Behavior on height {
                    enabled: !Theme.reduceMotion && !delegateRoot.snapping
                    NumberAnimation {
                        duration: delegateRoot.sizeDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: delegateRoot.sizeCurve
                        onRunningChanged: if (!running)
                            delegateRoot.entering = false
                    }
                }

                Rectangle {
                    id: focusedBorderRing
                    x: root.isVertical ? (root.widgetThickness - width) / 2 + delegateRoot.underlineLineShift : (parent.width - width) / 2
                    y: root.isVertical ? (parent.height - height) / 2 : (root.widgetThickness - height) / 2 + delegateRoot.underlineLineShift
                    width: {
                        const borderWidth = (delegateRoot.focusedBorderEnabledForMonitor && isActive && !isPlaceholder) ? delegateRoot.focusedBorderThicknessForMonitor : 0;
                        return (!root.isVertical && delegateRoot.shrunk ? 0 : delegateRoot.visualWidth) + borderWidth * 2;
                    }
                    height: {
                        const borderWidth = (delegateRoot.focusedBorderEnabledForMonitor && isActive && !isPlaceholder) ? delegateRoot.focusedBorderThicknessForMonitor : 0;
                        return (root.isVertical && delegateRoot.shrunk ? 0 : delegateRoot.visualHeight) + borderWidth * 2;
                    }
                    topLeftRadius: visualContent.topLeftRadius + border.width
                    topRightRadius: visualContent.topRightRadius + border.width
                    bottomLeftRadius: visualContent.bottomLeftRadius + border.width
                    bottomRightRadius: visualContent.bottomRightRadius + border.width
                    color: "transparent"
                    border.width: (delegateRoot.focusedBorderEnabledForMonitor && isActive && !isPlaceholder) ? delegateRoot.focusedBorderThicknessForMonitor : 0
                    border.color: (delegateRoot.focusedBorderEnabledForMonitor && isActive && !isPlaceholder) ? focusedBorderColor : Theme.withAlpha(focusedBorderColor, 0)

                    Behavior on width {
                        enabled: !Theme.reduceMotion && !delegateRoot.snapping
                        NumberAnimation {
                            duration: delegateRoot.sizeDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: delegateRoot.sizeCurve
                        }
                    }

                    Behavior on height {
                        enabled: !Theme.reduceMotion && !delegateRoot.snapping
                        NumberAnimation {
                            duration: delegateRoot.sizeDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: delegateRoot.sizeCurve
                        }
                    }

                    Behavior on border.width {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveFastSpatial
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                        }
                    }

                    Behavior on border.color {
                        enabled: !Theme.reduceMotion
                        ColorAnimation {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }

                BarPillSurface {
                    id: visualContent
                    width: !root.isVertical && delegateRoot.shrunk ? 0 : delegateRoot.visualWidth
                    height: root.isVertical && delegateRoot.shrunk ? 0 : delegateRoot.visualHeight
                    x: root.isVertical ? (root.widgetThickness - width) / 2 + delegateRoot.underlineLineShift : (parent.width - width) / 2
                    y: root.isVertical ? (parent.height - height) / 2 : (root.widgetThickness - height) / 2 + delegateRoot.underlineLineShift
                    thickness: Math.min(width, height)
                    style: BarMetrics.widgetStyle(root.barConfig)
                    vertical: root.isVertical
                    joinedStart: root.segmented && slot > 0 && !isActive
                    joinedEnd: root.segmented && slot < root.workspaceList.length - 1 && !isActive
                    pressed: mouseArea.pressed
                    color: root.cardsStyle && !isActive ? "transparent" : delegateRoot.displayColor
                    radiusOverride: BarMetrics.indicatorRadius(root.indicatorStyle, thickness, root.roundness)
                    opacity: delegateRoot.shrunk ? 0 : (dragHandler.dragging ? root.dragOpacity : 1.0)

                    border.width: root.cardsStyle && !isActive ? Math.max(Theme.outlineWidth, delegateRoot.outlineWidth) : delegateRoot.outlineWidth
                    border.color: delegateRoot.outlineWidth > 0 ? delegateRoot.outlineColor : delegateRoot.displayColor

                    // an empty frame is an empty desktop; a window block marks it occupied
                    Rectangle {
                        anchors.centerIn: parent
                        visible: root.cardsStyle && isOccupied && !isActive && !appIconsLoader.active
                        width: Math.round(parent.width * root.cardWindowRatio)
                        height: Math.round(parent.height * root.cardWindowRatio)
                        radius: Math.min(Theme.cornerRadiusXXS, height / 2)
                        color: delegateRoot.displayColor
                    }

                    transform: Translate {
                        x: root.isVertical ? 0 : (dragHandler.dragging ? dragHandler.dragAxisOffset : 0)
                        y: root.isVertical ? (dragHandler.dragging ? dragHandler.dragAxisOffset : 0) : 0
                    }

                    Behavior on opacity {
                        enabled: !Theme.reduceMotion && !delegateRoot.snapping
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }

                    Behavior on width {
                        enabled: !Theme.reduceMotion && !delegateRoot.snapping
                        NumberAnimation {
                            duration: delegateRoot.sizeDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: delegateRoot.sizeCurve
                        }
                    }

                    Behavior on height {
                        enabled: !Theme.reduceMotion && !delegateRoot.snapping
                        NumberAnimation {
                            duration: delegateRoot.sizeDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: delegateRoot.sizeCurve
                        }
                    }

                    Behavior on border.width {
                        enabled: !Theme.reduceMotion
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveFastSpatial
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                        }
                    }

                    Behavior on border.color {
                        enabled: !Theme.reduceMotion
                        ColorAnimation {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }

                Loader {
                    id: appIconsLoader
                    anchors.fill: parent
                    active: root.expressiveStyle || root.opt("showWorkspaceApps") || root.opt("showWorkspaceIndex") || root.opt("showWorkspaceName") || loadedHasIcon
                    opacity: visualContent.opacity
                    transform: Translate {
                        x: root.isVertical ? 0 : (dragHandler.dragging ? dragHandler.dragAxisOffset : 0)
                        y: root.isVertical ? (dragHandler.dragging ? dragHandler.dragAxisOffset : 0) : 0
                    }
                    sourceComponent: Item {
                        id: contentRoot
                        readonly property real contentWidth: contentRow.item?.implicitWidth ?? 0
                        readonly property real contentHeight: contentRow.item?.implicitHeight ?? 0
                        property alias iconsLayout: contentRow.item

                        Loader {
                            id: contentRow
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: root.isVertical ? delegateRoot.underlineContentShift : 0
                            anchors.verticalCenterOffset: root.isVertical ? 0 : delegateRoot.underlineContentShift
                            sourceComponent: root.isVertical ? columnLayout : rowLayout
                        }

                        Component {
                            id: rowLayout
                            Row {
                                spacing: Theme.spacingXS
                                visible: loadedIcons.length > 0 || root.opt("showWorkspaceIndex") || root.opt("showWorkspaceName") || loadedHasIcon || trailingDots > 0

                                Item {
                                    visible: loadedHasIcon && loadedIconData?.type === "icon"
                                    width: wsIcon.width
                                    height: root.appIconSize

                                    DIcon {
                                        id: wsIcon
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: loadedIconData?.value ?? ""
                                        size: root.labelSize
                                        color: contentInk
                                        weight: (isActive && !isPlaceholder) ? 500 : 400
                                    }
                                }

                                Item {
                                    visible: loadedHasIcon && loadedIconData?.type === "text"
                                    // reserve the active weight so activating a workspace doesn't shift the bar
                                    width: Math.max(wsText.implicitWidth, Math.ceil(wsTextMetrics.advanceWidth))
                                    height: root.appIconSize

                                    StyledTextMetrics {
                                        id: wsTextMetrics
                                        text: wsText.text
                                        font.pixelSize: root.labelSize
                                        font.weight: Theme.fontWeightMedium
                                    }

                                    StyledText {
                                        id: wsText
                                        anchors.centerIn: parent
                                        text: loadedIconData?.value ?? ""
                                        color: contentInk
                                        font.pixelSize: root.labelSize
                                        font.weight: (isActive && !isPlaceholder) ? Theme.fontWeightMedium : Theme.fontWeight
                                    }
                                }

                                Item {
                                    visible: ((root.opt("showWorkspaceIndex") || root.opt("showWorkspaceName")) && !loadedHasIcon) || (loadedHasIcon && root.opt("showWorkspaceName") && hasWorkspaceName)
                                    width: Math.max(wsIndexText.implicitWidth, Math.ceil(wsIndexTextMetrics.advanceWidth))
                                    height: root.appIconSize

                                    StyledTextMetrics {
                                        id: wsIndexTextMetrics
                                        text: wsIndexText.text
                                        font.pixelSize: root.labelSize
                                        font.weight: Theme.fontWeightMedium
                                    }

                                    StyledText {
                                        id: wsIndexText
                                        anchors.centerIn: parent
                                        anchors.horizontalCenterOffset: root.expressiveStyle ? Math.round(wsIndexTextMetrics.advanceWidth / 2 - wsIndexTextMetrics.tightBoundingRect.x - wsIndexTextMetrics.tightBoundingRect.width / 2) : 0
                                        anchors.verticalCenterOffset: root.labelDigitShift
                                        text: loadedHasIcon ? (record?.name ?? "") : root.getWorkspaceIndex(record, slot)
                                        color: contentInk
                                        font.pixelSize: root.labelSize
                                        font.weight: (isActive && !isPlaceholder) ? Theme.fontWeightMedium : Theme.fontWeight
                                    }
                                }

                                Repeater {
                                    model: ScriptModel {
                                        values: loadedIcons.slice(0, root.opt("maxWorkspaceIcons"))
                                    }
                                    delegate: Item {
                                        width: root.appIconSize
                                        height: root.appIconSize
                                        readonly property var windowId: modelData.windowId
                                        readonly property bool appHighlightActive: root.opt("workspaceActiveAppHighlightEnabled") && modelData.active
                                        readonly property color appBorderColor: appHighlightActive ? focusedBorderColor : Theme.primarySelected
                                        readonly property color appGlyphColor: appHighlightActive ? focusedBorderColor : Theme.primary
                                        readonly property real appOpacity: modelData.active || root.opt("workspaceUnfocusedAppsFullOpacity") ? 1.0 : rowAppHover.hovered ? root.hoveredAppAlpha : root.unfocusedAppAlpha

                                        AppImage {
                                            id: rowAppIcon
                                            anchors.fill: parent
                                            source: modelData.icon || ""
                                            opacity: appOpacity
                                            visible: !modelData.isQuickshell && !modelData.isSteamApp && status === Image.Ready
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: !modelData.isQuickshell && !modelData.isSteamApp && rowAppIcon.status !== Image.Ready
                                            color: Theme.chipSurface
                                            radius: Math.min(Theme.cornerRadiusS, width / 2, height / 2)
                                            border.width: Theme.outlineWidth
                                            border.color: appBorderColor
                                            opacity: appOpacity

                                            StyledText {
                                                anchors.centerIn: parent
                                                text: (modelData.fallbackText || "?").charAt(0).toUpperCase()
                                                font.pixelSize: parent.width * 0.45
                                                color: appGlyphColor
                                                font.weight: Theme.fontWeightMedium
                                            }
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: !modelData.isQuickshell && modelData.isSteamApp && rowSteamIcon.status !== Image.Ready
                                            color: Theme.chipSurface
                                            radius: Math.min(Theme.cornerRadiusS, width / 2, height / 2)
                                            border.width: Theme.outlineWidth
                                            border.color: appBorderColor
                                            opacity: appOpacity

                                            DIcon {
                                                anchors.centerIn: parent
                                                size: parent.width * 0.7
                                                name: "sports_esports"
                                                color: appGlyphColor
                                            }
                                        }

                                        AppImage {
                                            anchors.fill: parent
                                            source: modelData.icon
                                            opacity: appOpacity
                                            visible: modelData.isQuickshell
                                            layer.enabled: true
                                            layer.effect: MultiEffect {
                                                saturation: 0
                                                colorization: 1
                                                colorizationColor: appHighlightActive ? focusedBorderColor : (isActive ? quickshellIconActiveColor : quickshellIconInactiveColor)
                                            }
                                        }

                                        AppImage {
                                            id: rowSteamIcon
                                            anchors.fill: parent
                                            source: modelData.icon
                                            opacity: appOpacity
                                            visible: modelData.isSteamApp && modelData.icon
                                        }

                                        DIcon {
                                            anchors.centerIn: parent
                                            size: root.appIconSize
                                            name: "sports_esports"
                                            color: appHighlightActive ? focusedBorderColor : Theme.widgetTextColor
                                            opacity: appOpacity
                                            visible: modelData.isSteamApp && !modelData.icon
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: (rowAppIcon.visible || rowSteamIcon.visible || modelData.isQuickshell) && appHighlightActive
                                            color: "transparent"
                                            radius: Math.min(Theme.cornerRadiusS, width / 2, height / 2)
                                            border.width: Theme.outlineWidth
                                            border.color: focusedBorderColor
                                            z: 1
                                        }

                                        HoverHandler {
                                            id: rowAppHover
                                        }

                                        CountBadge {
                                            visible: modelData.count > 1 && !isActive && !root.expressiveStyle
                                            text: modelData.count
                                            color: activeColor
                                            textColor: activeInk
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.rightMargin: -Theme.spacingXXS
                                            anchors.bottomMargin: -Theme.spacingXXS
                                            z: 2
                                        }
                                    }
                                }

                                Repeater {
                                    model: trailingDots
                                    Item {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: root.indicatorDotSize + Theme.spacingXS
                                        height: root.indicatorDotSize

                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: root.indicatorDotSize
                                            height: root.indicatorDotSize
                                            radius: root.indicatorDotSize / 2
                                            color: contentInk
                                        }
                                    }
                                }
                            }
                        }

                        Component {
                            id: columnLayout
                            Column {
                                spacing: Theme.spacingXS
                                visible: loadedIcons.length > 0 || root.opt("showWorkspaceIndex") || root.opt("showWorkspaceName") || loadedHasIcon || trailingDots > 0

                                DIcon {
                                    visible: loadedHasIcon && loadedIconData?.type === "icon"
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    name: loadedIconData?.value ?? ""
                                    size: root.labelSize
                                    color: contentInk
                                    weight: (isActive && !isPlaceholder) ? 500 : 400
                                }

                                StyledText {
                                    visible: loadedHasIcon && loadedIconData?.type === "text"
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: loadedIconData?.value ?? ""
                                    color: contentInk
                                    font.pixelSize: root.labelSize
                                    font.weight: (isActive && !isPlaceholder) ? Theme.fontWeightMedium : Theme.fontWeight
                                }

                                StyledTextMetrics {
                                    id: columnIndexMetrics
                                    text: columnIndexText.text
                                    font.pixelSize: root.labelSize
                                    font.weight: Theme.fontWeightMedium
                                }

                                StyledText {
                                    id: columnIndexText
                                    visible: (root.opt("showWorkspaceIndex") || root.opt("showWorkspaceName")) && !loadedHasIcon
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.horizontalCenterOffset: root.expressiveStyle ? Math.round(columnIndexMetrics.advanceWidth / 2 - columnIndexMetrics.tightBoundingRect.x - columnIndexMetrics.tightBoundingRect.width / 2) : 0
                                    transform: Translate {
                                        y: root.labelDigitShift
                                    }
                                    text: root.getWorkspaceIndex(record, slot)
                                    color: contentInk
                                    font.pixelSize: root.labelSize
                                    font.weight: (isActive && !isPlaceholder) ? Theme.fontWeightMedium : Theme.fontWeight
                                }

                                Repeater {
                                    model: ScriptModel {
                                        values: loadedIcons.slice(0, root.opt("maxWorkspaceIcons"))
                                    }
                                    delegate: Item {
                                        width: root.appIconSize
                                        height: root.appIconSize
                                        readonly property var windowId: modelData.windowId
                                        readonly property bool appHighlightActive: root.opt("workspaceActiveAppHighlightEnabled") && modelData.active
                                        readonly property color appBorderColor: appHighlightActive ? focusedBorderColor : Theme.primarySelected
                                        readonly property color appGlyphColor: appHighlightActive ? focusedBorderColor : Theme.primary
                                        readonly property real appOpacity: modelData.active || root.opt("workspaceUnfocusedAppsFullOpacity") ? 1.0 : colAppHover.hovered ? root.hoveredAppAlpha : root.unfocusedAppAlpha

                                        AppImage {
                                            id: colAppIcon
                                            anchors.fill: parent
                                            source: modelData.icon || ""
                                            opacity: appOpacity
                                            visible: !modelData.isQuickshell && !modelData.isSteamApp && status === Image.Ready
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: !modelData.isQuickshell && !modelData.isSteamApp && colAppIcon.status !== Image.Ready
                                            color: Theme.chipSurface
                                            radius: Math.min(Theme.cornerRadiusS, width / 2, height / 2)
                                            border.width: Theme.outlineWidth
                                            border.color: appBorderColor
                                            opacity: appOpacity

                                            StyledText {
                                                anchors.centerIn: parent
                                                text: (modelData.fallbackText || "?").charAt(0).toUpperCase()
                                                font.pixelSize: parent.width * 0.45
                                                color: appGlyphColor
                                                font.weight: Theme.fontWeightMedium
                                            }
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: !modelData.isQuickshell && modelData.isSteamApp && colSteamIcon.status !== Image.Ready
                                            color: Theme.chipSurface
                                            radius: Math.min(Theme.cornerRadiusS, width / 2, height / 2)
                                            border.width: Theme.outlineWidth
                                            border.color: appBorderColor
                                            opacity: appOpacity

                                            DIcon {
                                                anchors.centerIn: parent
                                                size: parent.width * 0.7
                                                name: "sports_esports"
                                                color: appGlyphColor
                                            }
                                        }

                                        AppImage {
                                            anchors.fill: parent
                                            source: modelData.icon
                                            opacity: appOpacity
                                            visible: modelData.isQuickshell
                                            layer.enabled: true
                                            layer.effect: MultiEffect {
                                                saturation: 0
                                                colorization: 1
                                                colorizationColor: appHighlightActive ? focusedBorderColor : (isActive ? quickshellIconActiveColor : quickshellIconInactiveColor)
                                            }
                                        }

                                        AppImage {
                                            id: colSteamIcon
                                            anchors.fill: parent
                                            source: modelData.icon
                                            opacity: appOpacity
                                            visible: modelData.isSteamApp && modelData.icon
                                        }

                                        DIcon {
                                            anchors.centerIn: parent
                                            size: root.appIconSize
                                            name: "sports_esports"
                                            color: appHighlightActive ? focusedBorderColor : Theme.widgetTextColor
                                            opacity: appOpacity
                                            visible: modelData.isSteamApp && !modelData.icon
                                        }

                                        Rectangle {
                                            anchors.fill: parent
                                            visible: (colAppIcon.visible || colSteamIcon.visible || modelData.isQuickshell) && appHighlightActive
                                            color: "transparent"
                                            radius: Math.min(Theme.cornerRadiusS, width / 2, height / 2)
                                            border.width: Theme.outlineWidth
                                            border.color: focusedBorderColor
                                            z: 1
                                        }

                                        HoverHandler {
                                            id: colAppHover
                                        }

                                        CountBadge {
                                            visible: modelData.count > 1 && !isActive && !root.expressiveStyle
                                            text: modelData.count
                                            color: activeColor
                                            textColor: activeInk
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.rightMargin: -Theme.spacingXXS
                                            anchors.bottomMargin: -Theme.spacingXXS
                                            z: 2
                                        }
                                    }
                                }

                                Repeater {
                                    model: trailingDots
                                    Item {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        width: root.indicatorDotSize
                                        height: root.indicatorDotSize + Theme.spacingXS

                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: root.indicatorDotSize
                                            height: root.indicatorDotSize
                                            radius: root.indicatorDotSize / 2
                                            color: contentInk
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Component.onCompleted: {
                    updateAllData();
                    delegateRoot.colorAnimationReady = true;
                }

                Connections {
                    target: CompositorService
                    function onSortedToplevelsChanged() {
                        delegateRoot.updateAllData();
                    }
                    function onWorkspaceStateChanged() {
                        delegateRoot.updateAllData();
                    }
                }
                readonly property var rootCurrentWorkspace: root.currentWorkspace
                // isActive flips at once, so the icons that size the pill must follow in the same frame
                onRootCurrentWorkspaceChanged: {
                    dataUpdateTimer.stop();
                    loadData();
                }
                readonly property bool iconIndexReady: IconThemeService.ready
                onIconIndexReadyChanged: updateAllData()
                Connections {
                    target: SettingsData
                    function onBarConfigsChanged() {
                        delegateRoot.updateAllData();
                    }
                    function onWorkspaceNameIconsChanged() {
                        delegateRoot.updateAllData();
                    }
                    function onAppIdSubstitutionsChanged() {
                        delegateRoot.updateAllData();
                    }
                }
                property var _extWindowsetsTrigger: root.useExtWorkspace ? WindowManager.windowsets : null
                on_ExtWindowsetsTriggerChanged: {
                    if (root.useExtWorkspace)
                        delegateRoot.updateAllData();
                }
            }
        }
    }
}
