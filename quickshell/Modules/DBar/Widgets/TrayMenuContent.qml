pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets

Item {
    id: root

    property var trayItem: null
    property var menuHandle: trayItem?.menu ?? null
    property var anchorWindow: null
    property var bar: null
    // The menu's own background, which a disabled entry's icon fades into.
    property color surfaceColor: Theme.readableSurfaceHigh
    property real containerRadius: DCommon.Style.cornerRadiusL
    property real inset: DCommon.Style.spacingXS

    signal closeRequested
    signal actionTriggered

    implicitWidth: Math.max(Theme.fieldDefaultWidth, menuColumn.rowsWidth)
    implicitHeight: menuColumn.implicitHeight
    width: implicitWidth
    height: implicitHeight

    focus: true
    property alias entryStack: entryStack

    ListModel {
        id: entryStack
    }

    function clearState() {
        entryStack.clear();
    }

    function topEntry() {
        return entryStack.count ? entryStack.get(entryStack.count - 1).handle : null;
    }

    function showSubMenu(entry) {
        if (!entry || !entry.hasChildren)
            return;
        entryStack.append({
            handle: entry
        });
        const h = entry.menu || entry;
        if (h && typeof h.updateLayout === "function")
            h.updateLayout();
        if (root.anchorWindow) {
            submenuHydrator.menu = h;
            submenuHydrator.open();
            Qt.callLater(() => submenuHydrator.close());
        }
    }

    function toggleIcon(entry) {
        const checked = entry?.checkState === Qt.Checked;
        switch (entry?.buttonType) {
        case QsMenuButtonType.CheckBox:
            return checked ? "check_box" : "check_box_outline_blank";
        case QsMenuButtonType.RadioButton:
            return checked ? "radio_button_checked" : "radio_button_unchecked";
        default:
            return "";
        }
    }

    function goBack() {
        if (!entryStack.count)
            return;
        entryStack.remove(entryStack.count - 1);
    }

    QsMenuAnchor {
        id: submenuHydrator
        anchor.window: root.anchorWindow
    }

    QsMenuOpener {
        id: rootOpener
        menu: root.menuHandle
    }

    QsMenuOpener {
        id: subOpener
        menu: {
            const e = root.topEntry();
            return e ? (e.menu || e) : null;
        }
    }

    Keys.onEscapePressed: {
        if (entryStack.count > 0)
            root.goBack();
        else
            root.closeRequested();
    }

    DMenuRows {
        id: menuColumn
        width: root.width > 0 ? root.width : Theme.fieldDefaultWidth
        outerRadius: Math.max(0, root.containerRadius - root.inset)
        innerRadius: Math.min(DCommon.Style.cornerRadiusS, outerRadius)

        DMenuItem {
            readonly property bool autoOverflow: root.bar?.isAutoOverflowTrayItem(root.trayItem) ?? false
            readonly property string itemKey: TrayMenuManager.getTrayItemKey(root.trayItem)
            readonly property bool manuallyHidden: root.bar ? root.bar.isManualHiddenTrayItem(root.trayItem) : SessionData.isHiddenTrayId(itemKey)

            visible: entryStack.count === 0
            text: {
                const itemTitle = root.trayItem?.tooltipTitle || root.trayItem?.id || I18n.tr("Unknown");
                return autoOverflow ? itemTitle + " · " + I18n.tr("Keep in Bar") : itemTitle;
            }
            trailingIconName: autoOverflow ? "push_pin" : manuallyHidden ? "visibility" : "visibility_off"
            onClicked: {
                if (!itemKey)
                    return;
                if (autoOverflow)
                    root.bar.promoteTrayItemToBar(root.trayItem);
                else if (manuallyHidden)
                    SessionData.showTrayId(itemKey);
                else
                    SessionData.hideTrayId(itemKey);
                root.closeRequested();
            }
        }

        DMenuItem {
            visible: entryStack.count > 0
            iconName: "arrow_back"
            text: I18n.tr("Back")
            onClicked: root.goBack()
        }

        DMenuDivider {}

        Repeater {
            model: entryStack.count ? (subOpener.children ? subOpener.children : (topEntry()?.children || [])) : rootOpener.children

            Item {
                id: menuEntryDelegate
                required property var modelData
                readonly property var menuEntry: modelData
                readonly property bool isSeparator: menuEntry?.isSeparator ?? false

                width: menuColumn.width
                height: isSeparator ? entryDivider.height : entryItem.implicitHeight

                DMenuDivider {
                    id: entryDivider
                    visible: menuEntryDelegate.isSeparator
                }

                DMenuItem {
                    id: entryItem
                    readonly property string toggleIcon: root.toggleIcon(menuEntryDelegate.menuEntry)
                    readonly property color appIconColor: Theme.blend(root.surfaceColor, iconColor, iconColor.a)
                    visible: !menuEntryDelegate.isSeparator
                    enabled: menuEntryDelegate.menuEntry?.enabled !== false
                    appIcon: menuEntryDelegate.menuEntry?.icon ? "image:" + TrayMenuManager.coloredIcon(menuEntryDelegate.menuEntry.icon, appIconColor) : ""
                    text: menuEntryDelegate.menuEntry?.text || ""
                    submenu: menuEntryDelegate.menuEntry?.hasChildren ?? false
                    iconName: toggleIcon
                    trailingIconName: appIcon !== "" && !submenu ? toggleIcon : ""
                    onClicked: {
                        const entry = menuEntryDelegate.menuEntry;
                        if (!entry)
                            return;
                        if (entry.hasChildren) {
                            root.showSubMenu(entry);
                            return;
                        }
                        if (typeof entry.activate === "function")
                            entry.activate();
                        else if (typeof entry.triggered === "function")
                            entry.triggered();
                        root.actionTriggered();
                    }
                }
            }
        }
    }
}
