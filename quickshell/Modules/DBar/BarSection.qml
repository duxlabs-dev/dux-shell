pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import "SegmentRoles.js" as SegmentRoles
import "OverflowLayout.js" as OverflowLayout
import "BarMotion.js" as BarMotion
import qs.DCommon.Common as DCommon

Item {
    id: root

    property var barContent: null
    property var surfaceContext: barContent?.surfaceContext ?? null
    property bool live: true
    property var widgetsModel: live ? (barContent?.[section + "WidgetsModel"] ?? null) : null
    property var components: barContent?.allComponents ?? null
    property bool noBackground: barConfig?.noBackground ?? false
    required property var axis
    property string section: "center"
    property var parentScreen: barContent?.barWindow?.screen ?? null
    property real widgetThickness: barContent?.barWindow?.widgetThickness ?? 30
    property real barThickness: barContent?.barWindow?.effectiveBarThickness ?? 48
    property real barSpacing: barContent?.barWindow?.effectiveSpacing ?? (barConfig?.spacing ?? 4)
    property bool notchBlackoutActive: barContent?.barWindow?.notchBlackoutActive ?? false
    property var barConfig: barContent?.barConfig ?? null
    readonly property bool editing: barContent?.barWindow?.editingWidgets ?? false
    property var blurBarWindow: barContent?.blurBarWindow ?? null
    property real sectionAvailablePrimarySize: 0
    property bool overrideAxisLayout: false
    property bool forceVerticalLayout: false
    property bool edgeIsScreenEdge: true
    property real crossEdgeExtension: 0
    property string widgetStyle: BarMetrics.widgetStyle(barConfig)
    property var roles: []
    property string overflowSegmentRole: "solo"
    property var entryRepeater: null
    property int entryRevision: 0
    property bool populated: false
    readonly property bool entriesSettled: {
        root.entryRevision;
        const count = entryRepeater?.count ?? 0;
        if (count !== (widgetsModel?.values?.length ?? 0))
            return false;
        for (let index = 0; index < count; index++) {
            const host = (entryRepeater.itemAt(index) as SectionEntry)?.host ?? null;
            if (!host || host.status === Loader.Loading)
                return false;
        }
        return true;
    }
    onEntriesSettledChanged: {
        if (entriesSettled)
            populated = true;
    }
    readonly property alias parkingHost: parkingHost
    readonly property var overflowIndices: barContent?.overflowPlan?.hidden?.[section] ?? []
    readonly property string overflowDefaultMode: barConfig?.[section + "OverflowMode"] === "bar" ? "bar" : "auto"
    readonly property int overflowPosition: Math.max(0, Math.min(entryRepeater?.count ?? 0, barConfig?.[section + "OverflowPosition"] ?? OverflowLayout.defaultPosition(section, entryRepeater?.count ?? 0)))
    readonly property var layoutEntries: {
        // Delegates incubate after count changes; entryRevision re-reads them once they land.
        root.entryRevision;
        const entries = [];
        for (let index = 0; index < (entryRepeater?.count ?? 0); index++) {
            const wrapper = entryRepeater.itemAt(index);
            entries.push({
                size: wrapper?.preferredSize ?? 0,
                min: wrapper?.minimumSize ?? 0,
                mode: wrapper?.overflowMode ?? "bar",
                priority: wrapper?.overflowPriority ?? 0
            });
        }
        return entries;
    }
    readonly property var allottedSizes: barContent?.overflowPlan?.caps?.[section] ?? []
    readonly property var hiddenEntries: {
        root.entryRevision;
        const entries = [];
        for (let index = 0; index < (entryRepeater?.count ?? 0); index++) {
            const wrapper = entryRepeater.itemAt(index);
            if (wrapper?.available && wrapper.inOverflow)
                entries.push(wrapper);
        }
        return entries;
    }
    readonly property int overflowCount: hiddenEntries.length
    readonly property SectionOverflow overflowItem: overflowLoader.item as SectionOverflow
    readonly property var overflowButton: overflowItem?.button ?? null
    readonly property var overflowParent: overflowItem?.popupParent ?? null
    readonly property var overflowSurface: overflowItem?.popout ?? null
    readonly property bool overflowOpen: overflowItem?.open ?? false
    property real overflowButtonPosition: 0
    property bool overflowWanted: false
    readonly property real overflowTriggerSize: widgetThickness
    readonly property bool overflowBackground: {
        root.entryRevision;
        let barePills = 0;
        for (let index = 0; index < (entryRepeater?.count ?? 0); index++) {
            const wrapper = entryRepeater.itemAt(index);
            const item = wrapper?.available ? wrapper.widgetItem : null;
            if (!item || !("widgetBackground" in item))
                continue;
            if (item.widgetBackground)
                return true;
            barePills++;
        }
        return barePills === 0 && !noBackground;
    }
    // Set when the section is placed.
    property var inlineOrder: []
    readonly property var leadingInlineItem: inlineItemAt(0)
    readonly property var trailingInlineItem: inlineItemAt(inlineOrder.length - 1)
    // Widgets slide and resize like the rest of the shell's spatial motion.
    readonly property var spring: Theme.reduceMotion ? null : Theme.springPreset("defaultSpatial")
    property bool moving: false
    property bool stepping: false

    signal layoutRequested
    // Synchronous: the section places its widgets in the same step that moved them.
    signal placeRequested

    FrameAnimation {
        running: root.moving
        // The first frame after idling reports the whole idle gap; a frame never moves more than a few frames' worth.
        onTriggered: root.step(Math.min(frameTime * 1000, 50))
    }

    function requestStep() {
        Qt.callLater(root.step, 0);
    }

    // Advances every widget's presence and length, then places the section once.
    function step(dt) {
        // A widget that changes while the section is stepping is picked up by the next step.
        if (stepping) {
            requestStep();
            return;
        }
        stepping = true;
        const coefficients = !spring ? null : dt <= 0 ? [1, 0, 0, 1] : DCommon.SpringSolver.frameCoefficients(spring.stiffness, spring.damping, spring.mass, dt / 1000);
        const dpr = parentScreen ? CompositorService.getScreenScale(parentScreen) : 1;
        let still = true;
        for (let index = 0; index < (entryRepeater?.count ?? 0); index++) {
            const wrapper = entryRepeater.itemAt(index);
            if (!wrapper)
                continue;
            const target = wrapper.motionTarget;
            // A widget's state starts with its first report once loaded, so nothing slides in as the bar starts.
            const state = wrapper.loaded || wrapper.motionState ? BarMotion.advance(wrapper.motionState, target, coefficients) : null;
            wrapper.motionState = state;
            const shown = BarMotion.reveal(state, wrapper.sized, wrapper.minimumOwnSize);
            wrapper.presence = shown.presence;
            wrapper.revealed = Theme.snap(shown.revealed, dpr);
            wrapper.given = Theme.snap(shown.given, dpr);
            wrapper.sliding = shown.sliding;
            if (state && !BarMotion.settled(state, target))
                still = false;
        }
        moving = !still;
        placeRequested();
        stepping = false;
    }

    function inlineEntries() {
        const entries = [];
        for (let index = 0; index < (entryRepeater?.count ?? 0); index++) {
            const wrapper = entryRepeater.itemAt(index);
            entries.push({
                size: wrapper?.revealed ?? 0,
                presence: wrapper?.presence ?? 1
            });
        }
        return entries;
    }

    Connections {
        target: root.entryRepeater
        function onItemAdded(index, item) {
            root.entryRevision++;
            root.requestStep();
        }
        function onItemRemoved(index, item) {
            root.entryRevision++;
            root.requestStep();
        }
    }

    onLayoutEntriesChanged: requestOverflowLayout()
    onOverflowIndicesChanged: requestStep()
    onOverflowPositionChanged: requestOverflowLayout()
    onOverflowTriggerSizeChanged: requestOverflowLayout()
    onWidgetSpacingChanged: requestOverflowLayout()

    function requestOverflowLayout() {
        layoutRequested();
        barContent?.requestOverflowLayout?.();
    }

    function inlineLayout() {
        return OverflowLayout.section(inlineEntries(), hiddenEntries.map(entry => entry.occurrenceOrder), widgetSpacing, overflowTriggerSize, overflowPosition);
    }

    // The gap between a widget and the neighbour it comes out from behind, so it is revealed from under that
    // neighbour rather than cut off in the gap. Also records the order the widgets are placed in.
    function assignHiddenRoom(entryIndices, starts, sizes) {
        const placed = [];
        for (let k = 0; k < entryIndices.length; k++) {
            if (starts[k] !== null && sizes[k] !== null)
                placed.push(k);
        }
        const leading = section === "left";
        for (let p = 0; p < placed.length; p++) {
            const k = placed[p];
            const wrapper = entryIndices[k] >= 0 ? entryRepeater?.itemAt(entryIndices[k]) : null;
            if (!wrapper)
                continue;
            const neighbour = leading ? placed[p - 1] : placed[p + 1];
            const gap = neighbour === undefined ? 0 : leading ? starts[k] - starts[neighbour] - sizes[neighbour] : starts[neighbour] - starts[k] - sizes[k];
            wrapper.hiddenRoom = Math.min(widgetSpacing, Math.max(0, gap));
        }
        const order = placed.map(k => entryIndices[k]).filter(index => {
            const wrapper = index >= 0 ? entryRepeater?.itemAt(index) : null;
            return index === -1 || (wrapper?.revealed ?? 0) > 0;
        });
        if (order.join() !== inlineOrder.join())
            inlineOrder = order;
    }

    function inlineItemAt(position) {
        root.entryRevision;
        const index = inlineOrder[position];
        if (index === undefined)
            return null;
        if (index === -1)
            return overflowButton;
        return entryRepeater?.itemAt(index)?.widgetItem ?? null;
    }

    Item {
        id: parkingHost
        width: 0
        height: 0
        clip: true
    }

    Loader {
        id: overflowLoader
        // Unloading while the popup is open destroys its window mid-flight and leaves a stale surface.
        active: root.overflowCount > 0 || root.overflowWanted
        sourceComponent: Component {
            SectionOverflow {
                sectionContext: root
            }
        }
        onLoaded: root.layoutRequested()
    }

    readonly property bool isVertical: overrideAxisLayout ? forceVerticalLayout : (axis?.isVertical ?? false)
    readonly property bool segmented: widgetStyle === "segments" && !noBackground
    readonly property real outlineThickness: (barConfig?.widgetOutlineEnabled ?? false) ? (barConfig?.widgetOutlineThickness ?? Theme.outlineWidth) : 0
    readonly property real widgetSpacing: (segmented ? BarMetrics.segmentGap : noBackground ? BarMetrics.bareGap : BarMetrics.pillGap) + outlineThickness * 2

    function refreshBlur() {
        blurBarWindow?.refreshBlurRegion?.();
    }

    function roleAt(index) {
        if (!segmented)
            return "solo";
        return roles[index] ?? "solo";
    }

    function participation(wrapper, visible, item) {
        if (!wrapper || !visible || wrapper.width <= 0 || wrapper.height <= 0)
            return null;
        return !!item && "segmentRole" in item;
    }

    // breakAt counts the overflow holder.
    function applyRoles(entries, participating, breakAt = -1) {
        const allEntries = entries.slice();
        const allStates = participating.slice();
        if (overflowCount > 0) {
            allEntries.splice(overflowPosition, 0, {
                widgetId: "overflow"
            });
            allStates.splice(overflowPosition, 0, true);
        }
        if (breakAt >= 0) {
            allEntries.splice(breakAt, 0, {
                widgetId: "separator"
            });
            allStates.splice(breakAt, 0, true);
        }
        const next = SegmentRoles.resolve(allEntries, allStates);
        if (breakAt >= 0)
            next.splice(breakAt, 1);
        const buttonRole = overflowCount > 0 ? next.splice(overflowPosition, 1)[0] : "solo";
        overflowSegmentRole = segmented ? buttonRole : "solo";
        if (next.join() !== roles.join())
            roles = next;
    }
}
