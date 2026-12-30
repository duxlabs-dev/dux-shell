pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Modals.DLauncherV2.Components
import "../../Common/settings/AppFolders.js" as AppFolders
import "../../DCommon/Common/WheelInput.js" as WheelInput
import "LiveSections.js" as Live

Item {
    id: root

    property var controller: null
    property var keyForwardTargets: []
    property Item focusReturnTarget: null
    property int gridColumns: controller?.gridColumns ?? 4
    readonly property int iconColumns: controller?.iconColumns ?? 0
    property bool leadingSectionHeaderAtBottom: false
    property bool showEmptyState: true
    property var _visualModel: ({
            rows: [],
            indexMap: {},
            heights: [],
            height: 0
        })
    readonly property var _visualRows: _visualModel.rows
    readonly property bool _dmenuMode: controller?.searchMode === "dmenu"
    readonly property var _flatIndexToRowMap: _visualModel.indexMap
    readonly property var _cumulativeHeights: _visualModel.heights
    property int _lastSelectedFlatIndex: -1
    property bool _selectionMotionReady: false
    property var transientSurfaceTracker: null
    property var _rowHeights: ({})
    // Strip of a just expanded card, revealed while its row grows and once more when it settles
    property string _revealStrip: ""
    property bool _instantStrip: false
    // A freshly opened launcher starts at the top instead of keeping the last session's rows in place
    property bool _scrollReset: false
    readonly property bool _bottomSectionHeaderActive: leadingSectionHeaderAtBottom && (controller?.sections?.length ?? 0) > 0

    readonly property real contentHeight: _visualModel.height
    readonly property int _densityLevel: Theme.densityLevel
    readonly property int pageRows: Math.max(1, Math.floor((height - LauncherMetrics.fadeLength) / (LauncherMetrics.rowHeight + LauncherMetrics.rowGap)))
    property real availableHeight: 0
    // Set while the host animates height, so fitted cells settle once instead of every frame
    required property bool resizing
    // Content-sized hosts follow fittedHeight, so their cells fit the budget rather than the current height
    readonly property real _fitSpace: availableHeight > 0 ? availableHeight : height
    readonly property real fittedHeight: {
        const rows = _visualModel.rows;
        const starts = _visualModel.heights;
        const inset = bottomSectionHeader.visible ? bottomSectionHeader.height + LauncherMetrics.resultsGap : 0;
        const viewport = availableHeight - inset;
        if (rows.length === 0 || _visualModel.height <= viewport + 1)
            return availableHeight;
        const limit = viewport - LauncherMetrics.fadeLength;
        let fitted = 0;
        for (let i = 0; i < rows.length; i++) {
            const bottom = starts[i] + rows[i].height;
            if (bottom > limit + 1) {
                // A strip row taller than the space left is clipped, not dropped, so an expanded card stays visible
                if (rows[i].type === "strip_row")
                    return availableHeight;
                break;
            }
            fitted = bottom;
        }
        return fitted > 0 ? Math.min(viewport, fitted + LauncherMetrics.fadeLength) + inset : availableHeight;
    }

    signal itemRightClicked(int index, var item, real mouseX, real mouseY)

    readonly property FolderPopup folderPopup: folderPopupLoader.item as FolderPopup
    property LauncherTile _dragTile: null
    property var _dragItem: null
    property int _pressIndex: -1
    property int _liftedIndex: -1
    property int _pressMemberIndex: -1
    property int _liftedMemberIndex: -1
    property int _dropTargetIndex: -1
    property point _pressScene: Qt.point(0, 0)
    property point _dragPoint: Qt.point(0, 0)
    property point _dragGrab: Qt.point(0, 0)
    property size _dragSize: Qt.size(0, 0)
    property bool _dragImageTile: false
    property bool _mouseDrag: false
    readonly property bool _pressActive: _pressIndex >= 0 || _pressMemberIndex >= 0
    readonly property bool _dragActive: _liftedIndex >= 0 || _liftedMemberIndex >= 0

    onVisibleChanged: {
        if (!visible)
            _resetDrag();
    }

    function _armDrag(tile, sceneX, sceneY, fromMouse, memberIndex = -1) {
        _resetDrag();
        const item = tile?.item;
        if (!item || controller?.searchQuery)
            return;
        const folderMove = item.type === "folder" && memberIndex < 0;
        if (item.type !== "app" && !folderMove)
            return;
        if (memberIndex < 0 && tile.flatIndex < 0)
            return;
        _dragTile = tile;
        _pressIndex = memberIndex < 0 ? tile.flatIndex : -1;
        _pressMemberIndex = memberIndex;
        _pressScene = Qt.point(sceneX, sceneY);
        _dragPoint = mapFromItem(null, sceneX, sceneY);
        _mouseDrag = fromMouse;
        tile.holdGrab = fromMouse;
        liftTimer.restart();
    }

    function _lift() {
        liftTimer.stop();
        const tile = _dragTile;
        if (!tile?.item || !visible) {
            _resetDrag();
            return;
        }
        const origin = tile.mapToItem(root, 0, 0);
        _dragItem = tile.item;
        _dragImageTile = tile.imageTile;
        _dragSize = Qt.size(tile.width, tile.height);
        _dragGrab = Qt.point(_dragPoint.x - origin.x, _dragPoint.y - origin.y);
        _liftedIndex = _pressIndex;
        _liftedMemberIndex = _pressMemberIndex;
        _updateDropTarget();
    }

    function _dragMove(sceneX, sceneY) {
        if (!_pressActive)
            return;
        if (!_dragActive && Math.hypot(sceneX - _pressScene.x, sceneY - _pressScene.y) >= (_dragTile?.dragThreshold ?? 0)) {
            if (!_mouseDrag) {
                _resetDrag();
                return;
            }
            _lift();
        }
        _dragPoint = mapFromItem(null, sceneX, sceneY);
        if (!_dragActive)
            return;
        if (_liftedMemberIndex < 0) {
            _updateDropTarget();
            return;
        }
        const popup = root.folderPopup;
        if (popup)
            popup.memberDragOutside = !popup.surfaceContains(sceneX, sceneY);
    }

    function _dragRelease(sceneX, sceneY) {
        if (!_dragActive) {
            _resetDrag();
            return;
        }
        _dragPoint = mapFromItem(null, sceneX, sceneY);
        const source = _dragItem;
        if (_liftedMemberIndex >= 0) {
            _releaseFromFolder(source.id, sceneX, sceneY);
            return;
        }
        const hit = _hitTest(_dragPoint);
        const target = _dropTargetFor(hit);
        _resetDrag();
        // The drop destroys its releasing delegate; defer until the handler returns.
        if (target)
            Qt.callLater(root._dropOn, hit.entry, source);
    }

    function _releaseFromFolder(sourceId, sceneX, sceneY) {
        const popup = root.folderPopup;
        const folderId = controllerActiveFolderId;
        _resetDrag();
        if (!popup || !folderId)
            return;
        if (!popup.surfaceContains(sceneX, sceneY)) {
            Qt.callLater(root._dropOutOfFolder, sourceId);
            return;
        }
        const targetId = popup.members[popup.memberIndexAt(sceneX, sceneY)]?.id ?? "";
        if (targetId && targetId !== sourceId)
            Qt.callLater(root._reorderInFolder, folderId, sourceId, targetId);
    }

    function _resetDrag() {
        if (!_pressActive)
            return;
        liftTimer.stop();
        if (_dragTile)
            _dragTile.holdGrab = false;
        _mouseDrag = false;
        if (root.folderPopup)
            root.folderPopup.memberDragOutside = false;
        _liftedIndex = -1;
        _liftedMemberIndex = -1;
        _dropTargetIndex = -1;
        _pressIndex = -1;
        _pressMemberIndex = -1;
        _dragTile = null;
        _dragItem = null;
    }

    function _hitTest(point) {
        if (!listClip.contains(listClip.mapFromItem(root, point.x, point.y)))
            return null;
        const contentPoint = mainListView.contentItem.mapFromItem(root, point.x, point.y);
        const row = _visualRows[mainListView.indexAt(contentPoint.x, contentPoint.y)];
        if (row?.type !== "grid_row")
            return null;
        const cellWidth = Math.floor(mainListView.width / row.cols);
        const listX = mainListView.mapFromItem(root, point.x, point.y).x;
        const column = Math.floor((I18n.isRtl ? mainListView.width - listX : listX) / cellWidth);
        return {
            entry: row.items[column] ?? null,
            sectionId: row.sectionId
        };
    }

    function _dropTargetFor(hit) {
        const target = hit?.entry?.item;
        const action = AppFolders.dropAction(_dragItem, target);
        if (!action || (action === "move" && hit.sectionId !== "apps"))
            return null;
        return target;
    }

    function _updateDropTarget() {
        if (_liftedMemberIndex >= 0)
            return;
        const hit = _hitTest(_dragPoint);
        _dropTargetIndex = _dropTargetFor(hit) ? hit.entry.flatIndex : -1;
    }

    function _dropOn(targetEntry, source) {
        const target = targetEntry.item;
        switch (AppFolders.dropAction(source, target)) {
        case "move":
            controller?.moveLauncherFolder(source.data.folderId, targetEntry.flatIndex);
            break;
        case "add":
            SessionData.addAppToLauncherFolder(target.data.folderId, source.id);
            break;
        case "create":
            controller?.createFolderWith([target.id, source.id]);
            break;
        }
    }

    function _dropOutOfFolder(sourceId) {
        SessionData.removeAppFromLauncherFolder(sourceId);
    }

    function _reorderInFolder(folderId, sourceId, targetId) {
        SessionData.moveAppInLauncherFolder(folderId, sourceId, targetId);
    }

    Timer {
        id: liftTimer
        interval: Timing.longPress
        onTriggered: root._lift()
    }

    readonly property int _dragScrollDirection: {
        if (_liftedIndex < 0)
            return 0;
        const y = _dragPoint.y - listClip.y;
        if (y < Theme.spacingXL)
            return -1;
        if (y > listClip.height - Theme.spacingXL)
            return 1;
        return 0;
    }

    Timer {
        id: dragScrollTimer
        interval: LauncherMetrics.dragScrollInterval
        repeat: true
        running: root._dragScrollDirection !== 0
        onTriggered: {
            const next = mainListView.contentY + root._dragScrollDirection * Theme.spacingL;
            mainListView.contentY = Math.max(mainListView.originY, Math.min(mainListView.maximumContentY, next));
            root._updateDropTarget();
        }
    }

    function _stripHeight(sectionId) {
        return Math.max(LauncherMetrics.rowHeight + LauncherMetrics.rowGap, _rowHeights[sectionId] ?? 0);
    }

    // Only this row and the offsets below it move; the delegate animates to the new height
    function _setStripHeight(sectionId, height) {
        const model = _visualModel;
        const i = model.rows.findIndex(row => row.type === "strip_row" && row.sectionId === sectionId);
        const first = !(sectionId in _rowHeights);
        const anchor = first ? -1 : _anchorRow();
        let delta = 0;
        // A first measurement or a row above what the user looks at resizes at once, so nothing visible slides
        _instantStrip = first || i < anchor;
        _keepRow(anchor, () => {
            _rowHeights = Object.assign({}, _rowHeights, {
                [sectionId]: height
            });
            delta = i < 0 ? 0 : _stripHeight(sectionId) - model.rows[i].height;
            if (delta === 0)
                return;
            model.rows[i].height += delta;
            for (let j = i + 1; j < model.heights.length; j++)
                model.heights[j] += delta;
            _visualModel = Object.assign({}, model, {
                height: model.height + delta
            });
        });
        const settled = _instantStrip || Theme.reduceMotion || !delta;
        _instantStrip = false;
        if (_revealStrip !== sectionId)
            return;
        const view = mainListView;
        const row = view.itemAtIndex(i);
        // Only a resize on screen reveals, so a strip scrolled away or recreated never pulls the list back
        const shown = row && row.y + row.height > view.contentY && row.y < view.contentY + view.height;
        // The row still animates to its new height, so reveal the final one
        if (shown)
            view.revealRange(row.y, row.y + _stripHeight(sectionId));
        if (!shown || settled)
            _revealStrip = "";
    }

    // The selected row while on screen, else the top row; found by id as the selected index may already be the new one
    function _anchorRow() {
        const view = mainListView;
        const holds = row => row.item?.id === _selectedId || row.items?.some(entry => entry.item.id === _selectedId) || row.type === "strip_row" && controller.sections.find(s => s.id === row.sectionId)?.items.some(it => it.id === _selectedId);
        const index = _selectedId === undefined ? -1 : _visualRows.findIndex(holds);
        const item = view.itemAtIndex(index);
        return item && item.y + item.height > view.contentY && item.y < view.contentY + view.height ? index : view.indexAt(0, view.contentY + 1);
    }

    // Live rows appearing or resizing above the anchor must not move it, other changes (typing) may; spacers vary with the first section
    function _keepRow(anchor, change) {
        const view = mainListView;
        const rows = _visualRows;
        const id = rows[anchor]?._rowId;
        const offset = (view.itemAtIndex(anchor)?.y ?? NaN) - view.contentY;
        const above = (list, end) => list.slice(0, end).filter(row => row.type !== "spacer" && !Live.isLive(row.sectionId)).map(row => row._rowId).join();
        change();
        const index = _visualRows.findIndex(row => row._rowId === id);
        if (isNaN(offset) || index < 0 || above(rows, anchor) !== above(_visualRows, index))
            return false;
        view.forceLayout();
        const y = view.itemAtIndex(index)?.y - offset;
        if (!isNaN(y))
            view.contentY = Math.max(view.originY, Math.min(y, view.originY + view.contentHeight - view.height));
        return true;
    }

    function _sectionMenu(section, sceneX, sceneY) {
        if (section)
            itemRightClicked(-1, {
                type: "live_section",
                data: section
            }, sceneX, sceneY);
    }

    function handleExpandedKey(event) {
        const item = controller?.selectedItem;
        // No search starts with a space, so in the empty field Space opens or closes the selected card
        const space = event.key === Qt.Key_Space && event.modifiers === Qt.NoModifier && controller?.searchQuery === "" && !controller.activeFolderId && focusReturnTarget?.inputFocused && Live.isLive(item?.section);
        const toggles = space && !!item.data?.expandable;
        try {
            if ((item?.id === controller?.expandedItemId && !(toggles && event.isAutoRepeat) || space && !toggles) && typeof mainListView.currentItem?.stripCard?.item?.handleKey === "function" && mainListView.currentItem.stripCard.item.handleKey(event) === true)
                return true;
        } catch (e) {
            controller.log.warn("Launcher section card handleKey failed:", e);
        }
        if (toggles && !event.isAutoRepeat)
            controller.executeItem(item);
        return toggles;
    }

    function _rebuildVisualModel() {
        root._resetDrag();
        root._selectionMotionReady = false;
        var sections = root.controller?.sections ?? [];
        var rows = [];
        var indexMap = {};
        var cumHeights = [];
        var cumY = 0;
        var hasGrid = false;
        var stripHeights = {};
        const rowHeight = LauncherMetrics.rowHeight + LauncherMetrics.rowGap;
        const sectionBand = LauncherMetrics.sectionBand;
        const sectionGap = LauncherMetrics.resultsGap;

        for (var s = 0; s < sections.length; s++) {
            var section = sections[s];
            var sectionId = section.id;

            var isDmenuSection = sectionId === "dmenu" || sectionId.indexOf("dmenu:") === 0;
            var showsHeader = !isDmenuSection || (section.title && section.title.length > 0);
            if (showsHeader && (!root._bottomSectionHeaderActive || s > 0)) {
                if (rows.length > 0) {
                    cumHeights.push(cumY);
                    rows.push({
                        _rowId: "sp_" + sectionId,
                        type: "spacer",
                        height: sectionGap
                    });
                    cumY += sectionGap;
                }
                cumHeights.push(cumY);
                rows.push({
                    _rowId: "h_" + sectionId,
                    type: "header",
                    section: section,
                    sectionId: sectionId,
                    height: sectionBand
                });
                cumY += sectionBand;
            }

            if (section.collapsed)
                continue;

            var versionTrigger = root.controller?.viewModeVersion ?? 0;
            void (versionTrigger);
            var mode = root.controller?.getSectionViewMode(sectionId) ?? "list";
            var items = section.items ?? [];
            var flatStartIndex = section.flatStartIndex ?? 0;

            if (mode === "row") {
                if (sectionId in root._rowHeights)
                    stripHeights[sectionId] = root._rowHeights[sectionId];
                for (var i = 0; i < items.length; i++)
                    indexMap[flatStartIndex + i] = rows.length;
                cumHeights.push(cumY);
                rows.push({
                    _rowId: "row_" + sectionId,
                    type: "strip_row",
                    sectionId: sectionId,
                    height: root._stripHeight(sectionId)
                });
                cumY += root._stripHeight(sectionId);
            } else if (mode === "list") {
                for (var i = 0; i < items.length; i++) {
                    var flatIdx = flatStartIndex + i;
                    indexMap[flatIdx] = rows.length;
                    cumHeights.push(cumY);
                    var rowId = items[i].id;
                    if (items[i].type === "dmenu") {
                        var d = items[i].data;
                        rowId += ":" + (d.checked ? 1 : 0) + (d.active ? 1 : 0) + (d.urgent ? 1 : 0);
                    }
                    rows.push({
                        _rowId: rowId,
                        type: "list_item",
                        item: isDmenuSection ? Object.assign({}, items[i]) : items[i],
                        flatIndex: flatIdx,
                        sectionId: sectionId,
                        firstInGroup: i === 0,
                        lastInGroup: i === items.length - 1,
                        height: rowHeight
                    });
                    cumY += rowHeight;
                }
            } else {
                hasGrid = hasGrid || mode === "grid";
                var cols = root.controller?.getGridColumns(sectionId) ?? root.gridColumns;
                var cellWidth = Math.floor(root.width / cols);
                var cellHeight = mode === "tile" ? cellWidth * LauncherMetrics.tileImageRatio : mode === "icons" ? LauncherMetrics.iconsCellHeight : cellWidth + LauncherMetrics.tileLabelHeight;
                var gridSpace = root._fitSpace - sectionBand - LauncherMetrics.fadeLength;
                if (mode === "grid" && gridSpace > 0) {
                    var target = Math.max(cellHeight * LauncherMetrics.gridDensityScale, Math.min(cellHeight, LauncherMetrics.tileMinHeight));
                    cellHeight = gridSpace / Math.max(1, Math.round(gridSpace / target));
                }
                var numRows = Math.ceil(items.length / cols);

                for (var r = 0; r < numRows; r++) {
                    var rowItems = [];
                    for (var c = 0; c < cols; c++) {
                        var idx = r * cols + c;
                        if (idx >= items.length)
                            break;
                        var fi = flatStartIndex + idx;
                        indexMap[fi] = rows.length;
                        rowItems.push({
                            item: items[idx],
                            flatIndex: fi
                        });
                    }
                    cumHeights.push(cumY);
                    rows.push({
                        _rowId: "gr_" + sectionId + "_" + r,
                        type: "grid_row",
                        items: rowItems,
                        sectionId: sectionId,
                        viewMode: mode,
                        cols: cols,
                        height: cellHeight
                    });
                    cumY += cellHeight;
                }
            }
        }

        // Heights of strips that went away must not come back with them
        root._rowHeights = stripHeights;
        root._visualModel = {
            rows: rows,
            indexMap: indexMap,
            heights: cumHeights,
            height: cumY,
            hasGrid: hasGrid
        };
    }

    property string _pendingSectionId: ""
    property var _selectedId

    // A refresh that keeps the selected item, even at a new index, must not scroll back to it
    function _selectionMoved() {
        const id = controller?.flatModel[controller.selectedFlatIndex]?.item?.id;
        const moved = id !== _selectedId;
        _selectedId = id;
        return moved;
    }

    Timer {
        id: rebuildTimer
        interval: 0
        onTriggered: {
            const kept = root._keepRow(root._scrollReset ? -1 : root._anchorRow(), root._rebuildVisualModel);
            root._scrollReset = false;
            if (root._selectionMoved() || !kept || root._pendingSectionId)
                selectionTimer.restart();
        }
    }

    Timer {
        id: selectionTimer
        interval: 0
        onTriggered: {
            if (root._pendingSectionId) {
                root.revealExpandedSection(root._pendingSectionId);
                root._pendingSectionId = "";
                return;
            }
            if (root.controller?.keyboardNavigationActive)
                root.ensureVisible(root.controller.selectedFlatIndex);
        }
    }

    on_DragTileChanged: {
        if (!_dragTile && (_pressIndex >= 0 || _pressMemberIndex >= 0))
            _resetDrag();
    }
    onIconColumnsChanged: rebuildTimer.restart()
    onGridColumnsChanged: rebuildTimer.restart()
    onWidthChanged: rebuildTimer.restart()
    on_FitSpaceChanged: _settleHeight()
    onResizingChanged: _settleHeight()

    function _settleHeight() {
        if (resizing)
            return;
        if (_visualModel.hasGrid)
            rebuildTimer.restart();
        else
            selectionTimer.restart();
    }
    onLeadingSectionHeaderAtBottomChanged: rebuildTimer.restart()
    // ScriptModel keeps rows whose _rowId matches, so their stale heights must be dropped first
    on_DensityLevelChanged: {
        root._visualModel = {
            rows: [],
            indexMap: {},
            heights: [],
            height: 0
        };
        rebuildTimer.restart();
    }

    Connections {
        target: root.controller
        function onSectionsChanged() {
            rebuildTimer.restart();
        }
        function onViewModeVersionChanged() {
            rebuildTimer.restart();
        }
        function onSearchModeChanged() {
            root._resetDrag();
            root._visualModel = {
                rows: [],
                indexMap: {},
                heights: [],
                height: 0
            };
        }
        // A new search starts at the top; else sections coming back above the first row stay out of view
        function onSearchQueryChanged() {
            root.resetScroll();
        }
        function onSectionExpanded(sectionId) {
            root._pendingSectionId = sectionId;
            rebuildTimer.restart();
        }
        function onExpandedItemIdChanged() {
            root._revealStrip = root.controller.expandedItemId ? root.controller.flatModel[root.controller.selectedFlatIndex]?.sectionId ?? "" : "";
            if (root.controller.expandedItemId)
                root.ensureVisible(root.controller.selectedFlatIndex);
        }
    }

    function resetScroll() {
        root._scrollReset = true;
        root._selectionMotionReady = false;
        root._lastSelectedFlatIndex = root.controller?.selectedFlatIndex ?? -1;
        mainListView.resetScroll();
    }

    function revealExpandedSection(sectionId) {
        for (var i = 0; i < _visualRows.length; i++) {
            if (_visualRows[i].sectionId === sectionId) {
                mainListView.positionViewAtIndex(i, ListView.Beginning);
                return;
            }
        }
    }

    function ensureVisible(index) {
        if (index < 0 || !controller?.flatModel || index >= controller.flatModel.length)
            return;
        var entry = controller.flatModel[index];
        if (!entry || entry.isHeader)
            return;
        var rowIndex = _flatIndexToRowMap[index];
        if (rowIndex === undefined)
            return;

        mainListView.revealIndex(rowIndex);
    }

    function getSelectedItemPosition() {
        var fallback = mapToItem(null, width / 2, height / 2);
        if (controllerActiveFolderId.length > 0)
            return root.folderPopup?.selectedCellScenePosition() ?? fallback;
        if (!controller?.flatModel || controller.selectedFlatIndex < 0)
            return fallback;

        var entry = controller.flatModel[controller.selectedFlatIndex];
        if (!entry || entry.isHeader)
            return fallback;

        var rowIndex = _flatIndexToRowMap[controller.selectedFlatIndex];
        if (rowIndex === undefined)
            return fallback;

        var rowY = (rowIndex < _cumulativeHeights.length) ? _cumulativeHeights[rowIndex] : 0;
        var row = _visualRows[rowIndex];
        if (!row)
            return fallback;

        var itemX = width / 2;
        var itemH = row.height;

        if (row.type === "grid_row") {
            var rowItems = row.items;
            for (var i = 0; i < rowItems.length; i++) {
                if (rowItems[i].flatIndex === controller.selectedFlatIndex) {
                    var cellWidth = Math.floor(width / row.cols);
                    itemX = (I18n.isRtl ? width - (i + 1) * cellWidth : i * cellWidth) + cellWidth / 2;
                    break;
                }
            }
        }

        var visualY = rowY - mainListView.contentY + mainListView.originY + itemH / 2;
        var clampedY = Math.max(LauncherMetrics.sectionBand, Math.min(height - LauncherMetrics.sectionBand, visualY));
        return mapToItem(null, itemX, clampedY);
    }

    readonly property int controllerSelectedFlatIndex: root.controller?.selectedFlatIndex ?? -1
    readonly property string controllerActiveFolderId: root.controller?.activeFolderId ?? ""
    property bool _folderPopupShown: false

    onControllerActiveFolderIdChanged: {
        if (controllerActiveFolderId.length > 0) {
            _folderPopupShown = true;
            return;
        }
        _resetDrag();
        if (!root.folderPopup?.close())
            _folderPopupShown = false;
    }

    function _hideFolderPopup() {
        if (controllerActiveFolderId.length === 0)
            _folderPopupShown = false;
    }

    Connections {
        target: root.controller
        ignoreUnknownSignals: true
        function onFolderOpened(folderId) {
            root.folderPopup?.open(folderId);
        }
    }

    function cellSceneRect(flatIndex, itemId) {
        const rowIndex = _flatIndexToRowMap[flatIndex];
        const row = _visualRows[rowIndex];
        const delegate = rowIndex === undefined ? null : mainListView.itemAtIndex(rowIndex);
        if (!row || !delegate)
            return null;
        let x = 0;
        let inset = 0;
        let width = mainListView.width;
        let height = row.height - LauncherMetrics.rowGap;
        if (row.type === "grid_row") {
            const column = row.items.findIndex(entry => entry.flatIndex === flatIndex);
            if (column < 0 || row.items[column].item?.id !== itemId)
                return null;
            const cellWidth = Math.floor(mainListView.width / row.cols);
            inset = LauncherMetrics.tileGap / 2;
            x = (I18n.isRtl ? mainListView.width - (column + 1) * cellWidth : column * cellWidth) + inset;
            width = cellWidth - LauncherMetrics.tileGap;
            height = row.height - LauncherMetrics.tileGap;
        } else if (row.type !== "list_item" || row.item?.id !== itemId) {
            return null;
        }
        const clipTop = delegate.mapToItem(listClip, x, inset).y;
        if (clipTop + height <= 0 || clipTop >= listClip.height)
            return null;
        const scene = delegate.mapToItem(null, x, inset);
        return {
            x: scene.x,
            y: scene.y,
            width: width,
            height: height
        };
    }

    onControllerSelectedFlatIndexChanged: {
        const previousRow = _visualModel.rows[_visualModel.indexMap[_lastSelectedFlatIndex]];
        const nextIndex = controllerSelectedFlatIndex;
        const nextRow = _visualModel.rows[_visualModel.indexMap[nextIndex]];
        _selectionMotionReady = previousRow !== undefined && nextRow !== undefined;
        _lastSelectedFlatIndex = nextIndex;
        _selectionMoved();
        if (controller?.keyboardNavigationActive)
            selectionTimer.restart();
    }

    Item {
        id: listClip
        anchors.fill: parent
        anchors.topMargin: stickyHeader.visible ? LauncherMetrics.sectionBand : 0
        anchors.bottomMargin: bottomSectionHeader.visible ? bottomSectionHeader.height + LauncherMetrics.resultsGap : 0
        clip: true

        DListView {
            id: mainListView
            y: -listClip.anchors.topMargin
            width: parent.width
            // Not via the sticky header's margin: it follows contentY, which a height change clamps
            height: root.height - listClip.anchors.bottomMargin
            fadeEdges: !stickyHeader.visible
            revealInsetTop: listClip.anchors.topMargin + fadeInset
            clip: true
            interactive: !root._dragActive
            scrollBarTopMargin: (root.controller?.sections?.length > 0) ? LauncherMetrics.sectionBand : 0

            // Dmenu can contain thousands of rows; diffing their identities is quadratic.
            model: root._dmenuMode ? root._visualRows.length : rowModel

            ScriptModel {
                id: rowModel
                values: root._dmenuMode ? [] : root._visualRows
                objectProp: "_rowId"
            }

            // Keep the drag's mouse grab alive by retaining only its row.
            currentIndex: root._flatIndexToRowMap[root._liftedIndex >= 0 ? root._liftedIndex : root.controller?.selectedFlatIndex] ?? -1
            highlightFollowsCurrentItem: false
            highlight: LauncherHighlight {
                animate: root._selectionMotionReady
                readonly property var row: root._visualRows[mainListView.currentIndex]
                readonly property Item card: row?.type === "strip_row" ? mainListView.currentItem?.stripCard ?? null : null
                readonly property bool gridRow: row?.type === "grid_row"
                readonly property bool tiled: gridRow || card !== null
                firstInGroup: gridRow || !card && (row?.firstInGroup ?? true)
                lastInGroup: gridRow || !card && (row?.lastInGroup ?? true)
                readonly property real cellWidth: gridRow ? Math.floor(mainListView.width / row.cols) : mainListView.width
                readonly property int column: gridRow ? row.items.findIndex(entry => entry.flatIndex === root.controller?.selectedFlatIndex) : 0
                x: card ? LauncherMetrics.rowCardGap / 2 : gridRow ? (I18n.isRtl ? mainListView.width - (column + 1) * cellWidth : column * cellWidth) + LauncherMetrics.tileGap / 2 : 0
                y: (mainListView.currentItem?.y ?? 0) + (tiled ? LauncherMetrics.tileGap / 2 : 0)
                width: card ? card.maskWidth - LauncherMetrics.rowCardGap : cellWidth - (gridRow ? LauncherMetrics.tileGap : 0)
                height: card ? card.surfaceHeight : Math.max(0, (mainListView.currentItem?.height ?? 0) - (tiled ? LauncherMetrics.tileGap : LauncherMetrics.rowGap))
                visible: row?.type === "list_item" || gridRow && column >= 0 || card !== null
                ring: card !== null

                // Cards move while the row resizes, so the ring sits on its card and only the way from the last one is animated
                property Item lastCard
                property real slide
                transform: Translate {
                    x: (card?.maskX ?? 0) + slide
                }
                // A refresh of the row changes the current card and changes it back in one go
                onCardChanged: Qt.callLater(follow)
                function follow() {
                    if (card === lastCard)
                        return;
                    slide = animate && !Theme.reduceMotion ? (lastCard?.maskX ?? 0) + slide - (card?.maskX ?? 0) : 0;
                    lastCard = card;
                    settle.restart();
                }
                DCommon.DAnim on slide {
                    id: settle
                    to: 0
                    duration: Theme.expressiveDurations.expressiveFastEffects
                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                }
            }

            delegate: Item {
                id: delegateRoot
                required property var modelData
                required property int index

                readonly property var rowData: root._dmenuMode ? root._visualRows[index] : modelData
                readonly property string rowType: rowData?.type ?? ""

                z: 1
                // An integer model never arms DListView's orphan sweep, so hide released delegates here.
                visible: index >= 0
                width: mainListView.width
                height: rowType === "strip_row" ? root._stripHeight(rowData.sectionId) : (rowData?.height ?? LauncherMetrics.rowHeight)

                // Cards report their natural height; the shell animates the row so plugins need not
                Behavior on height {
                    enabled: delegateRoot.rowType === "strip_row" && !root._instantStrip && !Theme.reduceMotion
                    DCommon.DAnim {
                        // The list's extent lags the animation, so a last row is only fully revealed now
                        onRunningChanged: if (!running && root._revealStrip === delegateRoot.rowData?.sectionId) {
                            root._revealStrip = "";
                            mainListView.revealIndex(delegateRoot.index);
                        }
                    }
                }

                Loader {
                    active: delegateRoot.rowType === "list_item"
                    sourceComponent: Rectangle {
                        parent: mainListView.contentItem
                        x: delegateRoot.x
                        y: delegateRoot.y
                        width: delegateRoot.width
                        height: delegateRoot.height - LauncherMetrics.rowGap
                        z: -1
                        visible: delegateRoot.visible
                        color: Theme.foregroundColor(Theme.cardSurface, Theme.isFloatingWindow(root))
                        border.width: Theme.layerOutlineWidth
                        border.color: Theme.outlineMedium
                        radius: Theme.groupedListInnerRadius
                        topLeftRadius: delegateRoot.rowData?.firstInGroup ? Theme.groupedListOuterRadius : radius
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: delegateRoot.rowData?.lastInGroup ? Theme.groupedListOuterRadius : radius
                        bottomRightRadius: bottomLeftRadius
                    }
                }

                Loader {
                    anchors.fill: parent
                    anchors.bottomMargin: LauncherMetrics.resultsGap
                    active: delegateRoot.rowType === "header"
                    visible: active
                    sourceComponent: SectionHeader {
                        focusReturnTarget: root.focusReturnTarget
                        onRightClicked: (sceneX, sceneY) => root._sectionMenu(delegateRoot.rowData?.section, sceneX, sceneY)
                        section: delegateRoot.rowData?.section ?? null
                        controller: root.controller
                        viewMode: {
                            var vt = root.controller?.viewModeVersion ?? 0;
                            void (vt);
                            return root.controller?.getSectionViewMode(delegateRoot.rowData?.sectionId ?? "") ?? "list";
                        }
                        canChangeViewMode: {
                            var vt = root.controller?.viewModeVersion ?? 0;
                            void (vt);
                            return root.controller?.canChangeSectionViewMode(delegateRoot.rowData?.sectionId ?? "") ?? false;
                        }
                        canCollapse: root.controller?.canCollapseSection(delegateRoot.rowData?.sectionId ?? "") ?? false
                        transientSurfaceTracker: root.transientSurfaceTracker
                    }
                }

                Loader {
                    anchors.fill: parent
                    anchors.topMargin: 0
                    anchors.bottomMargin: LauncherMetrics.rowGap
                    active: delegateRoot.rowType === "list_item"
                    visible: active
                    sourceComponent: LauncherRow {
                        focusPolicy: Qt.NoFocus
                        keyForwardTargets: root.keyForwardTargets
                        firstInGroup: delegateRoot.rowData?.firstInGroup ?? true
                        lastInGroup: delegateRoot.rowData?.lastInGroup ?? true
                        externalHighlight: true
                        item: delegateRoot.rowData?.item ?? null
                        isSelected: (delegateRoot.rowData?.flatIndex ?? -1) === root.controller?.selectedFlatIndex
                        controller: root.controller
                        flatIndex: delegateRoot.rowData?.flatIndex ?? -1

                        onClicked: {
                            if (root.controller && delegateRoot.rowData?.item) {
                                root.controller.executeItem(delegateRoot.rowData.item);
                            }
                        }

                        onRightClicked: (mouseX, mouseY) => {
                            root.itemRightClicked(delegateRoot.rowData?.flatIndex ?? -1, delegateRoot.rowData?.item ?? null, mouseX, mouseY);
                        }
                    }
                }

                readonly property Item stripCard: stripLoader.item?.currentItem ?? null

                Loader {
                    id: stripLoader
                    anchors.fill: parent
                    active: delegateRoot.rowType === "strip_row"
                    // DListView's wheel and momentum handling assume vertical scrolling
                    sourceComponent: ListView {
                        id: strip

                        readonly property string sectionId: delegateRoot.rowData?.sectionId ?? ""
                        readonly property var liveSection: root.controller?.sections.find(s => s.id === sectionId) ?? null
                        readonly property var cards: {
                            // In-place refreshes replace the section's items without a new sections array
                            void (root.controller?.liveRevision);
                            return liveSection?.items ?? [];
                        }
                        readonly property real cardsHeight: contentItem.children.reduce((h, c) => Math.max(h, c.item?.implicitHeight ?? 0), 0)

                        readonly property int selectedCard: (root.controller?.selectedFlatIndex ?? -1) - (liveSection?.flatStartIndex ?? 0)
                        readonly property int expandedIndex: cards.findIndex(c => c.id === root.controller?.expandedItemId)
                        readonly property real cardWidth: Math.floor(Math.max(width / Math.max(1, cards.length), LauncherMetrics.rowCardMinWidth))
                        readonly property real expandedWidth: Math.floor(Math.max(cardWidth, Math.min(LauncherMetrics.rowCardExpandedSpan * LauncherMetrics.rowCardMinWidth, width - 2 * band)))
                        readonly property real restWidth: Math.floor(Math.max(LauncherMetrics.rowCardMinWidth, (width - expandedWidth) / Math.max(1, cards.length - 1)))
                        readonly property int motion: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveDefaultSpatial
                        readonly property int fade: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveEffects
                        // M3 carousel small item (40-56 dp) and its gap, at either end while cards run past it
                        readonly property real band: LauncherMetrics.rowHeight + LauncherMetrics.rowCardGap
                        // The scroll toward the first card of a gesture with a card open; NaN once it moved one
                        property real gesture: 0
                        // Where a drag began with a card open, else NaN
                        property real dragFrom: NaN

                        orientation: ListView.Horizontal
                        interactive: contentWidth > width
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        // The view follows the selected card clear of the small end items, also while it widens, with an animated scroll
                        currentIndex: selectedCard >= 0 && selectedCard < cards.length ? selectedCard : -1
                        highlightRangeMode: ListView.ApplyRange
                        preferredHighlightBegin: band
                        preferredHighlightEnd: width - band
                        displayMarginBeginning: cardWidth
                        displayMarginEnd: cardWidth
                        highlightMoveDuration: motion
                        highlightMoveVelocity: -1
                        highlightResizeDuration: motion
                        highlightResizeVelocity: -1

                        add: Transition {
                            NumberAnimation {
                                property: "opacity"
                                from: 0
                                to: 1
                                duration: strip.fade
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                            }
                            DCommon.DAnim {
                                property: "scale"
                                from: Theme.popupEnterScale
                                to: 1
                                duration: strip.motion
                            }
                        }
                        remove: Transition {
                            NumberAnimation {
                                property: "opacity"
                                to: 0
                                duration: strip.fade
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                            }
                            DCommon.DAnim {
                                property: "scale"
                                to: Theme.popupEnterScale
                                duration: strip.motion
                            }
                        }
                        displaced: Transition {
                            DCommon.DAnim {
                                property: "x"
                                duration: strip.motion
                            }
                        }

                        // M3 multi-browse carousel: one card past either end is masked down into a small item, so cards shrink as they leave
                        function keyline(x) {
                            const k = band / cardWidth, start = band * overflow(0), end = width - band * overflow(1);
                            return Math.max(0, Math.min(width, x < start ? start - (start - x) * k : x > end ? end + (x - end) * k : x));
                        }

                        // How far the cards run past the left (0) or right (1) end, up to one card
                        function overflow(side) {
                            const hidden = side ? originX + contentWidth - width - contentX : contentX - originX;
                            return Math.max(0, Math.min(1, hidden / cardWidth));
                        }

                        // M3 carousel snapping: the card nearest the start keyline sits on it, or the strip rests on the nearer end.
                        // Not snapMode: its relayout fixups also snap at rest, against the selection and expansion scrolls.
                        function snapped(x) {
                            const end = originX + contentWidth - width, card = itemAt(x + band, height / 2);
                            const edge = card && x + band - card.x > card.width / 2 ? card.x + card.width : card?.x ?? x + band;
                            return end - x < cardWidth / 2 ? end : Math.max(originX, Math.min(end, edge - band));
                        }
                        // While a card is open, a scroll gesture or drag past a small item's width moves one card, as Left/Right do
                        function step(back) {
                            if (back > 0)
                                root.controller.selectLeft();
                            else
                                root.controller.selectRight();
                        }
                        onMovementStarted: {
                            settle.stop();
                            dragFrom = expandedIndex >= 0 ? contentX : NaN;
                        }
                        onFlickStarted: if (!isNaN(dragFrom))
                            cancelFlick()
                        onMovementEnded: {
                            const from = root.controller.selectedFlatIndex;
                            if (Math.abs(contentX - dragFrom) >= band)
                                step((contentX - dragFrom) * (effectiveLayoutDirection === Qt.RightToLeft ? 1 : -1));
                            // After a step the strip is not snapped: a newly open card keeps itself in view as it widens
                            if (root.controller.selectedFlatIndex !== from)
                                return;
                            settle.to = isNaN(dragFrom) ? snapped(contentX) : dragFrom;
                            settle.restart();
                        }
                        DCommon.DAnim {
                            id: settle
                            target: strip
                            property: "contentX"
                            duration: strip.motion
                        }

                        Timer {
                            id: gestureEnd
                            interval: LauncherMetrics.rowWheelQuietMs
                            onTriggered: strip.gesture = 0
                        }

                        // A horizontal ListView ignores the vertical wheel, and a WheelHandler cannot hand it on at the ends
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.NoButton
                            enabled: strip.interactive || strip.expandedIndex >= 0
                            onWheel: event => {
                                if (strip.expandedIndex >= 0) {
                                    if (event.phase === Qt.ScrollBegin)
                                        strip.gesture = 0;
                                    // A horizontal scroll is mirrored with the strip
                                    const sideways = WheelInput.sidewaysDelta(event, LauncherMetrics.rowCardMinWidth) * (Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y) && strip.effectiveLayoutDirection === Qt.RightToLeft ? -1 : 1);
                                    // Past the first or last card the list scrolls, unless this burst already moved a card
                                    if (!isNaN(strip.gesture) && (sideways > 0 ? strip.selectedCard <= 0 : strip.selectedCard >= strip.cards.length - 1)) {
                                        event.accepted = false;
                                        return;
                                    }
                                    gestureEnd.restart();
                                    strip.gesture += sideways;
                                    if (Math.abs(strip.gesture) >= strip.band) {
                                        strip.step(strip.gesture);
                                        strip.gesture = NaN;
                                    }
                                    return;
                                }
                                // Mostly horizontal (touchpad swipe with jitter): the strip scrolls itself
                                if (Math.abs(event.angleDelta.x) >= Math.abs(event.angleDelta.y)) {
                                    event.accepted = false;
                                    return;
                                }
                                const delta = WheelInput.sidewaysDelta(event, LauncherMetrics.rowCardMinWidth);
                                const x = Math.max(strip.originX, Math.min(strip.originX + strip.contentWidth - strip.width, strip.contentX + (strip.effectiveLayoutDirection === Qt.RightToLeft ? delta : -delta)));
                                event.accepted = x !== strip.contentX;
                                strip.contentX = x;
                            }
                        }

                        // Deferred out of the delegate bindings that change it, once per strip and tick
                        onCardsHeightChanged: Qt.callLater(syncHeight)
                        function syncHeight() {
                            root._setStripHeight(sectionId, cardsHeight + LauncherMetrics.tileGap);
                        }

                        model: ScriptModel {
                            values: strip.cards
                            objectProp: "id"
                        }

                        delegate: Item {
                            id: card
                            required property int index
                            readonly property var cardItem: strip.cards[index] ?? null
                            readonly property int flatIndex: (strip.liveSection?.flatStartIndex ?? 0) + index
                            readonly property bool selected: strip.currentIndex === index
                            readonly property bool expanded: index >= 0 && strip.expandedIndex === index
                            readonly property alias item: cardLoader.item
                            property real cardHeight: cardLoader.item?.implicitHeight ?? 0
                            // A growing card is clipped to the animated row; a shrinking one has to animate with it
                            Behavior on cardHeight {
                                enabled: targetValue < card.cardHeight && !Theme.reduceMotion
                                DCommon.DAnim {}
                            }
                            // A card shorter than the row keeps its own surface height, top-aligned
                            readonly property real surfaceHeight: Math.min(height, Math.max(LauncherMetrics.rowHeight + LauncherMetrics.rowGap, cardHeight + LauncherMetrics.tileGap)) - LauncherMetrics.tileGap
                            // Where the card shows once masked against the keylines, in strip coordinates
                            readonly property real maskX: strip.keyline(x - strip.contentX)
                            readonly property real maskWidth: strip.keyline(x - strip.contentX + width) - maskX

                            width: expanded ? strip.expandedWidth : strip.expandedIndex < 0 ? strip.cardWidth : strip.restWidth
                            height: strip.height
                            Behavior on width {
                                DCommon.DAnim {
                                    duration: strip.motion
                                }
                            }
                            Accessible.role: Accessible.ListItem
                            Accessible.name: cardItem?.name ?? ""
                            // Cards coming and going around the open card move it without resizing it
                            readonly property rect span: Qt.rect(x, 0, strip.width, strip.contentWidth)
                            onSpanChanged: if (selected && !strip.moving)
                                widthChanged()
                            // ApplyRange does not follow a current card widening; kept clear of the fades after the strip relayouts
                            onWidthChanged: if (expanded)
                                Qt.callLater(() => {
                                    strip.forceLayout();
                                    const f = strip.band;
                                    const x = Math.min(card.x - f, Math.max(card.x + card.width + f - strip.width, strip.contentX));
                                    strip.contentX = Math.max(strip.originX, Math.min(strip.originX + strip.contentWidth - strip.width, x));
                                })

                            function activate() {
                                const before = root.controller.expandedItemId;
                                root.controller.selectIndex(flatIndex);
                                // The selection already moved the row's expansion onto this card; executing would toggle it off
                                if (before !== cardItem.id && root.controller.expandedItemId === cardItem.id)
                                    return;
                                root.controller.executeItem(cardItem);
                            }

                            Rectangle {
                                parent: mainListView.contentItem
                                x: card.maskX + LauncherMetrics.rowCardGap / 2
                                y: delegateRoot.y + LauncherMetrics.tileGap / 2
                                width: Math.max(0, card.maskWidth - LauncherMetrics.rowCardGap)
                                height: card.surfaceHeight
                                z: -1
                                visible: delegateRoot.visible && width > 0
                                // Reparented: follows the card's enter/leave transitions by hand
                                opacity: card.opacity
                                scale: card.scale
                                color: Theme.foregroundColor(Theme.cardSurface, Theme.isFloatingWindow(root))
                                border.width: Theme.layerOutlineWidth
                                border.color: Theme.outlineMedium
                                radius: Theme.cornerRadiusXL
                            }

                            Item {
                                x: card.maskX - card.x + strip.contentX + LauncherMetrics.rowCardGap / 2
                                y: LauncherMetrics.tileGap / 2
                                width: Math.max(0, card.maskWidth - LauncherMetrics.rowCardGap)
                                height: card.surfaceHeight
                                clip: true

                                HoverHandler {
                                    onPointChanged: if (root.controller)
                                        root.controller.keyboardNavigationActive = false
                                }

                                StateLayer {
                                    cornerRadius: Theme.cornerRadiusXL
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onClicked: mouse => {
                                        const pos = mapToItem(null, mouse.x, mouse.y);
                                        if (mouse.button === Qt.RightButton)
                                            root.itemRightClicked(card.flatIndex, card.cardItem, pos.x, pos.y);
                                        else
                                            card.activate();
                                    }
                                }

                                Loader {
                                    id: cardLoader
                                    // A masked card keeps the edge facing the row in view
                                    x: card.maskX + card.maskWidth / 2 < strip.width / 2 ? parent.width - width : 0
                                    width: card.width - LauncherMetrics.rowCardGap
                                    height: parent.height
                                    sourceComponent: PluginService.pluginInstances[card.cardItem?.pluginId]?.sectionCard ?? defaultCard
                                    onLoaded: {
                                        for (const [prop, value] of [["launcherItem", () => card.cardItem], ["selected", () => card.selected], ["expanded", () => card.expanded], ["controller", () => root.controller], ["visibleX", () => -cardLoader.x], ["visibleWidth", () => cardLoader.parent.width]]) {
                                            if (prop in item)
                                                item[prop] = Qt.binding(value);
                                        }
                                    }

                                    Component {
                                        id: defaultCard

                                        LauncherRow {
                                            focusPolicy: Qt.NoFocus
                                            keyForwardTargets: root.keyForwardTargets
                                            externalHighlight: true
                                            item: card.cardItem
                                            isSelected: card.selected
                                            topLeftRadius: Theme.cornerRadiusXL
                                            bottomLeftRadius: Theme.cornerRadiusXL
                                            onClicked: card.activate()
                                            onRightClicked: (mouseX, mouseY) => root.itemRightClicked(card.flatIndex, card.cardItem, mouseX, mouseY)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Loader {
                    anchors.fill: parent
                    active: delegateRoot.rowType === "grid_row"
                    visible: active
                    sourceComponent: Row {
                        Repeater {
                            model: delegateRoot.rowData?.items ?? []

                            Item {
                                id: gridCellDelegate
                                required property var modelData
                                required property int index

                                readonly property bool isTile: delegateRoot.rowData?.viewMode === "tile"
                                readonly property bool isBare: delegateRoot.rowData?.viewMode === "icons"
                                readonly property real cellWidth: Math.floor(delegateRoot.width / (delegateRoot.rowData?.cols ?? root.gridColumns))

                                width: cellWidth
                                height: delegateRoot.height

                                Rectangle {
                                    parent: mainListView.contentItem
                                    x: gridCellDelegate.x + LauncherMetrics.tileGap / 2
                                    y: delegateRoot.y + LauncherMetrics.tileGap / 2
                                    width: gridCellDelegate.width - LauncherMetrics.tileGap
                                    height: delegateRoot.height - LauncherMetrics.tileGap
                                    z: -1
                                    visible: delegateRoot.visible && !gridCellDelegate.isBare
                                    color: Theme.foregroundColor(Theme.cardSurface, Theme.isFloatingWindow(root))
                                    border.width: Theme.layerOutlineWidth
                                    border.color: Theme.outlineMedium
                                    radius: Theme.cornerRadiusL
                                }

                                Loader {
                                    width: parent.width - LauncherMetrics.tileGap
                                    height: parent.height - LauncherMetrics.tileGap
                                    anchors.centerIn: parent
                                    sourceComponent: gridCellDelegate.isTile ? tileCellComponent : gridCellComponent

                                    Component {
                                        id: gridCellComponent

                                        LauncherTile {
                                            id: gridTile
                                            externalHighlight: true
                                            bare: gridCellDelegate.isBare
                                            item: gridCellDelegate.modelData?.item ?? null
                                            isSelected: (gridCellDelegate.modelData?.flatIndex ?? -1) === root.controller?.selectedFlatIndex
                                            controller: root.controller
                                            flatIndex: gridCellDelegate.modelData?.flatIndex ?? -1
                                            dragSource: root._liftedIndex >= 0 && gridTile.flatIndex === root._liftedIndex
                                            receiving: root._dropTargetIndex >= 0 && gridTile.flatIndex === root._dropTargetIndex

                                            onDragPressed: (sceneX, sceneY, fromMouse) => root._armDrag(gridTile, sceneX, sceneY, fromMouse)
                                            onDragMoved: (sceneX, sceneY) => root._dragMove(sceneX, sceneY)
                                            onDragReleased: (sceneX, sceneY) => root._dragRelease(sceneX, sceneY)
                                            onDragCanceled: root._resetDrag()

                                            onClicked: {
                                                if (root.controller && gridCellDelegate.modelData?.item) {
                                                    root.controller.executeItem(gridCellDelegate.modelData.item);
                                                }
                                            }

                                            onRightClicked: (mouseX, mouseY) => {
                                                root.itemRightClicked(gridCellDelegate.modelData?.flatIndex ?? -1, gridCellDelegate.modelData?.item ?? null, mouseX, mouseY);
                                            }
                                        }
                                    }

                                    Component {
                                        id: tileCellComponent

                                        TileItem {
                                            id: imageTileItem
                                            externalHighlight: true
                                            item: gridCellDelegate.modelData?.item ?? null
                                            isSelected: (gridCellDelegate.modelData?.flatIndex ?? -1) === root.controller?.selectedFlatIndex
                                            controller: root.controller
                                            flatIndex: gridCellDelegate.modelData?.flatIndex ?? -1
                                            dragSource: root._liftedIndex >= 0 && imageTileItem.flatIndex === root._liftedIndex
                                            receiving: root._dropTargetIndex >= 0 && imageTileItem.flatIndex === root._dropTargetIndex

                                            onDragPressed: (sceneX, sceneY, fromMouse) => root._armDrag(imageTileItem, sceneX, sceneY, fromMouse)
                                            onDragMoved: (sceneX, sceneY) => root._dragMove(sceneX, sceneY)
                                            onDragReleased: (sceneX, sceneY) => root._dragRelease(sceneX, sceneY)
                                            onDragCanceled: root._resetDrag()

                                            onClicked: {
                                                if (root.controller && gridCellDelegate.modelData?.item) {
                                                    root.controller.executeItem(gridCellDelegate.modelData.item);
                                                }
                                            }

                                            onRightClicked: (mouseX, mouseY) => {
                                                root.itemRightClicked(gridCellDelegate.modelData?.flatIndex ?? -1, gridCellDelegate.modelData?.item ?? null, mouseX, mouseY);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Rows that scrolled under the sticky header blur away behind it
    DEdgeFade {
        target: mainListView
        width: parent.width
        height: listClip.anchors.topMargin
    }

    Rectangle {
        id: stickyHeader
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: LauncherMetrics.sectionBand
        z: 101
        color: "transparent"
        visible: !root._bottomSectionHeaderActive && stickyHeaderSection !== null

        readonly property int versionTrigger: root.controller?.viewModeVersion ?? 0

        readonly property var stickyHeaderSection: {
            var scrollY = mainListView.contentY - mainListView.originY;
            if (scrollY <= 0)
                return null;

            var rows = root._visualModel.rows;
            var heights = root._visualModel.heights;
            if (rows.length === 0 || heights.length === 0)
                return null;

            var lo = 0;
            var hi = rows.length - 1;
            while (lo < hi) {
                var mid = (lo + hi + 1) >> 1;
                if (mid < heights.length && heights[mid] <= scrollY)
                    lo = mid;
                else
                    hi = mid - 1;
            }

            for (var i = lo; i >= 0; i--) {
                if (rows[i].type === "header")
                    return rows[i].section;
            }
            return null;
        }

        SectionHeader {
            focusReturnTarget: root.focusReturnTarget
            onRightClicked: (sceneX, sceneY) => root._sectionMenu(stickyHeader.stickyHeaderSection, sceneX, sceneY)
            width: parent.width
            section: stickyHeader.stickyHeaderSection
            controller: root.controller
            viewMode: {
                void (stickyHeader.versionTrigger);
                return root.controller?.getSectionViewMode(stickyHeader.stickyHeaderSection?.id) ?? "list";
            }
            canChangeViewMode: {
                void (stickyHeader.versionTrigger);
                return root.controller?.canChangeSectionViewMode(stickyHeader.stickyHeaderSection?.id) ?? false;
            }
            canCollapse: {
                void (stickyHeader.versionTrigger);
                return root.controller?.canCollapseSection(stickyHeader.stickyHeaderSection?.id) ?? false;
            }
            transientSurfaceTracker: root.transientSurfaceTracker
        }
    }

    SectionHeader {
        id: bottomSectionHeader
        focusReturnTarget: root.focusReturnTarget
        onRightClicked: (sceneX, sceneY) => root._sectionMenu(bottomSectionHeader.section, sceneX, sceneY)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        z: 101
        visible: root._bottomSectionHeaderActive
        section: visible ? root.controller.sections[0] : null
        controller: root.controller
        viewMode: {
            var vt = root.controller?.viewModeVersion ?? 0;
            void (vt);
            return root.controller?.getSectionViewMode(section?.id ?? "") ?? "list";
        }
        canChangeViewMode: {
            var vt = root.controller?.viewModeVersion ?? 0;
            void (vt);
            return root.controller?.canChangeSectionViewMode(section?.id ?? "") ?? false;
        }
        canCollapse: root.controller?.canCollapseSection(section?.id ?? "") ?? false
        popupAbove: true
        transientSurfaceTracker: root.transientSurfaceTracker
    }

    Loader {
        id: folderPopupLoader
        anchors.fill: parent
        z: 102
        active: root._folderPopupShown
        sourceComponent: FolderPopup {
            controller: root.controller
            host: root
            focusReturnTarget: root.focusReturnTarget
            animationsEnabled: root.visible && (root.controller?.active ?? false)
            liftedMemberIndex: root._liftedMemberIndex
            dragActive: root._dragActive
            onDismissed: Qt.callLater(root._hideFolderPopup)
            onMemberRightClicked: (item, sceneX, sceneY) => root.itemRightClicked(-1, item, sceneX, sceneY)
            onMemberDragPressed: (tile, memberIndex, sceneX, sceneY, fromMouse) => root._armDrag(tile, sceneX, sceneY, fromMouse, memberIndex)
            onMemberDragMoved: (sceneX, sceneY) => root._dragMove(sceneX, sceneY)
            onMemberDragReleased: (sceneX, sceneY) => root._dragRelease(sceneX, sceneY)
            onMemberDragCanceled: root._resetDrag()
        }
    }

    Item {
        id: dragLayer
        anchors.fill: parent
        z: 102

        WheelHandler {
            enabled: root._pressActive
            onWheel: root._resetDrag()
        }

        Shortcut {
            sequence: "Escape"
            enabled: root._dragActive
            context: Qt.WindowShortcut
            onActivated: root._resetDrag()
        }

        Loader {
            active: root._dragActive
            x: root._dragPoint.x - root._dragGrab.x
            y: root._dragPoint.y - root._dragGrab.y
            width: root._dragSize.width
            height: root._dragSize.height
            sourceComponent: Item {
                NumberAnimation on scale {
                    from: 1
                    to: LauncherMetrics.dragLiftScale
                    duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveFastSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                }

                Loader {
                    anchors.fill: parent
                    active: Theme.elevationEnabled
                    sourceComponent: ElevationShadow {
                        level: Theme.elevationLevel3
                        targetColor: Theme.chipSurface
                        targetRadius: Theme.cornerRadiusL
                    }
                }

                Loader {
                    anchors.fill: parent
                    sourceComponent: root._dragImageTile ? ghostImageTile : ghostGridTile
                }

                Component {
                    id: ghostGridTile

                    LauncherTile {
                        enabled: false
                        item: root._dragItem
                        color: Theme.foregroundColor(Theme.chipSurface, Theme.isFloatingWindow(root))
                    }
                }

                Component {
                    id: ghostImageTile

                    TileItem {
                        enabled: false
                        item: root._dragItem
                        color: Theme.foregroundColor(Theme.chipSurface, Theme.isFloatingWindow(root))
                    }
                }
            }
        }
    }

    Item {
        anchors.centerIn: parent
        visible: root.showEmptyState && (!root.controller?.sections || root.controller.sections.length === 0) && !root.controller?.isFileSearching
        width: emptyColumn.implicitWidth
        height: emptyColumn.implicitHeight

        Column {
            id: emptyColumn
            spacing: Theme.spacingM

            DIcon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: getEmptyIcon()
                size: LauncherMetrics.gridIconSize
                color: Theme.outlineButton

                function getEmptyIcon() {
                    if (root.controller?.activePluginId)
                        return root.controller.getPluginMetadata(root.controller.activePluginId).icon;
                    var mode = root.controller?.searchMode ?? "all";
                    switch (mode) {
                    case "files":
                        var fileType = root.controller?.fileSearchType ?? "all";
                        switch (fileType) {
                        case "dir":
                            return "folder_open";
                        case "file":
                            return "insert_drive_file";
                        default:
                            return "folder_open";
                        }
                    case "plugins":
                        return "extension";
                    case "apps":
                        return "apps";
                    default:
                        return "search_off";
                    }
                }
            }

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: getEmptyText()
                font.pixelSize: Theme.fontSizeMedium
                color: Theme.onSurfaceVariant
                horizontalAlignment: Text.AlignHCenter

                function getEmptyText() {
                    if (root.controller?.activePluginName)
                        return I18n.tr("No results found");
                    var mode = root.controller?.searchMode ?? "all";
                    var hasQuery = root.controller?.searchQuery?.length > 0;

                    switch (mode) {
                    case "files":
                        if (!DSearchService.dsearchAvailable)
                            return I18n.tr("File search requires %1\nInstall from %2", "launcher file search empty state, %1 is the dsearch binary, %2 is its repository").arg("dsearch").arg("github.com/duxlabs-dev/dux-search");
                        if (!hasQuery)
                            return I18n.tr("Type to search files");
                        if (root.controller.searchQuery.length < 2)
                            return I18n.tr("Type at least 2 characters");
                        var fileType = root.controller?.fileSearchType ?? "all";
                        switch (fileType) {
                        case "dir":
                            return I18n.tr("No folders found");
                        case "file":
                            return I18n.tr("No files found");
                        default:
                            return I18n.tr("No results found");
                        }
                    case "plugins":
                        return hasQuery ? I18n.tr("No plugin results") : I18n.tr("Browse or search plugins");
                    case "apps":
                        return I18n.tr("No apps found");
                    default:
                        return I18n.tr("No results found");
                    }
                }
            }
        }
    }
}
