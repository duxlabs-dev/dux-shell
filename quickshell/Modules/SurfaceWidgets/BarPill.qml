import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.DBar

Item {
    id: root

    property var axis: null
    property bool surfaceLive: true
    property string section: "center"
    property var popoutTarget: null
    property var parentScreen: null
    property real widgetThickness: 30
    property real barThickness: 48
    property real barSpacing: 4
    property bool notchBlackoutActive: false
    property var barConfig: null
    property bool widgetBackground: !(barConfig?.noBackground ?? false)
    property bool noBackground: !widgetBackground
    property var blurBarWindow: null
    property alias content: contentLoader.sourceComponent
    property bool isVerticalOrientation: axis?.isVertical ?? false
    property bool isFirst: false
    property bool isLast: false
    property real sectionSpacing: 0
    property bool enableBackgroundHover: true
    property bool enableCursor: true
    property bool acceptMiddleClick: false
    property bool isAutoHideBar: false
    property bool edgeHovered: false
    property bool edgeHoveredTrailing: false
    readonly property bool outerHovered: mouseArea.containsMouse || edgeHovered || edgeHoveredTrailing
    readonly property real outerHoverX: mouseArea.containsMouse ? mouseArea.x + mouseArea.mouseX : (edgeHoveredTrailing ? width : 0)
    readonly property real outerHoverY: mouseArea.containsMouse ? mouseArea.y + mouseArea.mouseY : (edgeHoveredTrailing ? height : 0)
    readonly property bool isMouseHovered: visualContent.hovered || outerHovered
    property bool isLeftBarEdge: false
    property bool isRightBarEdge: false
    property bool isTopBarEdge: false
    property bool isBottomBarEdge: false
    property real crossEdgeExtension: 0
    property string segmentRole: "solo"
    property var splitOffsets: []
    readonly property var splitBounds: splitOffsets
    property bool splitJoined: true
    property real splitGap: BarMetrics.segmentGap
    property bool splitBlurPerSegment: false
    property int pressedSegment: 0
    readonly property int hoveredSegment: {
        if (!visualContent.split)
            return -1;
        if (mouseArea.containsMouse)
            return segmentIndexAt(mouseArea, mouseArea.mouseX, mouseArea.mouseY);
        if (edgeHovered)
            return 0;
        if (edgeHoveredTrailing)
            return splitBounds.length;
        return -1;
    }
    readonly property color defaultContentColor: notchBlackoutActive ? Theme.notchWidgetTextColor : Theme.widgetTextColor
    readonly property color defaultIconColor: notchBlackoutActive ? Theme.notchWidgetIconColor : Theme.widgetIconColor
    readonly property color defaultMutedColor: notchBlackoutActive ? Theme.notchSurfaceVariantText : Theme.surfaceVariantText
    readonly property color defaultActiveIconColor: notchBlackoutActive ? Theme.notchWidgetActiveIconColor : Theme.widgetActiveIconColor
    readonly property color defaultActiveTextColor: notchBlackoutActive ? Theme.notchWidgetActiveTextColor : Theme.widgetActiveTextColor
    readonly property color defaultInactiveIconColor: notchBlackoutActive ? Theme.notchWidgetInactiveIconColor : Theme.widgetInactiveIconColor
    readonly property color defaultAccentColor: notchBlackoutActive ? Theme.notchPrimary : Theme.primary
    readonly property color defaultOnAccentColor: notchBlackoutActive ? Theme.notchOnPrimary : Theme.onPrimary
    readonly property color defaultSecondaryColor: notchBlackoutActive ? Theme.notchSecondary : Theme.secondary
    readonly property color defaultErrorColor: notchBlackoutActive ? Theme.notchError : Theme.error
    readonly property color defaultWarningColor: notchBlackoutActive ? Theme.notchWarning : Theme.warning
    readonly property color defaultInfoColor: notchBlackoutActive ? Theme.notchInfo : Theme.info
    readonly property color defaultOutlineColor: notchBlackoutActive ? Theme.notchOutline : Theme.outlineButton
    readonly property color defaultDividerColor: notchBlackoutActive ? Theme.notchOutline : Theme.outlineVariant
    readonly property color defaultSelectedContainerColor: notchBlackoutActive ? Theme.notchSelectedContainer : Theme.selectedContainer
    readonly property color defaultOnSelectedContainerColor: notchBlackoutActive ? Theme.notchOnSelectedContainer : Theme.onSelectedContainer
    readonly property color defaultStateColor: notchBlackoutActive ? Theme.notchSurfaceText : Theme.onSurface
    property color contentColor: defaultContentColor
    readonly property real dpr: parentScreen ? CompositorService.getScreenScale(parentScreen) : 1
    readonly property real horizontalPadding: Theme.snap((barConfig?.widgetPadding ?? SettingsData.barWidgetPaddingDefault) * (widgetThickness / 30), dpr)
    readonly property real contentThickness: Math.max(0, widgetThickness - horizontalPadding * 2)
    readonly property real visualWidth: Theme.snap(isVerticalOrientation ? widgetThickness : (contentLoader.item ? (contentLoader.item.implicitWidth + horizontalPadding * 2) : 0), dpr)
    readonly property real visualHeight: Theme.snap(isVerticalOrientation ? (contentLoader.item ? (contentLoader.item.implicitHeight + horizontalPadding * 2) : 0) : widgetThickness, dpr)
    readonly property alias visualContent: visualContent
    readonly property alias contentItem: contentLoader.item
    readonly property real gapExtension: sectionSpacing
    readonly property real leftMargin: !isVerticalOrientation ? (isFirst ? gapExtension : gapExtension / 2) : 0
    readonly property real rightMargin: !isVerticalOrientation ? (isLast ? gapExtension : gapExtension / 2) : 0
    readonly property real topMargin: isVerticalOrientation ? (isFirst ? gapExtension : gapExtension / 2) : (axis?.edge === "top" ? crossEdgeExtension : 0)
    readonly property real bottomMargin: isVerticalOrientation ? (isLast ? gapExtension : gapExtension / 2) : (axis?.edge === "bottom" ? crossEdgeExtension : 0)
    readonly property real minTooltipY: {
        if (!parentScreen || !isVerticalOrientation || isAutoHideBar)
            return 0;
        return parentScreen.y > 0 ? barThickness + barSpacing : 0;
    }
    readonly property bool barUsesOverlayLayer: LayerShell.envUsesOverlay("DMS_DANKBAR_LAYER", (barConfig?.useOverlayLayer ?? false) || CompositorService.framePeerSurfacesUseOverlayForScreen(parentScreen))

    readonly property bool mirrored: !isVerticalOrientation && LayoutMirroring.enabled
    readonly property bool leadingJoined: segmentRole === "middle" || segmentRole === "last"
    readonly property bool trailingJoined: segmentRole === "middle" || segmentRole === "first"
    readonly property bool startJoined: isVerticalOrientation || !mirrored ? leadingJoined : trailingJoined
    readonly property bool endJoined: isVerticalOrientation || !mirrored ? trailingJoined : leadingJoined
    readonly property bool hoverPillActive: enableBackgroundHover && (!noBackground || notchBlackoutActive)
    readonly property real outerRadius: noBackground && !notchBlackoutActive ? 0 : BarMetrics.pillRadius(widgetThickness, noBackground ? "flat" : BarMetrics.widgetStyle(barConfig))
    readonly property real innerRadius: noBackground && !notchBlackoutActive ? 0 : BarMetrics.segmentInnerRadius
    property var pressSource: null
    readonly property bool pressed: mouseArea.pressed || (pressSource?.pressed ?? false)
    property real pressProgress: pressed && hoverPillActive ? 1 : 0
    readonly property bool radiusMotion: !Theme.reduceMotion
    readonly property real outlineThickness: (barConfig?.widgetOutlineEnabled ?? false) ? (barConfig?.widgetOutlineThickness ?? Theme.outlineWidth) : 0
    readonly property color outlineColor: {
        if (outlineThickness <= 0)
            return "transparent";
        const opacity = barConfig?.widgetOutlineOpacity ?? 1.0;
        switch (barConfig?.widgetOutlineColor || "primary") {
        case "surfaceText":
            return Theme.withAlpha(notchBlackoutActive ? Theme.notchSurfaceText : Theme.surfaceText, opacity);
        case "secondary":
            return Theme.withAlpha(notchBlackoutActive ? Theme.notchSecondary : Theme.secondary, opacity);
        default:
            return Theme.withAlpha(notchBlackoutActive ? Theme.notchPrimary : Theme.primary, opacity);
        }
    }
    readonly property color defaultFillColor: {
        if (noBackground)
            return "transparent";
        return BarMetrics.widgetFill(barConfig, notchBlackoutActive);
    }
    property color fillColor: defaultFillColor
    readonly property bool shadowEnabled: SettingsData.islandPillsFloat(barConfig) && !noBackground && fillColor.a > 0 && Theme.elevationEnabled && SettingsData.barElevationEnabled
    readonly property string autoBarShadowDirection: axis?.edge ?? "top"
    readonly property string effectiveShadowDirection: Theme.elevationLightDirection === "autoBar" ? autoBarShadowDirection : Theme.elevationLightDirection

    property real topLeftRadius: cornerRadius(startJoined)
    property real topRightRadius: cornerRadius(isVerticalOrientation ? startJoined : endJoined)
    property real bottomLeftRadius: cornerRadius(isVerticalOrientation ? endJoined : startJoined)
    property real bottomRightRadius: cornerRadius(endJoined)

    Behavior on pressProgress {
        enabled: root.radiusMotion
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveFastSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
        }
    }

    signal clicked
    signal pressedAt(real rootX, real rootY)
    signal rightClicked(real rootX, real rootY)
    signal middleClicked(real rootX, real rootY)
    signal wheel(var wheelEvent)

    // Centers of the gaps between neighboring items along the bar, measured from the laid out items so RTL works.
    function gapCenters(items, layout) {
        const vertical = isVerticalOrientation;
        const origin = horizontalPadding + (vertical ? layout.y : layout.x);
        const out = [];
        for (let i = 0; i + 1 < items.length; i++) {
            const a = items[i];
            const b = items[i + 1];
            if (!a || !b)
                return [];
            const aStart = vertical ? a.y : a.x;
            const aEnd = aStart + (vertical ? a.height : a.width);
            const bStart = vertical ? b.y : b.x;
            const bEnd = bStart + (vertical ? b.height : b.width);
            out.push(origin + (aStart < bStart ? (aEnd + bStart) / 2 : (bEnd + aStart) / 2));
        }
        return out.sort((x, y) => x - y);
    }

    function cornerRadius(joined, progress = pressProgress) {
        if (noBackground)
            return notchBlackoutActive ? BarMetrics.cornerRadius(widgetThickness, "flat", joined, progress) : 0;
        return BarMetrics.cornerRadius(widgetThickness, BarMetrics.widgetStyle(barConfig), joined, progress);
    }

    function segmentIndexAt(sourceItem, x, y) {
        if (!visualContent.split)
            return 0;
        const pos = sourceItem.mapToItem(visualContent, x, y);
        const along = isVerticalOrientation ? pos.y : pos.x;
        let index = 0;
        for (const bound of splitBounds) {
            if (along >= bound)
                index++;
        }
        return index;
    }

    function triggerRipple(sourceItem, mouseX, mouseY) {
        if (sourceItem !== root && "pressed" in sourceItem)
            pressSource = sourceItem;
        pressedSegment = segmentIndexAt(sourceItem, mouseX, mouseY);
        const segment = segmentRepeater.itemAt(pressedSegment);
        if (!segment)
            return;
        const pos = sourceItem.mapToItem(segment, mouseX, mouseY);
        segment.ripple.trigger(pos.x, pos.y);
    }

    function handlePress(mouse, source) {
        if (source !== root && "pressed" in source)
            pressSource = source;
        pressedSegment = segmentIndexAt(source, mouse.x, mouse.y);
        if (mouse.button === Qt.RightButton) {
            const rPos = source.mapToItem(root, mouse.x, mouse.y);
            root.rightClicked(rPos.x, rPos.y);
            return;
        }
        if (mouse.button === Qt.MiddleButton) {
            const mPos = source.mapToItem(root, mouse.x, mouse.y);
            root.middleClicked(mPos.x, mPos.y);
            return;
        }
        if (enableBackgroundHover)
            triggerRipple(source, mouse.x, mouse.y);
        const rootPos = source.mapToItem(root, mouse.x, mouse.y);
        root.pressedAt(rootPos.x, rootPos.y);
        if (popoutTarget) {
            if (popoutTarget.setBarContext) {
                const pos = root.axis?.edge === "left" ? 2 : (root.axis?.edge === "right" ? 3 : (root.axis?.edge === "top" ? 0 : 1));
                const bottomGap = root.barConfig ? (root.barConfig.bottomGap !== undefined ? root.barConfig.bottomGap : 0) : 0;
                popoutTarget.setBarContext(pos, bottomGap);
            }

            root.positionPopout(popoutTarget);
        }
        root.clicked();
    }

    function positionPopout(popout, visual, width) {
        const context = BarWidgetService.registrationForItem(root)?.context?.surface;
        if (context)
            return context.positionPopout(popout, root, root.section, visual, width);
        if (!popout?.setTriggerPosition)
            return false;
        const globalPos = (visual || root.visualContent).mapToItem(null, 0, 0);
        const currentScreen = parentScreen || Screen;
        const barPosition = root.axis?.edge === "left" ? 2 : (root.axis?.edge === "right" ? 3 : (root.axis?.edge === "top" ? 0 : 1));
        const pos = SettingsData.getPopupTriggerPosition(globalPos, currentScreen, barThickness, width ?? root.visualWidth, root.barSpacing, barPosition, root.barConfig);
        popout.setTriggerPosition(pos.x, pos.y, pos.width, section, currentScreen, barPosition, barThickness, root.barSpacing, root.barConfig, root);
        return true;
    }

    function screenPoint(item, x, y) {
        return BarWidgetService.registrationForItem(root)?.context?.surface?.screenPoint(item, x, y) ?? item.mapToItem(null, x, y);
    }

    function contextMenuAnchor() {
        const registration = BarWidgetService.registrationForItem(root);
        if (registration?.context?.owner?.overflowAnchor) {
            const anchor = registration.context.surface.popupAnchor(root);
            if (anchor) {
                const vertical = axis?.isVertical ?? false;
                return {
                    x: anchor.trigger.x + (vertical ? 0 : anchor.trigger.width / 2),
                    y: anchor.trigger.y + (vertical ? anchor.trigger.width / 2 : 0),
                    isVertical: vertical,
                    edge: axis?.edge ?? "top",
                    screen: anchor.screen
                };
            }
        }
        const screen = parentScreen || Screen;
        const vertical = axis?.isVertical ?? false;
        const edge = axis?.edge ?? "top";
        const gap = Math.max(Theme.spacingXS, barSpacing ?? Theme.spacingXS);
        const edgeInset = barThickness + barSpacing + gap;
        const center = screenPoint(root, width / 2, height / 2);
        if (vertical)
            return {
                x: edge === "left" ? edgeInset : screen.width - edgeInset,
                y: center.y,
                isVertical: true,
                edge: edge,
                screen: screen
            };
        return {
            x: center.x,
            y: edge === "bottom" ? screen.height - edgeInset : edgeInset,
            isVertical: false,
            edge: edge,
            screen: screen
        };
    }

    width: isVerticalOrientation ? barThickness : visualWidth
    height: isVerticalOrientation ? visualHeight : barThickness
    enabled: width > 0 && height > 0

    Item {
        id: visualContent
        width: root.visualWidth
        height: root.visualHeight
        anchors.centerIn: parent

        readonly property bool split: root.splitBounds.length > 0
        // Each end follows the press morph only when its own segment is pressed, like the fill.
        readonly property real blurStartRadius: root.cornerRadius(root.startJoined, !split || root.pressedSegment === 0 ? root.pressProgress : 0)
        readonly property real blurEndRadius: root.cornerRadius(root.endJoined, !split || root.pressedSegment === root.splitBounds.length ? root.pressProgress : 0)
        readonly property real blurTopLeftRadius: blurStartRadius
        readonly property real blurTopRightRadius: root.isVerticalOrientation ? blurStartRadius : blurEndRadius
        readonly property real blurBottomLeftRadius: root.isVerticalOrientation ? blurEndRadius : blurStartRadius
        readonly property real blurBottomRightRadius: blurEndRadius
        property bool hovered: false

        Repeater {
            id: segmentRepeater
            model: root.splitBounds.length + 1

            onItemAdded: Qt.callLater(root._updateBlurRegistration)
            onItemRemoved: (index, item) => {
                root._blurRegisteredWindow?.unregisterBlurWidget?.(item);
                root._blurRegisteredItems = root._blurRegisteredItems.filter(registered => registered !== item);
                Qt.callLater(root._updateBlurRegistration);
            }

            Item {
                id: segment
                required property int index
                readonly property alias ripple: ripple
                readonly property bool first: index === 0
                readonly property bool last: index >= root.splitBounds.length
                readonly property real along: first ? 0 : root.splitBounds[index - 1] + root.splitGap / 2
                readonly property real length: (last ? (root.isVerticalOrientation ? visualContent.height : visualContent.width) : root.splitBounds[index] - root.splitGap / 2) - along
                readonly property real pressProgress: !visualContent.split || index === root.pressedSegment ? root.pressProgress : 0
                readonly property real startRadius: root.cornerRadius(first ? root.startJoined : root.splitJoined, pressProgress)
                readonly property real endRadius: root.cornerRadius(last ? root.endJoined : root.splitJoined, pressProgress)
                readonly property real blurTopLeftRadius: fill.topLeftRadius
                readonly property real blurTopRightRadius: fill.topRightRadius
                readonly property real blurBottomLeftRadius: fill.bottomLeftRadius
                readonly property real blurBottomRightRadius: fill.bottomRightRadius

                x: root.isVerticalOrientation ? 0 : along
                y: root.isVerticalOrientation ? along : 0
                width: root.isVerticalOrientation ? visualContent.width : Math.max(0, length)
                height: root.isVerticalOrientation ? Math.max(0, length) : visualContent.height

                Loader {
                    anchors.fill: parent
                    active: root.shadowEnabled && width > 0 && height > 0
                    sourceComponent: ElevationShadow {
                        level: BarMetrics.elevationLevel
                        direction: root.effectiveShadowDirection
                        fallbackOffset: Theme.spacingXS
                        targetColor: "transparent"
                        topLeftRadius: fill.topLeftRadius
                        topRightRadius: fill.topRightRadius
                        bottomLeftRadius: fill.bottomLeftRadius
                        bottomRightRadius: fill.bottomRightRadius
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -root.outlineThickness
                    topLeftRadius: fill.topLeftRadius + root.outlineThickness
                    topRightRadius: fill.topRightRadius + root.outlineThickness
                    bottomLeftRadius: fill.bottomLeftRadius + root.outlineThickness
                    bottomRightRadius: fill.bottomRightRadius + root.outlineThickness
                    color: "transparent"
                    border.width: root.outlineThickness
                    border.color: root.outlineColor
                    visible: root.outlineThickness > 0 && !root.noBackground
                }

                Rectangle {
                    id: fill
                    anchors.fill: parent
                    topLeftRadius: segment.startRadius
                    topRightRadius: root.isVerticalOrientation ? segment.startRadius : segment.endRadius
                    bottomLeftRadius: root.isVerticalOrientation ? segment.endRadius : segment.startRadius
                    bottomRightRadius: segment.endRadius
                    color: root.fillColor
                }

                StateLayer {
                    id: stateLayer
                    stateColor: root.notchBlackoutActive ? Theme.notchSurfaceText : Theme.onSurface
                    topLeftRadius: fill.topLeftRadius
                    topRightRadius: fill.topRightRadius
                    bottomLeftRadius: fill.bottomLeftRadius
                    bottomRightRadius: fill.bottomRightRadius
                    enableRipple: false
                    hovered: containsMouse || (visualContent.split ? root.hoveredSegment === segment.index : root.isMouseHovered)
                    acceptedButtons: Qt.LeftButton | Qt.RightButton | (root.acceptMiddleClick ? Qt.MiddleButton : Qt.NoButton)
                    disabled: !root.hoverPillActive
                    cursorShape: root.enableCursor ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onContainsMouseChanged: visualContent.hovered = containsMouse
                    onPressed: mouse => root.handlePress(mouse, stateLayer)
                }

                DRipple {
                    id: ripple
                    rippleColor: root.notchBlackoutActive ? Theme.notchSurfaceText : Theme.surfaceText
                    topLeftRadius: fill.topLeftRadius
                    topRightRadius: fill.topRightRadius
                    bottomLeftRadius: fill.bottomLeftRadius
                    bottomRightRadius: fill.bottomRightRadius
                }
            }
        }

        FocusRing {
            topLeftRadius: root.topLeftRadius + Theme.focusRingOffset
            topRightRadius: root.topRightRadius + Theme.focusRingOffset
            bottomLeftRadius: root.bottomLeftRadius + Theme.focusRingOffset
            bottomRightRadius: root.bottomRightRadius + Theme.focusRingOffset
            visible: root.activeFocus
        }

        Loader {
            id: contentLoader
            anchors.verticalCenter: parent.verticalCenter
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }

    MouseArea {
        id: mouseArea
        z: -1
        x: -root.leftMargin
        y: -root.topMargin
        width: root.width + root.leftMargin + root.rightMargin
        height: root.height + root.topMargin + root.bottomMargin
        hoverEnabled: true
        cursorShape: root.enableCursor ? Qt.PointingHandCursor : Qt.ArrowCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | (root.acceptMiddleClick ? Qt.MiddleButton : Qt.NoButton)
        onPressed: mouse => root.handlePress(mouse, mouseArea)
        onWheel: wheelEvent => {
            wheelEvent.accepted = false;
            root.wheel(wheelEvent);
        }
    }

    property var _blurRegisteredWindow: null
    property var _blurRegisteredItems: []
    readonly property var _blurTargetWindow: BlurService.enabled && !!blurBarWindow && !!blurBarWindow.registerBlurWidget && !root.noBackground && root.visible && root.width > 0 && root.height > 0 ? blurBarWindow : null

    on_BlurTargetWindowChanged: _updateBlurRegistration()
    onSplitBlurPerSegmentChanged: Qt.callLater(_updateBlurRegistration)

    function _updateBlurRegistration() {
        const window = _blurTargetWindow;
        const items = [];
        if (window) {
            if (splitBlurPerSegment && visualContent.split) {
                for (let i = 0; i < segmentRepeater.count; i++) {
                    const segment = segmentRepeater.itemAt(i);
                    if (segment)
                        items.push(segment);
                }
            } else {
                items.push(visualContent);
            }
        }
        if (window === _blurRegisteredWindow && items.length === _blurRegisteredItems.length && items.every((item, i) => item === _blurRegisteredItems[i]))
            return;
        for (const item of _blurRegisteredItems)
            _blurRegisteredWindow?.unregisterBlurWidget?.(item);
        _blurRegisteredWindow = window;
        _blurRegisteredItems = items;
        for (const item of items)
            window.registerBlurWidget(item);
    }

    Component.onCompleted: _updateBlurRegistration()
    Component.onDestruction: {
        for (const item of _blurRegisteredItems)
            _blurRegisteredWindow?.unregisterBlurWidget?.(item);
    }
}
