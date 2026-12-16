pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import "CenterLayout.js" as CenterLayout

BarSection {
    id: root

    property var centerWidgets: []
    property int totalWidgets: 0
    property real totalSize: 0
    property real contentStart: 0
    property real contentSize: 0
    readonly property var bounds: barContent?.centerBounds ?? null
    readonly property real gapStart: isVertical ? NaN : (barContent?.centerGapStart ?? NaN)
    readonly property real gapEnd: isVertical ? NaN : (barContent?.centerGapEnd ?? NaN)
    property real splitEnd: NaN
    property bool layingOut: false
    entryRepeater: centerRepeater
    onLayoutRequested: layoutTimer.restart()
    // A timer would place the neighbours one frame after an animated widget resized.
    onInlineResized: updateLayout()

    onBoundsChanged: layoutTimer.restart()
    onGapStartChanged: layoutTimer.restart()
    onGapEndChanged: layoutTimer.restart()

    function requestLayout() {
        layoutTimer.restart();
    }

    function updateLayout() {
        if (layingOut) {
            layoutTimer.restart();
            return;
        }
        layingOut = true;
        try {
            positionWidgets();
            updateContentExtent();
            refreshBlur();
        } finally {
            layingOut = false;
        }
    }

    function updateContentExtent() {
        if (centerWidgets.length === 0) {
            contentStart = 0;
            contentSize = 0;
            return;
        }
        let start = Infinity;
        let end = -Infinity;
        for (const widget of centerWidgets) {
            const pos = isVertical ? widget.y : widget.x;
            const size = isVertical ? widget.height : widget.width;
            start = Math.min(start, pos);
            end = Math.max(end, pos + size);
        }
        if (!isNaN(splitEnd))
            end = Math.max(end, splitEnd);
        contentStart = start;
        contentSize = end - start;
    }

    function positionWidgets() {
        const length = isVertical ? height : width;
        if (length <= 0 || !visible)
            return;

        const widgets = [];
        const entries = [];
        const participating = [];
        for (let index = 0; index < centerRepeater.count; index++) {
            const wrapper = centerRepeater.itemAt(index) as SectionEntry;
            const widget = wrapper?.participates ? wrapper : null;
            widgets.push(widget);
            entries.push(wrapper?.itemData ?? null);
            participating.push(participation(wrapper, widget !== null, wrapper?.item));
        }
        const inline = inlineLayout();
        const gap = isNaN(gapStart) ? null : {
            start: gapStart,
            end: gapEnd
        };
        const layout = CenterLayout.resolve(inline.sizes, length, widgetSpacing, SettingsData.centeringMode, bounds, inline.anchor, gap);
        applyRoles(entries, participating, layout.split ?? -1);
        splitEnd = layout.split === undefined ? NaN : gap.end;
        for (let index = 0; index < inline.indices.length; index++) {
            if (inline.indices[index] === -1) {
                overflowButtonPosition = layout.positions[index];
                continue;
            }
            const widget = widgets[inline.indices[index]];
            if (!widget || layout.positions[index] === null)
                continue;
            if (isVertical) {
                widget.anchors.verticalCenter = undefined;
                widget.y = layout.positions[index];
                continue;
            }
            widget.anchors.horizontalCenter = undefined;
            widget.x = layout.positions[index];
        }
        centerWidgets = widgets.filter(widget => widget !== null);
        if (overflowButton)
            centerWidgets.push(overflowButton);
        totalWidgets = centerWidgets.length;
        totalSize = layout.totalSize;
    }

    height: parent.height
    width: parent.width
    anchors.centerIn: parent

    implicitWidth: isVertical ? widgetThickness : totalSize
    implicitHeight: isVertical ? totalSize : widgetThickness

    Timer {
        id: layoutTimer
        interval: 0
        repeat: false
        onTriggered: root.updateLayout()
    }

    Component.onCompleted: layoutTimer.restart()

    onWidthChanged: {
        if (width > 0)
            layoutTimer.restart();
    }

    onHeightChanged: {
        if (height > 0)
            layoutTimer.restart();
    }

    onVisibleChanged: {
        if (visible && (isVertical ? height : width) > 0)
            layoutTimer.restart();
    }

    onSegmentedChanged: layoutTimer.restart()

    Repeater {
        id: centerRepeater
        model: root.widgetsModel

        onCountChanged: layoutTimer.restart()

        SectionEntry {
            required property var modelData
            required property int index
            sectionContext: root
            itemData: modelData
            occurrenceOrder: index
            onParticipatesChanged: root.requestLayout()
            onItemWidthChanged: root.requestLayout()
            onItemHeightChanged: root.requestLayout()
            onActiveChanged: layoutTimer.restart()
        }
    }

    readonly property string settingsCenteringMode: SettingsData.centeringMode

    onSettingsCenteringModeChanged: layoutTimer.restart()
}
