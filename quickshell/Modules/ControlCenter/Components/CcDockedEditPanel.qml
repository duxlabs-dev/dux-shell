pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Modules.ControlCenter
import qs.Modules.ControlCenter.Widgets
import qs.DCommon.Widgets
import qs.Widgets
import "../utils/catalog.js" as Catalog

Item {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    property var widgets: []
    property var canAdd: widgetId => true
    property var grid: null
    property bool pageMoving: false
    property var prepareDrop: null
    property bool floating: false
    property bool fadeOut: false
    property bool canUndo: false
    property bool fixedHeight: false
    property bool removeTarget: false
    // A placed widget held over the panel morphs from returnRect (panel coordinates) into a chip; a drop lands it in its bubble.
    property string returnWidgetId: ""
    property point returnPoint
    property rect returnRect
    property real returnProgress: returnEntry || landAnimation.running ? 1 : 0
    property real landProgress: 0
    property rect landRect
    // Outlives the hold, so the chip can finish morphing.
    property var returnShown: null
    property CcWidgetBubble returnBubble: null
    property var transientSurfaceTracker: null
    property color surfaceColor: Theme.withAlpha(CcMetrics.dialogColor, 1)
    property real radius: Theme.cornerRadiusXL
    property var categories: categoryDefs.defs
    property bool listShown: true
    property Component detail: null
    property string detailIcon: ""
    property string detailTitle: ""
    property string detailSubtitle: ""
    property bool detailBack: false
    property bool heightModes: true
    property bool clearable: true
    property bool removable: false
    property var menuItems: []

    readonly property CcWidgetCategories categoryDefs: CcWidgetCategories {}
    readonly property bool detailed: detail !== null
    readonly property bool listVisible: listShown && !detailed
    readonly property var detailItem: detailLoader.item
    readonly property bool menuOpen: moreButton.menuOpen
    readonly property var focusTargets: {
        const targets = [backButton, searchField, ...categoryTargets(categoryGroups.count)];
        targets.push(...(detailItem?.focusTargets ?? []));
        targets.push(closeButton, moreButton, removeButton, undoButton, discardButton, finishButton);
        return targets.filter(item => item && item.visible && item.enabled);
    }
    readonly property var addable: widgets.filter(widget => widget.enabled !== false)
    readonly property string query: searchField.text.trim()
    readonly property var matches: Catalog.filterWidgets(addable, query)
    property string dragWidgetId: ""
    property point dragPoint
    readonly property var dragEntry: dragWidgetId === "" ? null : (addable.find(widget => widget.id === dragWidgetId) ?? null)
    readonly property var returnEntry: returnWidgetId === "" ? null : (widgets.find(widget => widget.id === returnWidgetId) ?? null)
    readonly property var ghostEntry: dragEntry ?? returnShown
    readonly property size chipSize: Qt.size(CcMetrics.columnWidth * 2 + CcMetrics.gridGap, CcMetrics.tileHeight)
    readonly property point ghostPoint: dragEntry ? dragPoint : returnPoint
    // A floating popover covers the grid, so it hides while a widget is dragged out of it.
    readonly property bool faded: floating && (fadeOut || dragWidgetId !== "")

    signal dragUpdated(point scenePoint)
    signal addRequested(string widgetId)
    signal undoRequested
    signal removeRequested
    signal resetRequested
    signal clearRequested
    signal heightModeRequested(bool fixed)
    signal finishRequested
    signal cancelRequested
    signal closeRequested
    signal backRequested

    function containsScenePoint(scenePoint) {
        const point = mapFromItem(null, scenePoint.x, scenePoint.y);
        return point.x >= 0 && point.y >= 0 && point.x <= width && point.y <= height;
    }

    function overPanel(scenePoint) {
        return !faded && containsScenePoint(scenePoint);
    }

    function updateDrag(point) {
        dragPoint = point;
        dragUpdated(point);
        if (pageMoving || overPanel(point)) {
            grid?.clearExternal();
            return;
        }
        grid?.hoverNew(dragWidgetId, point);
    }

    function endDrag(widgetId, canceled) {
        if (!canceled) {
            prepareDrop?.();
            updateDrag(dragPoint);
        }
        const dropped = !canceled && !pageMoving && !overPanel(dragPoint) && (grid?.dropNew(widgetId) ?? false);
        if (!dropped)
            grid?.clearExternal();
        dragWidgetId = "";
    }

    function revealBubble(item) {
        const point = item.mapToItem(groups, 0, 0);
        flickable.revealRange(point.y, point.y + item.height);
    }

    function landReturn() {
        if (!CcMetrics.animationsEnabled || !returnEntry)
            return;
        const bubble = returnBubble?.entry.id === returnWidgetId ? returnBubble : null;
        const point = mapFromItem(null, returnPoint.x, returnPoint.y);
        // With its bubble filtered out of the list, the chip closes where it is.
        landRect = bubble ? bubble.mapToItem(root, (bubble.width - bubble.previewWidth) / 2, 0, bubble.previewWidth, bubble.bubbleSize) : Qt.rect(point.x, point.y, 0, 0);
        landAnimation.start();
    }

    function closeMenu() {
        moreButton.closeMenu();
    }

    function focusSearch() {
        searchField.forceActiveFocus();
    }

    function categoryTargets(count) {
        const targets = [];
        for (let i = 0; i < count; i++)
            targets.push(categoryGroups.itemAt(i));
        return targets;
    }

    function focusCategory(index, direction) {
        const card = categoryGroups.itemAt(index + direction);
        if (!card)
            return false;
        card.focusBoundary(direction < 0);
        return true;
    }

    implicitWidth: CcMetrics.dockedPanelWidth
    Accessible.name: floating ? I18n.tr("Add widget") : I18n.tr("Edit mode")

    Component.onCompleted: {
        if (floating)
            searchField.forceActiveFocus();
    }
    Component.onDestruction: grid?.clearExternal()

    onReturnEntryChanged: {
        if (returnEntry)
            returnShown = returnEntry;
    }
    onReturnProgressChanged: {
        if (returnProgress === 0 && !returnEntry)
            returnShown = null;
    }

    Behavior on returnProgress {
        enabled: CcMetrics.animationsEnabled
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
        }
    }

    SequentialAnimation {
        id: landAnimation

        NumberAnimation {
            target: root
            property: "landProgress"
            from: 0
            to: 1
            duration: Theme.expressiveDurations.expressiveSlowEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
        }

        ScriptAction {
            script: {
                root.returnShown = null;
                root.landProgress = 0;
            }
        }
    }

    onVisibleChanged: {
        if (visible)
            return;
        searchField.text = "";
        if (dragWidgetId === "")
            return;
        grid?.clearExternal();
        dragWidgetId = "";
    }

    Item {
        anchors.fill: parent
        opacity: root.faded ? 0 : 1
        // Kept enabled while faded: disabling it would cancel the bubble's own drag.

        Behavior on opacity {
            enabled: CcMetrics.animationsEnabled
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        ElevationShadow {
            anchors.fill: parent
            z: -1
            level: Theme.elevationLevel2
            targetRadius: root.radius
            targetColor: "transparent"
            shadowEnabled: root.floating && Theme.elevationEnabled
            visible: shadowEnabled
        }

        Rectangle {
            anchors.fill: parent
            radius: root.radius
            color: root.surfaceColor
            border.width: root.removeTarget || root.returnEntry ? Theme.outlineWidthFocused : 0
            border.color: root.removeTarget ? Theme.error : Theme.primary
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: CcMetrics.sheetPadding
            spacing: Theme.spacingM

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.spacingS

                DActionButton {
                    id: backButton

                    Layout.alignment: Qt.AlignTop
                    visible: root.detailed && root.detailBack
                    buttonSize: Theme.iconButtonSize
                    iconName: I18n.isRtl ? "arrow_forward" : "arrow_back"
                    iconSize: CcMetrics.iconBoxIconSize
                    iconColor: Theme.onSurface
                    Accessible.name: I18n.tr("Back", "button to return to the widget list")
                    onClicked: root.backRequested()
                }

                DIcon {
                    Layout.alignment: Qt.AlignTop
                    visible: root.detailed && root.detailIcon !== ""
                    name: root.detailIcon
                    size: Theme.iconSizeMedium
                    color: Theme.onSurfaceVariant
                }

                Column {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop

                    StyledText {
                        width: parent.width
                        text: root.detailed ? root.detailTitle : root.floating ? I18n.tr("Add widget") : I18n.tr("Edit mode")
                        font.pixelSize: Theme.fontSizeLarge
                        font.weight: Theme.fontWeightMedium
                        color: Theme.surfaceText
                        elide: Text.ElideRight
                    }

                    StyledText {
                        width: parent.width
                        visible: !root.detailed || root.detailSubtitle !== ""
                        text: root.detailed ? root.detailSubtitle : root.floating ? I18n.tr("Click to add, or drag into place") : I18n.tr("Drag widgets in, or click one to add it")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        elide: Text.ElideRight
                    }
                }

                DActionButton {
                    id: closeButton

                    Layout.alignment: Qt.AlignTop
                    visible: root.floating
                    buttonSize: Theme.iconButtonSize
                    iconName: "close"
                    iconSize: CcMetrics.iconBoxIconSize
                    iconColor: Theme.onSurface
                    Accessible.name: I18n.tr("Close")
                    onClicked: root.closeRequested()
                }
            }

            DSearchField {
                id: searchField

                Layout.fillWidth: true
                visible: root.listVisible
                placeholderText: I18n.tr("Search widgets...")
                onAccepted: {
                    const first = root.matches.find(widget => !widget.added);
                    if (first)
                        root.addRequested(first.id);
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                DFlickable {
                    id: flickable

                    anchors.fill: parent
                    visible: root.listVisible && root.matches.length > 0
                    // A fade would cover the labels of the last visible row.
                    fadeEdges: false
                    contentWidth: width
                    contentHeight: groups.height
                    clip: contentHeight > height
                    interactive: contentHeight > height

                    Column {
                        id: groups

                        width: flickable.width
                        spacing: Theme.groupedListGap

                        Repeater {
                            id: categoryGroups

                            model: Catalog.shownCategories(root.categories, root.matches)

                            Rectangle {
                                id: groupCard

                                required property var modelData
                                required property int index
                                readonly property var entries: root.matches.filter(widget => Catalog.categoryOf(widget) === modelData.id)

                                function requestFocus(backwards) {
                                    focusBoundary(backwards);
                                }

                                function focusBoundary(last) {
                                    bubbles.focusEntry(last ? entries.length - 1 : 0);
                                }

                                Keys.onLeftPressed: event => event.accepted = root.focusCategory(index, I18n.isRtl ? 1 : -1)
                                Keys.onRightPressed: event => event.accepted = root.focusCategory(index, I18n.isRtl ? -1 : 1)
                                Keys.onUpPressed: event => event.accepted = root.focusCategory(index, -1)
                                Keys.onDownPressed: event => event.accepted = root.focusCategory(index, 1)

                                width: groups.width
                                height: groupContent.implicitHeight + Theme.spacingM * 2
                                topLeftRadius: index === 0 ? Theme.groupedListOuterRadius : Theme.groupedListInnerRadius
                                topRightRadius: topLeftRadius
                                bottomLeftRadius: index === categoryGroups.count - 1 ? Theme.groupedListOuterRadius : Theme.groupedListInnerRadius
                                bottomRightRadius: bottomLeftRadius
                                color: Theme.foregroundColor(Theme.cardSurface)

                                Column {
                                    id: groupContent

                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.margins: Theme.spacingM
                                    spacing: Theme.spacingS

                                    Row {
                                        width: parent.width
                                        spacing: Theme.spacingS

                                        DIcon {
                                            name: groupCard.modelData.icon
                                            size: Theme.iconSizeMedium
                                            color: Theme.onSurfaceVariant
                                        }

                                        StyledText {
                                            width: parent.width - Theme.iconSizeMedium - Theme.spacingS
                                            text: groupCard.modelData.title
                                            font.pixelSize: Theme.fontSizeMedium
                                            font.weight: Theme.fontWeightBold
                                            color: Theme.surfaceText
                                            elide: Text.ElideRight
                                        }
                                    }

                                    CcWidgetBubbleGrid {
                                        id: bubbles

                                        width: parent.width
                                        entries: groupCard.entries
                                        bubbleSize: CcMetrics.dockedBubbleSize
                                        columns: Math.max(1, Math.min(CcMetrics.dockedPanelColumns, Math.floor((width + columnSpacing) / (bubbleSize + columnSpacing))))
                                        columnSpacing: CcMetrics.gridGap
                                        rowSpacing: Theme.spacingM
                                        wrapLabels: true
                                        fillPreviews: true
                                        draggable: true
                                        canAdd: root.canAdd
                                        returningId: root.returnWidgetId
                                        fallbackFocus: searchField
                                        onChosen: widgetId => root.addRequested(widgetId)
                                        onItemFocused: item => root.revealBubble(item)
                                        onItemReturning: item => {
                                            root.revealBubble(item);
                                            root.returnBubble = item as CcWidgetBubble;
                                        }
                                        onDragStarted: (widgetId, scenePoint) => {
                                            root.dragWidgetId = widgetId;
                                            root.updateDrag(scenePoint);
                                        }
                                        onDragMoved: (widgetId, scenePoint) => root.updateDrag(scenePoint)
                                        onDragEnded: (widgetId, canceled) => root.endDrag(widgetId, canceled)
                                    }
                                }
                            }
                        }
                    }
                }

                DFlickable {
                    id: detailFlickable

                    anchors.fill: parent
                    visible: root.detailed
                    contentWidth: width
                    contentHeight: detailLoader.height
                    clip: contentHeight > height
                    interactive: contentHeight > height

                    Loader {
                        id: detailLoader

                        width: detailFlickable.width
                        active: root.detailed
                        sourceComponent: root.detail
                    }
                }

                CcEmptyState {
                    anchors.top: parent.top
                    visible: root.listVisible && root.matches.length === 0
                    iconName: "search_off"
                    title: root.query.length > 0 ? I18n.tr("No widgets match your search") : I18n.tr("No widgets available")
                }
            }

            Item {
                Layout.fillWidth: true
                implicitHeight: Theme.iconButtonSize
                visible: !root.floating

                CcEditMenuButton {
                    id: moreButton

                    anchors.left: parent.left
                    undoInMenu: false
                    heightModes: root.heightModes
                    clearable: root.clearable
                    extraItems: root.menuItems
                    fixedHeight: root.fixedHeight
                    transientSurfaceTracker: root.transientSurfaceTracker
                    onResetRequested: root.resetRequested()
                    onClearRequested: root.clearRequested()
                    onHeightModeRequested: fixed => root.heightModeRequested(fixed)
                }

                Row {
                    anchors.right: parent.right
                    spacing: Theme.spacingS

                    DActionButton {
                        id: removeButton

                        buttonSize: Theme.iconButtonSize
                        iconName: "delete"
                        iconSize: CcMetrics.iconBoxIconSize
                        iconColor: Theme.error
                        backgroundColor: CcMetrics.tileInactiveColor
                        visible: root.detailed && root.removable
                        Accessible.name: I18n.tr("Remove", "verb, button that removes an item from a list")
                        onClicked: root.removeRequested()
                    }

                    DActionButton {
                        id: undoButton

                        buttonSize: Theme.iconButtonSize
                        iconName: "undo"
                        iconSize: CcMetrics.iconBoxIconSize
                        iconColor: Theme.onSurface
                        backgroundColor: CcMetrics.tileInactiveColor
                        enabled: root.canUndo
                        Accessible.name: I18n.tr("Undo")
                        onClicked: root.undoRequested()
                    }

                    DActionButton {
                        id: discardButton

                        buttonSize: Theme.iconButtonSize
                        iconName: "close"
                        iconSize: CcMetrics.iconBoxIconSize
                        iconColor: Theme.onSurface
                        backgroundColor: CcMetrics.tileInactiveColor
                        Accessible.name: I18n.tr("Discard")
                        onClicked: root.cancelRequested()
                    }

                    DButton {
                        id: finishButton

                        buttonHeight: Theme.iconButtonSize
                        iconName: "check"
                        text: I18n.tr("Finish")
                        onClicked: root.finishRequested()
                    }
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: root.radius
            color: Theme.withAlpha(Theme.errorContainer, CcMetrics.removeOverlayOpacity)
            opacity: root.removeTarget ? 1 : 0
            visible: opacity > 0

            Behavior on opacity {
                enabled: CcMetrics.animationsEnabled
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveFastEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                }
            }

            DIcon {
                anchors.centerIn: parent
                name: "delete"
                size: Theme.iconSizeLarge
                filled: true
                color: Theme.error
                Accessible.role: Accessible.Graphic
                Accessible.name: I18n.tr("Remove")
            }
        }
    }

    Loader {
        id: ghost

        readonly property point local: root.mapFromItem(null, root.ghostPoint.x, root.ghostPoint.y)

        active: root.ghostEntry !== null
        z: CcMetrics.overlayZ
        sourceComponent: Rectangle {
            id: pill

            // Takes the size it will land at where the grid gives one; otherwise it stays a chip.
            readonly property size chipSize: (root.dragEntry ? root.grid?.externalGhostSize?.(root.dragWidgetId) : null) ?? root.chipSize
            readonly property rect chip: Qt.rect(ghost.local.x - chipSize.width / 2, ghost.local.y - chipSize.height / 2, chipSize.width, chipSize.height)
            readonly property real enter: root.dragEntry ? 1 : root.returnProgress
            readonly property real land: root.dragEntry ? 0 : root.landProgress
            readonly property rect shape: {
                if (root.dragEntry)
                    return chip;
                const from = root.returnRect;
                const to = root.landRect;
                const mix = (a, mid, b) => (a + (mid - a) * enter) * (1 - land) + b * land;
                return Qt.rect(mix(from.x, chip.x, to.x), mix(from.y, chip.y, to.y), mix(from.width, chip.width, to.width), mix(from.height, chip.height, to.height));
            }

            x: shape.x
            y: shape.y
            width: Math.max(0, shape.width)
            height: Math.max(0, shape.height)
            radius: Math.min(CcMetrics.pillRadius(width, height), Theme.cornerRadiusXL + (CcMetrics.pillRadius(chip.width, chip.height) - Theme.cornerRadiusXL) * Math.max(0, enter))
            opacity: Math.max(0, Math.min(1, enter)) * (1 - land)
            clip: land > 0
            color: Theme.primaryContainer

            Row {
                anchors.centerIn: parent
                spacing: Theme.spacingS

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: root.ghostEntry?.icon ?? ""
                    filled: true
                    size: Theme.iconSize
                    color: Theme.onPrimaryContainer
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, pill.width - Theme.spacingM * 2 - Theme.iconSize - Theme.spacingS)
                    text: root.ghostEntry?.text ?? ""
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.onPrimaryContainer
                    elide: Text.ElideRight
                }
            }
        }
    }
}
