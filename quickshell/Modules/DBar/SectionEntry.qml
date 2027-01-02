import QtQuick
import qs.Common
import "OverflowLayout.js" as OverflowLayout

Item {
    id: root

    required property var sectionContext
    required property var itemData
    required property int occurrenceOrder
    readonly property alias host: widgetLoader
    readonly property alias slot: slot
    readonly property alias item: widgetLoader.item
    readonly property var widgetItem: widgetLoader.item
    readonly property bool active: widgetLoader.active
    readonly property bool itemVisible: widgetItem?.visible ?? false
    readonly property real itemWidth: widgetItem?.width ?? 0
    readonly property real itemHeight: widgetItem?.height ?? 0
    readonly property real drawnSize: sectionContext.isVertical ? itemHeight : itemWidth

    // What the widget reports, from its own state only. A widget with a minimum is sized by the bar and draws at the
    // length it is given; any other draws its own length, animating it if it likes, and the bar follows it.
    readonly property bool sized: !!widgetItem && "minimumPrimarySize" in widgetItem
    readonly property real naturalSize: !widgetItem ? 0 : "naturalPrimarySize" in widgetItem ? widgetItem.naturalPrimarySize : drawnSize
    readonly property real minimumOwnSize: sized ? Math.min(naturalSize, widgetItem.minimumPrimarySize) : naturalSize
    readonly property bool loaded: active && widgetLoader.widgetEnabled && !!widgetItem
    readonly property bool wanted: loaded && (sectionContext.editing || widgetItem.surfaceHidden !== true) && (sized ? naturalSize > 0 : itemVisible && drawnSize > 0 && itemHeight > 0)
    readonly property var motionTarget: ({
            wanted: wanted,
            length: !sized ? drawnSize : allottedSize > 0 ? Math.min(naturalSize, allottedSize) : naturalSize,
            instant: !sized
        })
    // A widget that draws its own length is followed in the same frame, or it is drawn over its neighbour for a frame.
    onMotionTargetChanged: sized ? sectionContext.requestStep() : sectionContext.step(0)
    onWidgetItemChanged: motionState = null

    // Set by the section from BarMotion, never bound: how much of the widget shows, and the length it draws at.
    property var motionState: null
    property real presence: 0
    property real revealed: 0
    property real given: 0
    property bool sliding: false
    // Set by the section: the gap to the neighbour a sliding widget comes out from behind.
    property real hiddenRoom: 0

    // A widget parked in the overflow isn't live and may report another size; planning with that would bring it
    // straight back. Plan with its size from when it was last on the bar.
    property real liveNaturalSize: 0
    property real liveMinimumSize: 0
    onNaturalSizeChanged: if (presentationLive)
        liveNaturalSize = naturalSize
    onMinimumOwnSizeChanged: if (presentationLive)
        liveMinimumSize = minimumOwnSize
    onPresentationLiveChanged: if (presentationLive) {
        liveNaturalSize = naturalSize;
        liveMinimumSize = minimumOwnSize;
    }
    // The plan sees the widget the same whether it is on the bar or parked: one sliding out keeps its room until it has gone.
    readonly property bool available: loaded && (wanted || presence > 0)
    readonly property real preferredSize: !available ? 0 : presentationLive || liveNaturalSize <= 0 ? naturalSize : liveNaturalSize
    readonly property real minimumSize: !available ? 0 : presentationLive || liveNaturalSize <= 0 ? minimumOwnSize : Math.min(preferredSize, liveMinimumSize)
    readonly property real allottedSize: sectionContext.allottedSizes[occurrenceOrder] ?? 0
    readonly property string overflowMode: OverflowLayout.placement(itemData, sectionContext.overflowDefaultMode)
    readonly property real overflowPriority: OverflowLayout.priority(itemData)
    readonly property bool inOverflow: overflowMode === "always" || sectionContext.overflowIndices.includes(occurrenceOrder)
    readonly property bool inPopup: inOverflow && sectionContext.overflowOpen && !!sectionContext.overflowParent
    // A plugin has no noBackground of its own, its pill follows the bar's.
    readonly property bool paintsPill: !!widgetItem && ("noBackground" in widgetItem ? !widgetItem.noBackground : "horizontalBarPill" in widgetItem && !widgetItem.barConfig?.noBackground)
    readonly property bool participates: !inOverflow && revealed > 0
    readonly property bool presentationLive: !inOverflow || inPopup
    property real popupX: 0
    property real popupY: 0

    visible: active && widgetLoader.widgetEnabled && !inOverflow
    opacity: sectionContext.editing && itemData.enabled === false ? BarMetrics.hiddenWidgetOpacity : 1
    width: participates ? (sectionContext.isVertical ? sectionContext.width : revealed) : 0
    height: participates ? (sectionContext.isVertical ? revealed : itemHeight) : 0

    // The slot moves between the wrapper, the parking host and the popup.
    EdgeSlide {
        id: slot

        parent: root.inOverflow ? (root.inPopup ? root.sectionContext.overflowParent : root.sectionContext.parkingHost) : root
        x: root.inOverflow ? root.popupX : 0
        y: root.inOverflow ? root.popupY : 0
        width: root.inOverflow ? root.itemWidth : root.width
        height: root.inOverflow ? root.itemHeight : root.height
        vertical: root.sectionContext.isVertical
        // A widget comes out from behind the neighbour on its section's fixed side: the one before it in the leading
        // section, the one after it elsewhere. It is cut off at that neighbour's edge, not in the gap before it.
        from: root.sectionContext.section === "left" ? "start" : "end"
        sliding: root.sliding && !root.inOverflow
        overhang: root.hiddenRoom

        SectionWidget {
            id: widgetLoader
            // On the widget, not the slot: the bar editor sets the slot's opacity while dragging. The overflow only
            // lays out available entries, so a hidden one would draw at full size on top of the first. Hide it with
            // opacity, not visible: a hidden parent makes the widget report itself invisible, and it could never return.
            // Where a fade would hold the blur back, the pill only slides.
            opacity: root.inOverflow ? (root.available ? 1 : 0) : root.paintsPill && blurBarWindow?.pillFadeHidesBlur ? Math.ceil(root.presence) : root.presence
            enabled: root.presentationLive && (!root.inOverflow || root.available)
            live: root.presentationLive
            sectionContext: root.sectionContext
            widgetData: root.itemData
            occurrenceOrder: root.occurrenceOrder
            isFirst: !root.inOverflow && root.sectionContext.inlineOrder[0] === root.occurrenceOrder
            isLast: !root.inOverflow && root.sectionContext.inlineOrder[root.sectionContext.inlineOrder.length - 1] === root.occurrenceOrder
            sectionSpacing: root.inOverflow ? 0 : root.sectionContext.widgetSpacing
            segmentRole: root.inOverflow ? "solo" : root.sectionContext.roleAt(root.occurrenceOrder)
            blurBarWindow: root.inOverflow ? null : root.sectionContext.blurBarWindow
            notchBlackoutActive: !root.inOverflow && root.sectionContext.notchBlackoutActive
            isLeftBarEdge: !root.inOverflow && !isInColumn && section === "left" && root.sectionContext.edgeIsScreenEdge
            isRightBarEdge: !root.inOverflow && !isInColumn && section === "right" && root.sectionContext.edgeIsScreenEdge
            isTopBarEdge: !root.inOverflow && isInColumn && section === "left" && root.sectionContext.edgeIsScreenEdge
            isBottomBarEdge: !root.inOverflow && isInColumn && section === "right" && root.sectionContext.edgeIsScreenEdge
            crossEdgeExtension: !root.inOverflow && !isInColumn && section !== "center" ? root.sectionContext.crossEdgeExtension : 0
            allottedPrimarySize: root.inOverflow ? 0 : root.allottedSize
            drawnPrimarySize: root.inOverflow ? 0 : root.given
            overflowAnchor: root.inOverflow ? root.sectionContext.overflowButton : null
            overflowSurface: root.inOverflow ? root.sectionContext.overflowSurface : null
        }
    }
}
