import QtQuick
import qs.Common
import qs.Widgets

Item {
    id: root

    required property var pill
    property Item anchorItem: null
    property Component customContent: null
    property bool autoHover: false
    property bool blocked: false
    property bool hasContent: true
    property string text: ""
    property bool suppressOnPress: true
    property bool suppressed: false
    readonly property bool effectiveBlocked: blocked || !pill?.parentScreen || (pill?.barConfig?.hoverPopouts ?? false)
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
        if (!pill?.visible || effectiveBlocked || suppressed || !hasContent) {
            hide();
            return;
        }
        if (pill.isMouseHovered)
            show(text);
        else
            hide();
    }

    onEffectiveBlockedChanged: syncAutoHover()
    onHasContentChanged: syncAutoHover()
    onTextChanged: if (autoHover && shown)
        syncAutoHover()

    Connections {
        target: root.autoHover ? root.pill : null

        function onIsMouseHoveredChanged() {
            if (!root.pill.isMouseHovered)
                root.suppressed = false;
            root.syncAutoHover();
        }

        function onVisibleChanged() {
            root.syncAutoHover();
        }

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
        }
    }
}
