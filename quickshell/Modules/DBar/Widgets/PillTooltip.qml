import QtQuick
import qs.Common
import qs.Widgets

Item {
    id: root

    required property var pill
    property var anchorItem: null
    property Component customContent: null
    property bool autoHover: true
    property bool hovered: (anchorItem?.hoverEnabled ?? false) ? anchorItem.containsMouse : (pill?.isMouseHovered ?? false)
    property bool blocked: false
    property bool hasContent: customContent !== null || text !== ""
    property string text: ""
    property bool multiline: false
    property bool suppressOnPress: true
    property bool suppressed: false
    readonly property bool pillVisible: pill?.visible ?? false
    readonly property bool effectiveBlocked: blocked || !pill?.parentScreen || (pill?.popoutTarget?.shouldBeVisible ?? false)
    readonly property bool shown: tip?.shown ?? false
    readonly property DTooltip tip: loader.item as DTooltip

    function show(text, from = root.anchorItem || root.pill) {
        loader.active = true;
        if (!tip)
            return;
        if (root.customContent === null)
            tip.text = text;
        const screen = pill.parentScreen || Screen;
        if (pill.isVerticalOrientation) {
            const pos = from.mapToItem(null, from.width / 2, from.height / 2);
            const isLeft = pill.axis?.edge === "left";
            const x = isLeft ? (pill.barThickness + pill.barSpacing + Theme.spacingXS) : (screen.width - pill.barThickness - pill.barSpacing - Theme.spacingXS);
            tip.show(text, x, pos.y + pill.minTooltipY, screen, isLeft, !isLeft);
            return;
        }
        const pos = from.mapToItem(null, from.width / 2, 0);
        let y = pill.barThickness + pill.barSpacing + Theme.spacingXS;
        if (pill.axis?.edge === "bottom") {
            const tooltipHeight = tip.tooltipHeight;
            y = screen.height - pill.barThickness - pill.barSpacing - Theme.spacingXS - tooltipHeight;
        }
        tip.show(text, pos.x, y, screen, false, false);
    }

    function hide() {
        tip?.hide();
        loader.active = false;
    }

    function suppress() {
        suppressed = true;
        hide();
    }

    function syncAutoHover() {
        if (!autoHover)
            return;
        if (!pillVisible || effectiveBlocked || suppressed || !hasContent) {
            hide();
            return;
        }
        if (hovered)
            show(text);
        else
            hide();
    }

    onEffectiveBlockedChanged: syncAutoHover()
    onHasContentChanged: syncAutoHover()
    onPillVisibleChanged: syncAutoHover()
    onHoveredChanged: {
        if (!hovered)
            suppressed = false;
        syncAutoHover();
    }
    onTextChanged: if (autoHover && shown)
        syncAutoHover()
    onAnchorItemChanged: if (autoHover && shown)
        syncAutoHover()

    Connections {
        target: root.autoHover ? root.pill : null

        function onPressedAt() {
            if (!root.suppressOnPress)
                return;
            root.suppress();
        }

        function onClicked() {
            if (!root.suppressOnPress)
                return;
            root.suppress();
        }
    }

    Loader {
        id: loader
        active: false
        sourceComponent: DTooltip {
            customContent: root.customContent
            multiline: root.multiline
        }
    }
}
