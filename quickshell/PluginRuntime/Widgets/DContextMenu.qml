pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets

// The shell's DContextMenu as a plugin has it outside of the shell. Opened in a window or at
// an item it is drawn inside of that window, and on a screen in a window of the worker's own.
Item {
    id: root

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
    property real anchorX: 0
    property real anchorY: 0
    property string menuEdge: "top"
    property bool openState: false
    readonly property bool renderActive: openState
    readonly property alias customContentItem: customLoader.item
    readonly property Item hostItem: inlineHost ?? targetWindow?.contentItem ?? null
    readonly property bool hasTrailingIcons: menuItems.some(menuItem => !!menuItem.trailingIcon)
    readonly property string longestMenuText: menuItems.reduce((longest, menuItem) => (menuItem.text ?? "").length > longest.length ? menuItem.text : longest, "")
    readonly property real rowIconWidth: DCommon.Style.menuItemIconSize + DCommon.Style.spacingM
    readonly property real effectiveMenuWidth: customContent ? Math.max(minMenuWidth, customContentWidth) : Math.max(minMenuWidth, Math.ceil(textMetrics.width) + menuPadding * 2 + DCommon.Style.spacingM * 2 + rowIconWidth * (hasTrailingIcons ? 2 : 1))
    // Known before the rows are laid out, for where a menu opens upwards.
    readonly property real effectiveMenuHeight: (customContent ? customLoader.implicitHeight : menuItems.reduce((sum, menuItem) => sum + itemHeight(menuItem), 0)) + menuPadding * 2

    signal backdropRightClicked(real x, real y)

    visible: false
    width: 0
    height: 0

    function itemHeight(menuItem) {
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

    function _open(x, y) {
        anchorX = x;
        anchorY = y;
        openState = true;
        if (keyboardNavigable)
            Qt.callLater(() => keys.forceActiveFocus());
    }

    function open(screen, x, y, fromKeyboard) {
        targetWindow = null;
        targetScreen = screen;
        _open(x, y);
    }

    function openInWindow(win, x, y, fromKeyboard) {
        if (!win)
            return;
        targetScreen = null;
        targetWindow = win;
        _open(x, y);
    }

    function openAtItem(item, x, y, fromKeyboard) {
        const win = item?.Window.window ?? null;
        if (!win)
            return;
        const pos = item.mapToItem(null, x, y);
        openInWindow(win, pos.x, pos.y, fromKeyboard);
    }

    function openFromBar(anchor) {
        if (!anchor?.screen)
            return;
        let x = anchor.x - effectiveMenuWidth / 2;
        let y = anchor.edge === "bottom" ? anchor.y - effectiveMenuHeight : anchor.y;
        if (anchor.isVertical) {
            x = anchor.edge === "left" ? anchor.x : anchor.x - effectiveMenuWidth;
            y = anchor.y - effectiveMenuHeight / 2;
        }
        open(anchor.screen, x, y);
    }

    function hide() {
        openState = false;
    }

    function activate(menuItem) {
        if (menuItem?.enabled === false)
            return;
        if (typeof menuItem?.action === "function")
            menuItem.action();
        if (!menuItem?.keepOpen)
            hide();
    }

    StyledTextMetrics {
        id: textMetrics

        text: root.longestMenuText
        font.pixelSize: DCommon.Style.fontSizeMedium
    }

    PanelWindow {
        id: window

        visible: root.openState && root.hostItem === null
        screen: Quickshell.screens.find(screen => screen.name === (root.targetScreen?.name ?? "")) ?? Quickshell.screens[0] ?? null
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: root.layerNamespace
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.keyboardNavigable ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }
    }

    MouseArea {
        id: backdrop

        parent: root.hostItem ?? window.contentItem
        anchors.fill: parent
        z: 1000
        visible: root.openState
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton && root.hostItem === null)
                root.backdropRightClicked(mouse.x, mouse.y);
            else
                root.hide();
        }

        Item {
            id: keys

            focus: root.keyboardNavigable && root.openState
            Keys.onEscapePressed: root.hide()
        }

        Rectangle {
            x: Math.max(root.menuMargin, Math.min(backdrop.width - width - root.menuMargin, root.menuEdge === "right" ? root.anchorX - width : root.anchorX))
            y: Math.max(root.menuMargin, Math.min(backdrop.height - height - root.menuMargin, root.menuEdge === "bottom" ? root.anchorY - height : root.anchorY))
            width: Math.min(root.effectiveMenuWidth, backdrop.width - root.menuMargin * 2)
            height: Math.min(root.effectiveMenuHeight, backdrop.height - root.menuMargin * 2)
            radius: root.menuRadius
            color: Theme.readableSurfaceHigh
            border.color: Theme.outlineMedium
            border.width: Theme.layerOutlineWidth

            // A click on the menu's edge is not one next to it.
            MouseArea {
                anchors.fill: parent
            }

            DFlickable {
                id: flickable

                anchors.fill: parent
                anchors.margins: root.menuPadding
                clip: true
                contentWidth: width
                contentHeight: rows.implicitHeight
                interactive: contentHeight > height

                DMenuRows {
                    id: rows

                    width: flickable.width
                    inset: root.menuPadding
                    outerRadius: Math.max(0, root.menuRadius - inset)
                    innerRadius: Math.min(DCommon.Style.cornerRadiusS, outerRadius)

                    Loader {
                        id: customLoader

                        width: rows.width
                        active: root.customContent !== null
                        visible: active
                        sourceComponent: root.customContent
                    }

                    Repeater {
                        model: root.customContent ? [] : root.menuItems

                        Item {
                            id: row

                            required property var modelData
                            readonly property bool isSeparator: modelData.type === "separator"
                            readonly property bool isComponent: modelData.type === "component"
                            readonly property real indent: modelData.indent ?? 0

                            width: rows.width
                            height: root.itemHeight(modelData)
                            visible: !modelData.hidden

                            Loader {
                                anchors.fill: parent
                                active: row.isComponent && root.openState
                                sourceComponent: row.modelData.component ?? null
                            }

                            DMenuDivider {
                                visible: row.isSeparator
                            }

                            DMenuItem {
                                visible: !row.isSeparator && !row.isComponent
                                x: row.indent
                                width: parent.width - row.indent
                                enabled: row.modelData.enabled !== false
                                danger: row.modelData.isDestructive ?? false
                                iconName: row.modelData.icon ?? ""
                                text: row.modelData.text ?? ""
                                trailingIconName: row.modelData.trailingIcon ?? ""
                                onClicked: root.activate(row.modelData)
                            }
                        }
                    }
                }
            }
        }
    }
}
