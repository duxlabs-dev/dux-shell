pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.ControlCenter
import qs.Modules.ControlCenter.Widgets
import qs.Modules.DDash.Overview

DPopout {
    id: root

    layerNamespace: "dms:dash"
    contentHandlesKeys: true
    closesWithSource: false
    resizeMotion: true
    resizing: contentLoader.item?.panelResizing ?? false
    inputMargin: editGutter * 2
    hoverDismissSuspended: editMode
    leftOverflow: dock.leftOverflow
    rightOverflow: dock.rightOverflow
    sideTopOverflow: dock.sideTopOverflow
    sideBottomOverflow: dock.sideBottomOverflow
    sideBlurItem: contentLoader.item?.dockedBlurItem ?? null
    sideBlurRadius: surfaceRadius

    property bool dashVisible: false
    property var triggerScreen: null
    property string currentTabId: DashRegistry.defaultTabId
    property string detailTabId: ""
    property bool editMode: false
    readonly property DashEditSession editSession: DashEditSession {
        active: root.editMode
        pageId: root.activeTabId
        dockGap: dock.gap
        panel: dock.fits || (dock.popover && root.popupHeight - (root.contentLoader.item?.horizontalChromeHeight ?? 0) >= CcMetrics.widgetPopoverMinHeight + CcMetrics.sheetPadding * 2)
    }
    readonly property bool docked: dock.fits
    readonly property bool usesPopover: editSession.panel && !docked
    onUsesPopoverChanged: {
        if (!usesPopover)
            editSession.popoverRequested = false;
    }
    readonly property bool popoverShown: usesPopover && (editSession.popoverRequested || editSession.selection !== null)
    readonly property real surfaceRadius: Math.max(surfaceCornerRadii.x, surfaceCornerRadii.y, surfaceCornerRadii.z, surfaceCornerRadii.w)
    // Clears the panel chrome's resize grips, which reach past the body edge.
    readonly property real dockChromeReach: PopoutMetrics.editOverflow + Theme.spacingS

    DockedEditLayout {
        id: dock
        popout: root
        editMode: root.editMode
        wanted: SettingsData.controlCenterEditLayout === "docked"
        panelWidth: CcMetrics.dockedPanelWidth
        panelGap: Math.max(CcMetrics.dockedPanelGap, root.dockChromeReach)
        connectedPanelGap: Math.max(CcMetrics.dockedPanelConnectedGap, root.dockChromeReach)
        minHeight: CcMetrics.dockedPanelMinHeight
        minBodyHeight: DashMetrics.tabMinHeight + DashMetrics.contentPadding * 2 + (root.verticalNavigation ? 0 : Theme.navigationHeight + DashMetrics.contentGap)
        availableHeight: root.maxBodyHeight
        baseCap: DashMetrics.columnCapFor(root.screen ? root.screen.width - root.navigationWidth : undefined, SettingsData.showWeekNumber)
        pickColumns: DashMetrics.panelColumnsFor(root.activeTabId)
        keepColumns: DashMetrics.panelColumnsFor(root.activeTabId)
        widthFor: columns => root.panelWidthFor(columns)
    }
    property string overviewFocusId: CacheData.dashFocusCardId || "calendar"

    onEditModeChanged: {
        if (!editMode)
            contentLoader.item?.panelResizer.cancel();
        if (!shouldBeVisible)
            return;
        Qt.callLater(() => contentLoader.item?.focusInitial());
    }

    readonly property string activeTabId: detailTabId !== "" ? detailTabId : currentTabId
    readonly property var detailEntry: detailTabId !== "" ? DashRegistry.entry(detailTabId) : null
    readonly property var orderedTabIds: DashRegistry.visibleTabIds
    readonly property var navigationIds: DashRegistry.navigationIds
    readonly property int currentTabIndex: navigationIds.indexOf(currentTabId)
    readonly property bool showTabs: navigationIds.length > 1 && currentTabIndex >= 0 && detailTabId === ""
    readonly property bool canReturn: detailTabId !== "" && currentTabIndex >= 0
    readonly property bool showHeader: detailTabId === "" || editMode
    readonly property int navigationEdge: {
        switch (SettingsData.dashTabPosition) {
        case "left":
            return SettingsData.Left;
        case "right":
            return SettingsData.Right;
        case "bottom":
            return SettingsData.Bottom;
        case "center":
            return SettingsData.Top;
        }
        switch (effectiveBarPosition % 4) {
        case SettingsData.Left:
            return SettingsData.Right;
        case SettingsData.Right:
            return SettingsData.Left;
        default:
            return effectiveBarPosition % 4;
        }
    }
    readonly property bool verticalNavigation: showTabs && (navigationEdge === SettingsData.Left || navigationEdge === SettingsData.Right)
    readonly property real navigationWidth: verticalNavigation ? Theme.navigationRailWidth + DashMetrics.contentGap : 0

    readonly property int columnCap: dock.cap
    readonly property real editGutter: editMode ? PopoutMetrics.editOverflow : 0

    popupWidth: panelWidthFor(DashMetrics.panelColumnsFor(activeTabId))
    minimumSurfaceWidth: editMode ? panelWidthFor(columnCap) : 0
    popupHeight: contentLoader.item?.implicitHeight ?? (DashMetrics.tabDefaultHeight + Theme.navigationHeight + DashMetrics.contentGap + DashMetrics.contentPadding * 2)
    triggerWidth: DashMetrics.triggerWidth
    screen: triggerScreen

    property bool __focusArmed: false

    function panelWidthFor(columns) {
        return DashMetrics.widthFor(SettingsData.showWeekNumber, screen ? screen.width - navigationWidth : undefined, columns) + navigationWidth;
    }

    function requestTab(tab) {
        const id = DashRegistry.resolveId(tab);
        if (DashRegistry.isSelectable(id)) {
            detailTabId = "";
            currentTabId = id;
            return;
        }
        if (DashRegistry.hasTab(id)) {
            detailTabId = id;
            return;
        }
        detailTabId = "";
        currentTabId = DashRegistry.defaultTabId;
    }

    function runAction(id) {
        if (id !== "settings")
            return;
        dashVisible = false;
        instantClose();
        PopoutService.focusOrToggleSettings();
    }

    function closeDetail() {
        if (!canReturn) {
            dashVisible = false;
            return;
        }
        detailTabId = "";
    }

    function cycleTab(dir) {
        const ids = orderedTabIds;
        if (ids.length === 0)
            return;
        const pos = ids.indexOf(currentTabId);
        const next = pos < 0 ? (dir > 0 ? 0 : ids.length - 1) : (pos + dir + ids.length) % ids.length;
        detailTabId = "";
        currentTabId = ids[next];
    }

    function focusContent(backwards) {
        contentLoader.item?.focusNavigation(backwards);
    }

    // With the panel, edit mode spans pages; the session's undo and Discard cover all of them.
    onActiveTabIdChanged: {
        if (editSession.panel)
            contentLoader.item?.panelResizer.cancel();
        else
            editMode = false;
        contentLoader.item?.dismissOptions();
        contentLoader.item?.resetScroll();
        if (shouldBeVisible && !contentLoader.item?.navigationFocused)
            contentLoader.item?.focusInitial();
    }

    readonly property string registryVisibleTabIds: DashRegistry.visibleTabIds.join("\n")
    readonly property string registryTabIds: DashRegistry.tabIds.join("\n")

    onRegistryVisibleTabIdsChanged: {
        if (!DashRegistry.isSelectable(currentTabId))
            currentTabId = DashRegistry.defaultTabId;
    }

    onRegistryTabIdsChanged: {
        if (detailTabId !== "" && !DashRegistry.hasTab(detailTabId))
            detailTabId = "";
    }

    function __tryFocusOnce() {
        if (!__focusArmed)
            return;
        const win = root.contentWindow;
        if (!win || !win.visible)
            return;
        const content = contentLoader.item;
        if (!content)
            return;
        if (win.requestActivate)
            win.requestActivate();
        content.focusInitial();
        if (content.activeFocus)
            __focusArmed = false;
    }

    onDashVisibleChanged: {
        if (dashVisible) {
            __focusArmed = true;
            presentWhenReady();
            return;
        }
        __focusArmed = false;
        editMode = false;
        contentLoader.item?.dismissOptions();
        if (openDeadline.running) {
            openDeadline.stop();
            clearPrimedContent();
        }
        close();
        if (CacheData.dashFocusCardId !== overviewFocusId)
            CacheData.set("dashFocusCardId", overviewFocusId);
    }

    // Plugins close the dash through dashHost, and dashVisible has to follow.
    function close() {
        if (dashVisible) {
            dashVisible = false;
            return;
        }
        _close(false);
    }

    onPopoutClosed: {
        editMode = false;
        detailTabId = "";
    }

    function presentWhenReady() {
        primeContent();
        openDeadline.restart();
        Qt.callLater(presentIfReady);
    }

    function presentIfReady() {
        if (!openDeadline.running || !contentLoader.item?.ready)
            return;
        presentNow();
    }

    function presentNow() {
        openDeadline.stop();
        if (!dashVisible || shouldBeVisible)
            return;
        open();
        __tryFocusOnce();
    }

    Timer {
        id: openDeadline
        interval: DashMetrics.openReadyDeadline
        onTriggered: root.presentNow()
    }

    Connections {
        target: root.contentLoader.item ?? null
        ignoreUnknownSignals: true

        function onReadyChanged() {
            Qt.callLater(root.presentIfReady);
        }
    }

    Connections {
        target: contentLoader

        function onLoaded() {
            if (root.__focusArmed)
                root.__tryFocusOnce();
        }
    }

    Connections {
        target: root.contentWindow ? root.contentWindow : null
        enabled: !!root.contentWindow

        function onVisibleChanged() {
            if (root.__focusArmed)
                root.__tryFocusOnce();
        }
    }

    onBackgroundClicked: dashVisible = false

    content: Component {
        FocusScope {
            id: mainContainer

            LayoutMirroring.enabled: I18n.isRtl
            LayoutMirroring.childrenInherit: true

            implicitWidth: root.popupWidth
            implicitHeight: horizontalChromeHeight + pages.implicitHeight + DashMetrics.contentPadding * 2
            readonly property real horizontalChromeHeight: root.verticalNavigation || !root.showHeader ? 0 : (root.showTabs ? tabBar.implicitHeight : Theme.minimumTouchTargetSize) + DashMetrics.contentGap
            readonly property bool ready: pages.ready
            readonly property bool navigationFocused: tabBar.activeFocus
            readonly property bool optionsShown: tabOptions.item?.shown ?? false
            readonly property bool actionsMenuOpen: pageActions.item?.menuOpen ?? false
            readonly property var actionFocusTargets: pageActions.item?.focusTargets ?? []
            readonly property DashPageActions actions: pageActions.item as DashPageActions
            readonly property DashEditPanel editPanel: editPanelLoader.item as DashEditPanel
            readonly property Item dockedBlurItem: root.docked && editPanel ? editPanelLoader : null
            focus: true

            readonly property bool panelResizing: panelResizer.resizing
            readonly property bool cardResizing: pages.currentItem?.cardResizing ?? false
            property int cardResizeColumns: 0
            property int cardResizeRows: 0
            readonly property bool panelShifted: cardResizing && (panelColumns !== cardResizeColumns || panelRows !== cardResizeRows)
            onCardResizingChanged: {
                if (!cardResizing)
                    return;
                cardResizeColumns = panelColumns;
                cardResizeRows = panelRows;
            }
            readonly property int panelColumns: DashMetrics.panelColumnsFor(root.activeTabId)
            readonly property int contentRows: DashMetrics.rowsForHeight(pages.currentHostImplicitHeight)
            readonly property int panelRows: Math.max(DashMetrics.panelFloorRowsFor(root.activeTabId), contentRows)
            readonly property bool panelAtDefault: panelColumns === DashMetrics.defaultGridColumns && panelRows === DashMetrics.defaultPanelRows(root.activeTabId, contentRows)
            readonly property DPanelResizer panelResizer: DPanelResizer {
                popout: root
                stepWidth: DashMetrics.preferredColumnWidth + DashMetrics.gridGap
                widthFor: columns => root.panelWidthFor(columns)
                currentStep: () => mainContainer.panelColumns
                currentRows: () => mainContainer.panelRows
                minStep: Math.max(DashMetrics.minimumGridColumns, pages.currentItem?.usedColumns ?? 0)
                maxStep: root.columnCap
                rowUnit: DashMetrics.gridRowUnit + DashMetrics.gridGap
                minRows: mainContainer.contentRows
                maxRows: Math.min(pages.rowBudget, DashMetrics.maximumGridRows)
                onPreview: (columns, rows) => DashMetrics.panelPreview = {
                        "id": root.activeTabId,
                        "columns": columns,
                        "rows": rows
                    }
                onCommitted: (columns, rows, columnsChanged, rowsChanged) => {
                    const values = {};
                    if (columnsChanged)
                        values.panelColumns = columns;
                    if (rowsChanged)
                        values.panelRows = DashMetrics.panelRowsToStore(root.activeTabId, rows, mainContainer.contentRows);
                    DashRegistry.setOptions(root.activeTabId, values);
                    DashMetrics.panelPreview = null;
                }
                onCanceled: DashMetrics.panelPreview = null
            }

            function focusNavigation(backwards) {
                keyboard.focusHeader(backwards);
            }

            function focusInitial() {
                if (root.activeTabId === "") {
                    emptyContent.item?.focusTarget.forceActiveFocus(Qt.OtherFocusReason);
                    return;
                }
                for (const target of [tabBar, pageTitle.focusTarget])
                    target.focus = false;
                pageActions.item?.clearFocus();
                if (pages.currentHost)
                    pages.currentHost.focus = false;
                mainContainer.forceActiveFocus(Qt.OtherFocusReason);
                if (!root.editMode)
                    pages.currentItem?.restoreFocus?.();
            }

            function resetScroll() {
                pages.contentY = 0;
            }

            function revealFocusedItem() {
                const item = mainContainer.windowFocusItem;
                if (!item)
                    return;
                let ancestor = item;
                while (ancestor && ancestor !== pages.contentItem)
                    ancestor = ancestor.parent;
                if (!ancestor)
                    return;
                const point = item.mapToItem(pages.contentItem, 0, 0);
                pages.revealRange(point.y, point.y + item.height);
            }

            readonly property Item windowFocusItem: Window.activeFocusItem
            onWindowFocusItemChanged: revealFocusedItem()

            function presentOptions() {
                if (root.usesPopover) {
                    root.editSession.presentPageOptions(root.activeTabId, !!pages.currentItem?.editGrid);
                    return;
                }
                tabOptions.active = true;
                tabOptions.item.presentFor(root.activeTabId);
            }

            function dismissOptions() {
                root.editSession.popoverRequested = false;
                tabOptions.item?.dismiss();
                pageActions.item?.closeMenu();
            }

            function releaseSheet(loader) {
                Qt.callLater(() => {
                    if (loader.item && !loader.item.shown)
                        loader.active = false;
                });
            }

            Component.onCompleted: {
                if (root.shouldBeVisible)
                    focusInitial();
            }

            readonly property bool rootShouldBeVisible: root.shouldBeVisible

            onRootShouldBeVisibleChanged: {
                if (!rootShouldBeVisible)
                    return;
                focusInitial();
            }

            Keys.onPressed: event => event.accepted = keyboard.handleKeyEvent(event)

            DashKeyboard {
                id: keyboard

                active: root.shouldBeVisible
                editable: root.activeTabId !== ""
                editMode: root.editMode
                optionsShown: mainContainer.optionsShown
                menuOpen: mainContainer.actionsMenuOpen
                panelResizing: mainContainer.panelResizing
                canUndo: root.editSession.canUndo
                tabItem: pages.currentItem
                contentScope: pages.currentHost
                contentTarget: pages.focusTarget
                headerTargets: root.editMode && !root.docked ? mainContainer.actionFocusTargets : [tabBar, pageTitle.focusTarget]
                panelTargets: mainContainer.editPanel?.focusTargets ?? []
                panelDetailShown: (mainContainer.editPanel?.menuOpen ?? false) || root.popoverShown || (mainContainer.editPanel?.canGoBack ?? false)
                onPanelBackRequested: {
                    if (mainContainer.editPanel?.menuOpen)
                        mainContainer.editPanel.closeMenu();
                    else if (root.popoverShown)
                        root.editSession.closePopover();
                    else
                        mainContainer.editPanel?.back();
                }
                tabsShown: root.showTabs
                headerEdge: root.verticalNavigation ? (root.navigationEdge === SettingsData.Right ? "right" : "left") : (root.navigationEdge === SettingsData.Bottom ? "down" : "up")
                onTabCycleRequested: direction => {
                    root.cycleTab(direction);
                    if (!mainContainer.navigationFocused)
                        mainContainer.focusInitial();
                }
                onEditModeRequested: on => root.editMode = on
                onDiscardRequested: (pageActions.item as DashPageActions)?.discard()
                onUndoRequested: root.editSession.undo()
                onLeaveRequested: mainContainer.focusInitial()
                onOptionsDismissRequested: tabOptions.item?.dismiss()
                onCloseRequested: {
                    if (root.detailTabId !== "")
                        root.closeDetail();
                    else
                        root.dashVisible = false;
                }
            }

            Loader {
                id: tabOptions
                anchors.fill: parent
                z: DashMetrics.overlayZ
                active: false

                sourceComponent: DashOptionsSheet {
                    backdrop: contentColumn
                    tabScope: true
                    onDismissed: {
                        mainContainer.focusInitial();
                        mainContainer.releaseSheet(tabOptions);
                    }
                }
            }

            Loader {
                id: panelChrome

                anchors.fill: parent
                anchors.margins: -((panelChrome.item?.contentInset ?? 0) + Theme.spacingS)
                z: 2
                active: root.editMode

                sourceComponent: DGridEditChrome {
                    edgeResize: mainContainer.panelResizing || mainContainer.panelResizer.sideMovable(-1, mainContainer.panelColumns)
                    cornerResize: mainContainer.panelResizing || mainContainer.panelResizer.sideMovable(1, mainContainer.panelColumns)
                    removable: false
                    cornerRadius: Theme.windowRadius + Theme.spacingS
                    handleOverhang: contentInset
                    buttonSize: PopoutMetrics.chromeButtonSize
                    iconSize: PopoutMetrics.chromeIconSize
                    resizing: mainContainer.panelResizing || mainContainer.panelShifted
                    atDefault: mainContainer.panelAtDefault
                    sizeText: mainContainer.panelColumns + "×" + mainContainer.panelRows
                    onResizeStarted: (px, py, signX) => mainContainer.panelResizer.begin(px, py, signX)
                    onResizeMoved: (px, py) => mainContainer.panelResizer.move(px, py)
                    onResizeEnded: mainContainer.panelResizer.end()
                    onResizeCanceled: mainContainer.panelResizer.cancel()
                }
            }

            Loader {
                id: editPanelLoader

                readonly property real barInset: dock.inset
                readonly property bool insetTop: barInset > 0 && root.effectiveBarPosition === SettingsData.Position.Top
                // The popover sits below the edit bar (or beside the rail) so its controls stay reachable.
                readonly property real headerTop: root.navigationEdge === SettingsData.Bottom ? 0 : mainContainer.horizontalChromeHeight
                readonly property real popoverLeft: CcMetrics.sheetPadding + (root.verticalNavigation && root.navigationEdge === SettingsData.Left ? root.navigationWidth : 0)
                readonly property real popoverRight: mainContainer.width - CcMetrics.sheetPadding - (root.verticalNavigation && root.navigationEdge === SettingsData.Right ? root.navigationWidth : 0)
                readonly property real popoverWidth: Math.min(CcMetrics.dockedPanelWidth, popoverRight - popoverLeft)

                x: {
                    if (!root.docked)
                        return I18n.isRtl ? popoverRight - width : popoverLeft;
                    return dock.side === "left" ? -(width + dock.gap) : mainContainer.width + dock.gap;
                }
                y: {
                    if (!root.docked)
                        return CcMetrics.sheetPadding + headerTop;
                    if (dock.dockAbove)
                        return mainContainer.height - (insetTop ? 0 : barInset) - height;
                    return insetTop ? barInset : 0;
                }
                width: root.docked ? CcMetrics.dockedPanelWidth : popoverWidth
                height: root.docked ? Math.max(mainContainer.height - barInset, CcMetrics.dockedPanelMinHeight) : mainContainer.height - CcMetrics.sheetPadding * 2 - mainContainer.horizontalChromeHeight
                z: CcMetrics.overlayZ
                active: root.editMode && (root.docked || root.popoverShown)

                sourceComponent: DashEditPanel {
                    session: root.editSession
                    tabItem: pages.currentItem
                    entryId: root.activeTabId
                    pageActions: mainContainer.actions
                    floating: !root.docked
                    fadeOut: pages.currentItem?.cardInteracting ?? false
                    // Opaque where blur can't reach.
                    surfaceColor: {
                        const base = root.docked ? root.surfaceColor : Theme.foregroundColor(Theme.cardSurface);
                        return root.docked && root.surfaceBlurred ? base : Theme.withAlpha(base, 1);
                    }
                    radius: root.docked ? root.surfaceRadius : Theme.cornerRadiusL
                    transientSurfaceTracker: root.transientSurfaceTracker
                    onCloseRequested: root.editSession.closePopover()
                    onDiscardRequested: mainContainer.actions?.discard()
                    onFinishRequested: root.editMode = false
                }
            }

            Item {
                id: contentClip

                anchors.fill: parent
                clip: mainContainer.width < Theme.px(mainContainer.implicitWidth, root.dpr) || mainContainer.height < Theme.px(mainContainer.implicitHeight, root.dpr)

                Item {
                    id: contentColumn

                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.topMargin: DashMetrics.contentPadding
                    anchors.leftMargin: DashMetrics.contentPadding
                    anchors.bottomMargin: DashMetrics.contentPadding
                    width: root.popupWidth - DashMetrics.contentPadding * 2
                    LayoutMirroring.enabled: false
                    LayoutMirroring.childrenInherit: true

                    Item {
                        id: headerRow
                        visible: root.showHeader
                        enabled: !mainContainer.optionsShown && !mainContainer.actionsMenuOpen

                        x: root.verticalNavigation && root.navigationEdge === SettingsData.Right ? parent.width - width : 0
                        y: !root.verticalNavigation && root.navigationEdge === SettingsData.Bottom ? parent.height - height : 0
                        width: root.verticalNavigation ? Theme.navigationRailWidth : parent.width
                        height: root.verticalNavigation ? parent.height : mainContainer.horizontalChromeHeight - DashMetrics.contentGap

                        DNavigationBar {
                            id: tabBar

                            width: parent.width
                            height: parent.height
                            editable: !root.editMode
                            evenlySpaced: SettingsData.dashTabsEvenlySpaced
                            onEditRequested: root.editMode = true
                            visible: root.showTabs && (!root.editMode || root.docked)
                            orientation: root.verticalNavigation ? Qt.Vertical : Qt.Horizontal
                            currentIndex: root.currentTabIndex
                            // Docked editing leaves Tab to DashKeyboard, which walks into the panel.
                            nextFocusTarget: root.editMode && root.docked ? null : mainContainer.actionFocusTargets[0] ?? pages.focusTarget
                            previousFocusTarget: root.editMode && root.docked ? null : pages.currentItem?.previousFocusTarget ?? pages.focusTarget
                            model: DashRegistry.tabBarModel
                            onActivated: index => {
                                const id = root.navigationIds[index];
                                if (id === undefined)
                                    return;
                                if (DashRegistry.isAction(id)) {
                                    root.runAction(id);
                                    return;
                                }
                                root.currentTabId = id;
                            }
                        }

                        DashPageTitle {
                            id: pageTitle
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: implicitHeight
                            entryId: root.activeTabId
                            editable: entryId !== "" && !root.editMode
                            visible: !root.showTabs && (!root.editMode || root.docked)
                            onEditRequested: root.editMode = true
                        }

                        Loader {
                            id: pageActions
                            x: root.verticalNavigation ? 0 : (parent.width - width) / 2
                            y: (parent.height - height) / 2
                            width: Math.min(parent.width, implicitWidth)
                            height: Math.min(parent.height, implicitHeight)
                            active: root.editMode

                            sourceComponent: DashPageActions {
                                session: root.editSession
                                availableWidth: headerRow.width
                                vertical: root.verticalNavigation
                                transientSurfaceTracker: root.transientSurfaceTracker
                                entryId: root.activeTabId
                                tabItem: pages.currentItem
                                editMode: root.editMode
                                panelResizable: true
                                controlsShown: !root.docked
                                addHandler: root.usesPopover ? (anchor => root.editSession.togglePopover()) : null
                                onOptionsRequested: mainContainer.presentOptions()
                                onFinished: root.editMode = false
                            }
                        }
                    }

                    DFlickable {
                        id: pages
                        enabled: !mainContainer.optionsShown && !mainContainer.actionsMenuOpen
                        showScrollBar: false

                        property var currentHost: null
                        property real settledHeight: DashMetrics.tabDefaultHeight
                        readonly property var currentItem: root.activeTabId !== "" ? currentHost?.item ?? null : null
                        readonly property Item focusTarget: root.activeTabId === "" ? emptyContent.item?.focusTarget ?? null : currentHost?.focusTarget ?? null
                        readonly property bool currentSettled: !!currentHost && (currentHost.failed || (!!currentHost.item && currentHost.item.width > 0))
                        readonly property bool currentBuilt: !!currentHost && (currentHost.built || currentHost.failed)
                        readonly property real currentHostImplicitHeight: currentHost?.implicitHeight ?? 0
                        readonly property real targetHeight: root.activeTabId === "" ? emptyContent.implicitHeight : currentSettled && currentHost.isCurrent ? DashMetrics.panelHeightFor(root.activeTabId, currentHostImplicitHeight) : -1
                        readonly property real bodyHeight: root.activeTabId === "" ? emptyContent.implicitHeight : (currentSettled ? Math.max(settledHeight, currentHostImplicitHeight) : settledHeight)
                        readonly property bool ready: targetHeight >= 0 && settledHeight === targetHeight && !(currentItem?.loading ?? false)
                        readonly property real availableHeight: root.screen ? root.screen.height - mainContainer.horizontalChromeHeight - DashMetrics.contentPadding * 2 - Theme.barHeight - Theme.spacingL * 2 : contentHeight
                        readonly property int rowBudget: DashMetrics.rowCapFor(availableHeight)
                        // Growing a panel not hung from a top bar moves the grid under a held card, which retargets the drop.
                        readonly property bool heightHeld: (currentItem?.cardInteracting ?? false) && root.effectiveBarPosition % 4 !== SettingsData.Top

                        x: (root.verticalNavigation && root.navigationEdge === SettingsData.Left ? root.navigationWidth : 0) - root.editGutter
                        y: (!root.verticalNavigation && root.navigationEdge !== SettingsData.Bottom ? mainContainer.horizontalChromeHeight : 0) - root.editGutter
                        width: parent.width - root.navigationWidth + root.editGutter * 2
                        height: Math.max(0, mainContainer.height - mainContainer.horizontalChromeHeight - DashMetrics.contentPadding * 2) + root.editGutter * 2
                        implicitHeight: Math.min(settledHeight, Math.max(DashMetrics.gridRowUnit, availableHeight))
                        contentWidth: width
                        contentHeight: bodyHeight + root.editGutter * 2
                        clip: contentHeight > height

                        function updateContentHeight() {
                            if (targetHeight < 0 || heightHeld)
                                return;
                            settledHeight = targetHeight;
                        }

                        onTargetHeightChanged: Qt.callLater(updateContentHeight)
                        onHeightHeldChanged: Qt.callLater(updateContentHeight)

                        Loader {
                            id: emptyContent
                            width: parent.width
                            active: root.activeTabId === ""

                            sourceComponent: Column {
                                readonly property Item focusTarget: emptySettings

                                spacing: Theme.spacingM

                                CcEmptyState {
                                    iconName: "dashboard"
                                    title: I18n.tr("No tabs enabled", "Dashboard empty state when all navigation tabs are hidden")
                                }

                                DButton {
                                    id: emptySettings
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: I18n.tr("Settings")
                                    iconName: "settings"
                                    onClicked: {
                                        root.dashVisible = false;
                                        root.instantClose();
                                        PopoutService.openSettingsWithTab("dank_dash");
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: ScriptModel {
                                values: DashRegistry.tabIds
                            }

                            DashTabHost {
                                id: host

                                required property string modelData
                                readonly property real settledLength: pages.implicitHeight + root.editGutter * 2 + Math.max(0, pages.bodyHeight - pages.implicitHeight)
                                property real exitLength: 0

                                width: pages.width
                                // Laid out at the size the panel settles to, so a resize reveals the tab instead of reflowing it every frame.
                                height: isCurrent ? settledLength : exitLength
                                contentPadding: root.editGutter
                                entry: DashRegistry.entry(modelData)
                                dashHost: root
                                rowBudget: pages.rowBudget
                                keyForwardTarget: mainContainer
                                contentViewport: pages
                                isCurrent: root.activeTabId === modelData
                                holdExit: root.activeTabId !== "" && !pages.currentBuilt

                                onSettledLengthChanged: {
                                    if (root.activeTabId === modelData)
                                        exitLength = settledLength;
                                }

                                onIsCurrentChanged: {
                                    if (isCurrent) {
                                        exitLength = settledLength;
                                        pages.currentHost = host;
                                        return;
                                    }
                                    if (pages.currentHost === host)
                                        pages.currentHost = null;
                                }

                                Component.onCompleted: {
                                    exitLength = settledLength;
                                    if (isCurrent)
                                        pages.currentHost = host;
                                }

                                Component.onDestruction: {
                                    if (pages.currentHost === host)
                                        pages.currentHost = null;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
