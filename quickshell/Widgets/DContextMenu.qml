pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets

Item {
    id: root

    visible: false
    width: 0
    height: 0

    property var menuItems: []
    property Component customContent: null
    property real customContentWidth: 0
    property string layerNamespace: "dms:context-menu"
    property real menuMargin: Theme.spacingS
    property real minMenuWidth: Theme.fieldDefaultWidth
    property real menuPadding: DCommon.Style.spacingXS
    readonly property real menuRadius: DCommon.Style.cornerRadiusL
    property bool keyboardNavigable: false
    property var transientSurfaceTracker: null
    property var targetScreen: null
    property var targetWindow: null
    property Item inlineHost: null
    readonly property bool isPopupMode: targetWindow !== null && !inlineHost
    property real anchorX: 0
    property real anchorY: 0
    property real originX: 0
    property real originY: 0
    property string menuEdge: "top"
    property bool openState: false
    property bool renderActive: false
    property int selectedMenuIndex: -1
    property bool keyboardNavigation: false
    readonly property var surface: isPopupMode || inlineHost ? null : IdleSurfaces.surfaceFor("context-menu", targetScreen?.name ?? "")
    readonly property Item hostItem: {
        if (!renderActive)
            return null;
        return inlineHost ?? (isPopupMode ? popupLoader.item?.contentItem : surface?.hostItem) ?? null;
    }
    readonly property bool attached: hostItem !== null
    readonly property var contextWindow: attached ? (inlineHost ? targetWindow : isPopupMode ? popupLoader.item : surface) : null
    readonly property var blurRegion: menuBlur.effectiveRegion
    KeyboardFocusState {
        id: keyboardFocusState
        active: root.keyboardNavigable && root.renderActive && !PopoutManager.screenshotActive && !CompositorService.useHyprlandFocusGrab
        windowItem: root.contextWindow?.contentItem ?? null
    }
    readonly property int surfaceKeyboardFocus: keyboardFocusState.focus
    readonly property alias customContentItem: customContentLoader.item
    readonly property bool blurActive: !inlineHost && renderActive && openState && BlurService.enabled

    readonly property real maxMenuWidth: Math.max(0, (targetWindow ? targetWindow.width : (targetScreen?.width ?? Theme.launcherWidthMicro)) - menuMargin * 2)
    readonly property real maxMenuHeight: Math.max(0, (targetWindow ? targetWindow.height : (targetScreen?.height ?? Theme.launcherHeightDefault)) - menuMargin * 2)
    readonly property string longestMenuText: {
        let longest = "";
        for (const menuItem of menuItems) {
            const text = menuItem.text || "";
            if (text.length > longest.length)
                longest = text;
        }
        return longest;
    }
    readonly property bool hasTrailingIcons: menuItems.some(menuItem => !!menuItem.trailingIcon)
    readonly property real rowIconWidth: DCommon.Style.menuItemIconSize + DCommon.Style.spacingM
    readonly property real naturalMenuWidth: customContent ? Math.max(minMenuWidth, customContentWidth) : Math.max(minMenuWidth, Math.ceil(menuTextMetrics.width) + menuPadding * 2 + DCommon.Style.spacingM * 2 + rowIconWidth + (hasTrailingIcons ? rowIconWidth : 0))
    readonly property real effectiveMenuWidth: Math.max(0, Math.min(maxMenuWidth, naturalMenuWidth))
    readonly property real naturalMenuHeight: (customContent ? customContentLoader.implicitHeight : menuItemsHeight()) + menuPadding * 2
    readonly property real effectiveMenuHeight: Math.min(maxMenuHeight, naturalMenuHeight)
    readonly property bool menuScrolls: naturalMenuHeight > effectiveMenuHeight + 0.5
    readonly property int visibleItemCount: menuItems.filter(menuItem => isSelectable(menuItem)).length

    signal backdropRightClicked(real x, real y)

    Connections {
        target: root.transientSurfaceTracker
        ignoreUnknownSignals: true

        function onCloseRequested() {
            root.hide();
        }
    }

    StyledTextMetrics {
        id: menuTextMetrics
        text: root.longestMenuText
        font.pixelSize: DCommon.Style.fontSizeMedium
    }

    function menuItemsHeight() {
        const shown = menuItems.filter(menuItem => !menuItem.hidden);
        let h = 0;
        for (const menuItem of shown)
            h += itemHeightFor(menuItem);
        return h;
    }

    function isSelectable(menuItem) {
        return menuItem.type === "item" && !menuItem.hidden;
    }

    function itemHeightFor(menuItem) {
        if (menuItem.hidden)
            return 0;
        switch (menuItem.type) {
        case "separator":
            return DCommon.Style.menuDividerHeight;
        case "component":
            return menuItem.height ?? 0;
        default:
            return DCommon.Style.menuRowHeight;
        }
    }

    function _finishOpen(x, y, fromKeyboard) {
        anchorX = x;
        anchorY = y;
        originX = x;
        originY = y;
        selectedMenuIndex = fromKeyboard ? 0 : -1;
        keyboardNavigation = !!fromKeyboard;
        renderActive = true;
        openState = true;
        Qt.callLater(() => {
            menuFlickable.contentY = 0;
            if (keyboardNavigable)
                keyboardHandler.forceActiveFocus();
            ensureSelectedVisible();
        });
    }

    function open(screen, x, y, fromKeyboard) {
        targetWindow = null;
        targetScreen = screen;
        _finishOpen(x, y, fromKeyboard);
    }

    function openInWindow(win, x, y, fromKeyboard) {
        if (!win)
            return;
        targetScreen = null;
        targetWindow = win;
        _finishOpen(x, y, fromKeyboard);
    }

    function openAtItem(item, x, y, fromKeyboard) {
        if (!item)
            return;
        const win = item.QsWindow?.window ?? null;
        if (!win)
            return;
        const pos = item.mapToItem(null, x, y);
        openInWindow(win, pos.x, pos.y, fromKeyboard);
    }

    function openFromBar(anchor) {
        if (!anchor?.screen)
            return;
        targetScreen = anchor.screen;
        let x = anchor.x - effectiveMenuWidth / 2;
        let y = anchor.edge === "bottom" ? anchor.y - effectiveMenuHeight : anchor.y;
        if (anchor.isVertical) {
            x = anchor.edge === "left" ? anchor.x : anchor.x - effectiveMenuWidth;
            y = anchor.y - effectiveMenuHeight / 2;
        }
        open(anchor.screen, x, y, false);
        originX = anchor.x;
        originY = anchor.y;
    }

    function hide() {
        if (!renderActive)
            return;
        openState = false;
        // The fullscreen window grabs input until renderActive drops; never leave that to an animation that may not run.
        if (!closeFade.running)
            renderActive = false;
    }

    function activate(menuItem) {
        if (menuItem?.enabled === false)
            return;
        if (typeof menuItem?.action === "function")
            menuItem.action();
        if (!menuItem.keepOpen)
            hide();
    }

    function selectNext() {
        if (visibleItemCount === 0)
            return;
        keyboardNavigation = true;
        for (let step = 0; step < visibleItemCount; step++) {
            selectedMenuIndex = (selectedMenuIndex + 1) % visibleItemCount;
            if (menuItems[selectedDelegateIndex()]?.enabled !== false)
                break;
        }
        ensureSelectedVisible();
    }

    function selectPrevious() {
        if (visibleItemCount === 0)
            return;
        keyboardNavigation = true;
        for (let step = 0; step < visibleItemCount; step++) {
            selectedMenuIndex = (selectedMenuIndex - 1 + visibleItemCount) % visibleItemCount;
            if (menuItems[selectedDelegateIndex()]?.enabled !== false)
                break;
        }
        ensureSelectedVisible();
    }

    function selectedDelegateIndex() {
        let itemIndex = 0;
        for (let i = 0; i < menuItems.length; i++) {
            if (!isSelectable(menuItems[i]))
                continue;
            if (itemIndex === selectedMenuIndex)
                return i;
            itemIndex++;
        }
        return -1;
    }

    function ensureSelectedVisible() {
        Qt.callLater(() => {
            const delegate = menuRepeater.itemAt(selectedDelegateIndex());
            if (!delegate)
                return;
            const top = delegate.y;
            const bottom = top + delegate.height;
            const viewTop = menuFlickable.contentY;
            const viewBottom = viewTop + menuFlickable.height;
            if (top < viewTop) {
                menuFlickable.contentY = Math.max(0, top);
                return;
            }
            if (bottom > viewBottom)
                menuFlickable.contentY = Math.min(Math.max(0, menuFlickable.contentHeight - menuFlickable.height), bottom - menuFlickable.height);
        });
    }

    function activateSelected() {
        const index = selectedDelegateIndex();
        if (index >= 0)
            activate(menuItems[index]);
    }

    function handleKeyEvent(event) {
        return false;
    }

    function handleKey(event) {
        if (!openState || handleKeyEvent(event))
            return;
        switch (event.key) {
        case Qt.Key_Down:
            selectNext();
            event.accepted = true;
            return;
        case Qt.Key_Up:
            selectPrevious();
            event.accepted = true;
            return;
        case Qt.Key_Return:
        case Qt.Key_Enter:
            activateSelected();
            event.accepted = true;
            return;
        case Qt.Key_Escape:
        case Qt.Key_Left:
            hide();
            event.accepted = true;
            return;
        }
    }

    onRenderActiveChanged: transientSurfaceTracker?.setActive(root, renderActive, contextWindow)
    // contextWindow can update after renderActive's handler has run.
    onContextWindowChanged: transientSurfaceTracker?.setActive(root, renderActive, contextWindow)
    // A host maps its window from childrenChanged, which Qt emits before the item leaves its old window.
    onHostItemChanged: {
        menuWindow.parent = null;
        menuWindow.parent = hostItem ?? root;
    }
    Component.onDestruction: transientSurfaceTracker?.unregister(root)

    Loader {
        id: popupLoader
        active: root.isPopupMode && root.renderActive
        sourceComponent: PopupWindow {
            anchor.window: root.targetWindow
            anchor.rect: Qt.rect(0, 0, 1, 1)
            anchor.edges: Edges.Top | Edges.Left
            anchor.gravity: Edges.Bottom | Edges.Right
            anchor.adjustment: PopupAdjustment.None
            implicitWidth: root.targetWindow ? root.targetWindow.width : 0
            implicitHeight: root.targetWindow ? root.targetWindow.height : 0
            color: "transparent"
            visible: root.renderActive
            grabFocus: true
            BackgroundEffect.blurRegion: root.blurActive ? root.blurRegion : null
            onVisibleChanged: {
                if (!visible && root.renderActive) {
                    root.openState = false;
                    root.renderActive = false;
                }
            }
            Component.onDestruction: {
                if (menuWindow.parent === contentItem)
                    menuWindow.parent = root;
            }
        }
    }

    Item {
        id: menuWindow

        readonly property var host: root
        anchors.fill: parent
        z: root.inlineHost ? 1 : 0

        WindowBlur {
            id: menuBlur
            targetWindow: root.isPopupMode ? popupLoader.item : root.surface
            applyToWindow: false
            surfaceColor: menuContainer.color
            blurX: root.blurActive ? menuContainer.x + openScaleTransform.origin.x * (1 - menuContainer.openScale) : 0
            blurY: root.blurActive ? menuContainer.y + openScaleTransform.origin.y * (1 - menuContainer.openScale) : 0
            blurWidth: root.blurActive ? menuContainer.width * menuContainer.openScale : 0
            blurHeight: root.blurActive ? menuContainer.height * menuContainer.openScale : 0
            blurRadius: root.menuRadius * menuContainer.openScale
        }

        MouseArea {
            anchors.fill: parent
            z: -1
            enabled: root.renderActive
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            onPressed: mouse => mouse.accepted = true
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton && !root.isPopupMode && !root.inlineHost) {
                    root.backdropRightClicked(mouse.x, mouse.y);
                    return;
                }
                root.hide();
            }
        }

        Item {
            id: keyboardHandler
            anchors.fill: parent
            focus: root.keyboardNavigable && root.openState

            Keys.onPressed: event => root.handleKey(event)

            Rectangle {
                id: menuContainer
                x: {
                    if (root.menuEdge === "right")
                        return Math.max(root.menuMargin, Math.min(menuWindow.width - width - root.menuMargin, root.anchorX - width));
                    return Math.max(root.menuMargin, Math.min(menuWindow.width - width - root.menuMargin, root.anchorX));
                }
                y: {
                    if (root.menuEdge === "bottom")
                        return Math.max(root.menuMargin, Math.min(menuWindow.height - height - root.menuMargin, root.anchorY - height));
                    if (root.menuEdge === "left" || root.menuEdge === "right")
                        return Math.max(root.menuMargin, Math.min(menuWindow.height - height - root.menuMargin, root.anchorY - height / 2));
                    return Math.max(root.menuMargin, Math.min(menuWindow.height - height - root.menuMargin, root.anchorY));
                }
                width: root.effectiveMenuWidth
                height: root.effectiveMenuHeight
                color: Theme.readableSurfaceHigh
                radius: root.menuRadius
                border.color: BlurService.borderOver(color, BlurService.standaloneBorderColor)
                border.width: BlurService.standaloneBorderWidth
                opacity: root.openState ? 1 : 0
                transform: Scale {
                    id: openScaleTransform
                    origin.x: root.originX - menuContainer.x
                    origin.y: root.originY - menuContainer.y
                    xScale: menuContainer.openScale
                    yScale: menuContainer.openScale
                }

                property real openScale: root.openState ? 1 : Theme.effectScaleCollapsed

                Behavior on openScale {
                    NumberAnimation {
                        duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveDefaultSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                    }
                }

                Behavior on height {
                    enabled: root.openState
                    NumberAnimation {
                        duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveDefaultSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                    }
                }

                // Fade out only; a fade-in shows the blur through an empty card.
                Behavior on opacity {
                    enabled: menuContainer.opacity > 0
                    NumberAnimation {
                        id: closeFade
                        duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveFastEffects
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                        onRunningChanged: {
                            if (!running && !root.openState)
                                root.renderActive = false;
                        }
                    }
                }

                ElevationShadow {
                    anchors.fill: parent
                    z: -1
                    level: Theme.elevationLevel2
                    targetRadius: parent.radius
                    targetColor: "transparent"
                    shadowEnabled: Theme.elevationEnabled
                }

                DFlickable {
                    id: menuFlickable
                    anchors.fill: parent
                    anchors.margins: root.menuPadding
                    clip: true
                    contentWidth: width
                    contentHeight: menuColumn.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    interactive: root.menuScrolls

                    DMenuRows {
                        id: menuColumn
                        width: menuFlickable.width
                        inset: root.menuPadding
                        outerRadius: Math.max(0, root.menuRadius - inset)
                        innerRadius: Math.min(DCommon.Style.cornerRadiusS, outerRadius)

                        Loader {
                            id: customContentLoader
                            width: menuColumn.width
                            active: root.customContent !== null
                            visible: active
                            sourceComponent: root.customContent
                        }

                        Repeater {
                            id: menuRepeater
                            model: root.customContent ? [] : root.menuItems

                            Item {
                                id: menuItemDelegate
                                required property var modelData
                                required property int index

                                readonly property bool isSeparator: modelData.type === "separator"
                                readonly property bool isComponent: modelData.type === "component"
                                readonly property int itemIndex: root.menuItems.slice(0, index).filter(menuItem => root.isSelectable(menuItem)).length
                                readonly property real indent: modelData?.indent ?? 0

                                width: menuColumn.width
                                height: root.itemHeightFor(modelData)
                                visible: !modelData.hidden

                                Loader {
                                    anchors.fill: parent
                                    active: menuItemDelegate.isComponent && root.renderActive
                                    sourceComponent: menuItemDelegate.modelData.component ?? null
                                }

                                DMenuDivider {
                                    visible: menuItemDelegate.isSeparator
                                }

                                DMenuItem {
                                    visible: !menuItemDelegate.isSeparator && !menuItemDelegate.isComponent
                                    x: menuItemDelegate.indent
                                    width: parent.width - menuItemDelegate.indent
                                    enabled: menuItemDelegate.modelData?.enabled !== false
                                    danger: menuItemDelegate.modelData?.isDestructive ?? false
                                    highlighted: root.keyboardNavigation && root.selectedMenuIndex === menuItemDelegate.itemIndex
                                    iconName: menuItemDelegate.modelData?.icon ?? ""
                                    text: menuItemDelegate.modelData.text || ""
                                    trailingIconName: menuItemDelegate.modelData?.trailingIcon ?? ""
                                    onHoveredChanged: {
                                        if (!hovered)
                                            return;
                                        root.keyboardNavigation = false;
                                        root.selectedMenuIndex = menuItemDelegate.itemIndex;
                                    }
                                    onClicked: root.activate(menuItemDelegate.modelData)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
