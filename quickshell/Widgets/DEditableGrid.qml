import QtQuick
import qs.Common
import "../Common/GridLayout.js" as GridUtils

Item {
    id: root

    property bool editMode: false
    property var sourceItems: []
    property var slotLayout: ({
            "slots": [],
            "totalHeight": 0
        })
    property real minimumHeight: 0
    property real contentPadding: 0
    property real placeholderRadius: Theme.cornerRadiusXL
    property bool animateLayout: false
    // Slots take layout changes as they come, for a layout that an animation elsewhere already drives frame by frame.
    property bool holdLayout: false
    property int draggingSourceIndex: -1
    property var dragCell: null
    property var sizePreview: null
    property var pinnedCells: null
    property real heldHeight: 0
    property real pinnedHeight: 0
    property var pinnedLayout: null
    property point dragScenePoint: Qt.point(0, 0)
    property rect dragRect
    // (sourceIndex, scenePoint, unsnapped rect) => true over an outside target, which holds the grid still.
    property var dragsOutside: null
    property bool heldOutside: false
    readonly property var heldItem: heldOutside ? (sourceItems[draggingSourceIndex] ?? null) : null
    // Takes (sourceIndex, scenePoint) and returns true when something outside the grid claims the dropped item.
    // The grid then stays mid-drag until that commit replaces the item.
    property var dropHandler: null
    // An item hovering from outside, placed first so the grid makes room for it.
    property var externalItem: null
    // A callback, not a signal: Qt 6.12 hands signal array parameters over as a V4Sequence that fails Array.isArray.
    property var commitHandler: null
    // The layout compacts upward, so a drop has to account for the hole the dragged item leaves.
    property bool gravity: false
    // Packs the items with the dragged one at its target, so a drop can tell whether gravity lifts it back above.
    property var packer: null
    property real rowStep: 1
    property int rowLimit: 0
    // Drops from outside also count this far down, landing on the row under the cards.
    property real dropHeight: 0
    readonly property alias tileModel: tiles
    readonly property bool interacting: draggingSourceIndex >= 0 || sizePreview !== null || externalItem !== null
    readonly property real layoutHeight: interacting ? Math.max(heldHeight, slotLayout.totalHeight) : slotLayout.totalHeight
    readonly property int interactingIndex: draggingSourceIndex >= 0 ? draggingSourceIndex : (sizePreview?.index ?? -1)
    readonly property var placementOrder: GridUtils.interactionOrder(sourceItems, pinnedCells, interactingIndex, externalItem !== null)
    readonly property var pinnedItems: pinnedCells ? GridUtils.placedItems(sourceItems, pinnedCells) : sourceItems
    readonly property var layoutItems: {
        const items = externalItem ? pinnedItems.concat([externalItem]) : pinnedItems;
        const changes = sizePreview?.changes ?? dragCell;
        if (interactingIndex < 0 || !changes)
            return items;
        const changed = items.map((item, i) => i === interactingIndex ? Object.assign({}, item, changes) : item);
        return gravity && dragCell && draggingSourceIndex >= 0 ? GridUtils.dropInto(changed, pinnedCells, draggingSourceIndex, dragCell, packer, rowStep, rowLimit) : changed;
    }

    implicitHeight: Math.max(minimumHeight, layoutHeight) + contentPadding * 2
    height: implicitHeight

    function pin() {
        pinnedLayout = slotLayout;
        pinnedCells = slotLayout.slots.slice();
        heldHeight = slotLayout.totalHeight;
        pinnedHeight = heldHeight;
    }

    function cancelInteraction() {
        if (!pinnedCells && !interacting)
            return;
        draggingSourceIndex = -1;
        dragCell = null;
        sizePreview = null;
        externalItem = null;
        heldOutside = false;
        pinnedCells = null;
        pinnedLayout = null;
        heldHeight = 0;
    }

    function committedItems() {
        return GridUtils.placedItems(layoutItems, slotLayout.commitSlots ?? slotLayout.slots);
    }

    function syncTiles() {
        animateLayout = false;
        cancelInteraction();
        const seen = {};
        const keys = sourceItems.map(item => {
            const base = JSON.stringify([item.id || "", item.instanceId || ""]);
            const count = seen[base] || 0;
            seen[base] = count + 1;
            return base + "#" + count;
        });
        for (let i = tiles.count - 1; i >= 0; i--) {
            if (keys.indexOf(tiles.get(i).key) < 0)
                tiles.remove(i);
        }
        for (let p = 0; p < keys.length; p++) {
            const json = JSON.stringify(sourceItems[p]);
            let current = -1;
            for (let j = p; j < tiles.count; j++) {
                if (tiles.get(j).key !== keys[p])
                    continue;
                current = j;
                break;
            }
            if (current < 0) {
                tiles.insert(p, {
                    "key": keys[p],
                    "json": json
                });
                continue;
            }
            if (current !== p)
                tiles.move(current, p, 1);
            if (tiles.get(p).json !== json)
                tiles.setProperty(p, "json", json);
        }
    }

    function beginDrag(sourceIndex) {
        if (!editMode || interacting || !sourceItems[sourceIndex])
            return;
        pin();
        draggingSourceIndex = sourceIndex;
    }

    function updateDragTarget(x, y) {
        const slot = draggingSourceIndex >= 0 ? (slotLayout.commitSlots ?? slotLayout.slots)[draggingSourceIndex] : null;
        if (!slot)
            return;
        dragRect = Qt.rect(x, y, slot.w, slot.h);
        heldOutside = dragsOutside?.(draggingSourceIndex, dragScenePoint, Qt.rect(x - contentPadding, y - contentPadding, slot.w, slot.h)) ?? false;
        if (heldOutside) {
            dragCell = null;
            return;
        }
        const point = mapFromItem(null, dragScenePoint.x, dragScenePoint.y);
        if (!GridUtils.inRows(pinnedLayout ?? slotLayout, point.y - contentPadding, rowLimit)) {
            dragCell = null;
            return;
        }
        const cell = GridUtils.cellAt(slotLayout, x - contentPadding, y - contentPadding, slot.cols, slot.rows, rowLimit);
        if (dragCell && dragCell.col === cell.col && dragCell.row === cell.row)
            return;
        dragCell = cell;
    }

    function endDrag() {
        if (draggingSourceIndex < 0)
            return;
        if (dropHandler?.(draggingSourceIndex, dragScenePoint))
            return;
        const items = committedItems();
        const moved = pinnedCells.some((cell, i) => cell && (cell.col !== items[i].col || cell.row !== items[i].row));
        cancelInteraction();
        if (moved)
            commitHandler?.(items);
    }

    function previewExternal(item, x, y, target = null) {
        if (!editMode || draggingSourceIndex >= 0 || sizePreview)
            return;
        if (!pinnedCells)
            pin();
        const cell = target ?? GridUtils.cellAt(slotLayout, x - contentPadding, y - contentPadding, item.w, item.h, rowLimit);
        if (externalItem?.id === item.id && externalItem?.w === item.w && externalItem?.h === item.h && externalItem?.col === cell.col && externalItem?.row === cell.row)
            return;
        externalItem = Object.assign({}, item, cell);
    }

    function hoverExternalAt(item, scenePoint, margin) {
        const point = mapFromItem(null, scenePoint.x, scenePoint.y);
        if (!editMode || point.x < -margin || point.x > width + margin || point.y < -margin || point.y > Math.max(height, dropHeight) + margin || !GridUtils.inRows(pinnedLayout ?? slotLayout, point.y - contentPadding, rowLimit)) {
            clearExternal();
            return false;
        }
        const size = Qt.size(item.w * slotLayout.colW + (item.w - 1) * slotLayout.gap, item.h * slotLayout.rowUnit + (item.h - 1) * slotLayout.gap);
        previewExternal(item, point.x - size.width / 2, Math.min(point.y, height + margin) - size.height / 2);
        return externalItem !== null;
    }

    function takeExternal() {
        if (!externalItem)
            return null;
        const items = committedItems();
        cancelInteraction();
        return items;
    }

    function clearExternal() {
        if (externalItem)
            cancelInteraction();
    }

    function previewSize(index, changes) {
        if (!editMode || draggingSourceIndex >= 0 || !sourceItems[index])
            return;
        if (!pinnedCells)
            pin();
        if (rowLimit > 0 && changes.h !== undefined)
            changes = Object.assign({}, changes, {
                "h": Math.min(changes.h, rowLimit - pinnedCells[index].row)
            });
        if (sizePreview?.index === index && JSON.stringify(sizePreview.changes) === JSON.stringify(changes))
            return;
        sizePreview = {
            "index": index,
            "changes": changes
        };
    }

    function commitSize() {
        const preview = sizePreview;
        if (!preview)
            return;
        const item = sourceItems[preview.index];
        const changed = item && Object.keys(preview.changes).some(key => item[key] !== preview.changes[key]);
        const items = committedItems();
        if (changed)
            commitHandler?.(items);
        cancelInteraction();
    }

    function commitChange(index, changes) {
        previewSize(index, changes);
        commitSize();
    }

    onSourceItemsChanged: syncTiles()
    onSlotLayoutChanged: {
        if (interacting)
            heldHeight = Math.max(heldHeight, slotLayout.totalHeight);
    }
    Component.onCompleted: syncTiles()
    onEditModeChanged: {
        if (!editMode)
            cancelInteraction();
    }

    Timer {
        interval: 0
        running: root.width > 0 && !root.animateLayout
        onTriggered: root.animateLayout = true
    }

    ListModel {
        id: tiles
    }

    Rectangle {
        readonly property var slot: root.slotLayout.slots[root.draggingSourceIndex >= 0 ? root.draggingSourceIndex : root.externalItem ? root.sourceItems.length : -1] ?? null

        visible: slot !== null && !root.heldOutside
        x: slot ? slot.x + root.contentPadding : 0
        y: slot ? slot.y + root.contentPadding : 0
        width: slot ? slot.w : 0
        height: slot ? slot.h : 0
        radius: root.placeholderRadius
        color: Theme.withAlpha(Theme.primary, Theme.stateLayerDrag)

        Behavior on x {
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveFastSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
            }
        }

        Behavior on y {
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveFastSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
            }
        }
    }
}
