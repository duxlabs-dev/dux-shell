import QtQuick
import qs.Common
import qs.DCommon.Common as DCommon
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Notifications
import qs.Modules.Notifications.Center
import "../Notifications/NotificationShortcuts.js" as Shortcuts

FocusScope {
    id: root

    property bool live: false
    property bool interactive: true
    property bool nested: false
    property string entryId: "notifications"
    property int currentTab: 0
    property var transientSurfaceTracker: null
    property real swipeBleed: 0
    property bool sizeToContent: false
    property bool settingsAction: false
    readonly property var surfaces: transientSurfaceTracker ?? localSurfaces
    readonly property bool hasNotifications: list.count > 0
    readonly property Item focusTarget: root
    readonly property bool showKeyboardHints: currentTab === 1 ? (historyLoader.item?.showKeyboardHints ?? false) : keyboard.showKeyboardHints
    readonly property real contentHeight: {
        let listHeight = NotificationMetrics.emptyHeight;
        if (currentTab === 0) {
            if (NotificationService.groupedNotifications.length > 0)
                listHeight = sizeToContent && list.stableContentHeight > 0 ? list.stableContentHeight : list.listContentHeight;
        } else if (NotificationService.historyList.length > 0) {
            listHeight = Math.max(NotificationMetrics.emptyHeight, NotificationService.historyList.length * NotificationMetrics.estimatedCardHeight);
        }
        return listHeight + keyboardHints.targetHeight + footer.height + Theme.spacingM;
    }
    readonly property bool shortcutSheetOpened: shortcutSheet.item?.opened ?? false
    readonly property bool blocksTabNavigation: shortcutSheetOpened
    activeFocusOnTab: interactive

    signal settingsRequested

    function forceLayout() {
        list.forceContentLayout();
    }

    function slotAction(action) {
        return Shortcuts.isAvailable(action, SettingsData.notificationHistoryEnabled) ? action : "";
    }

    function triggerShortcut(slot) {
        switch (slot.shortcut) {
        case "dnd":
            duration.active = true;
            duration.item.popupAnchorItem = slot;
            duration.item.showDropdownMenu();
            return;
        case "history":
            currentTab = currentTab === 0 ? 1 : 0;
            return;
        case "hints":
            if (currentTab === 1) {
                historyLoader.item?.toggleKeyboardHints();
                return;
            }
            keyboard.toggleKeyboardHints();
            return;
        case "settings":
            if (settingsAction) {
                settingsRequested();
                return;
            }
            PopoutService.openSettingsWithTab("notifications");
            return;
        }
        editShortcut(slot, slot.visualFocus);
    }

    function editShortcut(slot, keyboardOpened) {
        const other = slot === leadingSlot ? trailingSlot : leadingSlot;
        const choices = Shortcuts.choices(slot.shortcut, other.shortcut, SettingsData.notificationHistoryEnabled);
        shortcutSheet.active = true;
        shortcutSheet.item.open(slot, choices, !slot.empty, slot === trailingSlot, keyboardOpened);
    }

    function releaseShortcutSheet() {
        Qt.callLater(() => {
            if (shortcutSheet.item && !shortcutSheet.item.opened)
                shortcutSheet.active = false;
        });
    }

    function assignShortcut(action) {
        const slot = shortcutSheet.item?.slot ?? null;
        shortcutSheet.item?.close();
        if (slot)
            SettingsData.set(slot.settingKey, action === "remove" ? "" : action);
        if (leadingSlot.shortcut !== "history" && trailingSlot.shortcut !== "history")
            currentTab = 0;
    }

    function handleKeyEvent(event) {
        event.accepted = false;
        if (shortcutSheetOpened)
            return shortcutSheet.item.handleKeyEvent(event);
        if (!interactive || !enabled || !activeFocus)
            return false;
        if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
            return focusNextControl(event.key === Qt.Key_Backtab || !!(event.modifiers & Qt.ShiftModifier));
        if (event.key === Qt.Key_Escape) {
            if (surfaces.active) {
                surfaces.closeAll();
                return true;
            }
            keyboard.reset();
            if (historyLoader.item)
                historyLoader.item.keyboardActive = false;
            return false;
        }
        if (currentTab === 1) {
            historyLoader.item?.handleKey(event);
            return event.accepted;
        }
        keyboard.handleKey(event);
        return event.accepted;
    }

    function hideKeyboardHints() {
        keyboard.showKeyboardHints = false;
        if (historyLoader.item)
            historyLoader.item.showKeyboardHints = false;
    }

    function closeKeyboardHints() {
        hideKeyboardHints();
        SessionData.set("notificationKeyHintsShown", false);
    }

    function focusNextControl(backwards) {
        const current = root.Window.window?.activeFocusItem ?? root;
        let next = current.nextItemInFocusChain(!backwards);
        while (next && next !== current) {
            let ancestor = next;
            while (ancestor && ancestor !== root)
                ancestor = ancestor.parent;
            if (!ancestor)
                return false;
            if (next.activeFocusOnTab && next.visible && next.enabled) {
                revealControl(next);
                next.forceActiveFocus(backwards ? Qt.BacktabFocusReason : Qt.TabFocusReason);
                return true;
            }
            next = next.nextItemInFocusChain(!backwards);
        }
        return false;
    }

    function revealControl(item) {
        let ancestor = item.parent;
        while (ancestor && ancestor !== root) {
            if (ancestor.contentItem && ancestor.contentY !== undefined && ancestor.contentHeight !== undefined)
                revealInViewport(item, ancestor);
            ancestor = ancestor.parent;
        }
    }

    function revealInViewport(item, viewport) {
        const point = item.mapToItem(viewport.contentItem, 0, 0);
        if (typeof viewport.revealRange === "function") {
            viewport.revealRange(point.y, point.y + item.height);
            return;
        }
        if (point.y < viewport.contentY) {
            viewport.contentY = Math.max(0, point.y);
            return;
        }
        const bottom = point.y + item.height - viewport.height;
        if (bottom > viewport.contentY)
            viewport.contentY = Math.max(0, Math.min(point.y, bottom));
    }

    implicitHeight: DashMetrics.tabMinHeight
    enabled: interactive
    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    Ref {
        service: NotificationService
        active: root.live
    }

    onLiveChanged: {
        if (!live) {
            keyboard.reset();
            surfaces.closeAll();
            shortcutSheet.item?.close();
            return;
        }
        NotificationService.markNotificationsSeen();
        keyboard.rebuildFlatNavigation();
    }

    onVisibleChanged: {
        if (!visible)
            shortcutSheet.item?.close();
    }

    readonly property bool settingsNotificationHistoryEnabled: SettingsData.notificationHistoryEnabled

    onSettingsNotificationHistoryEnabledChanged: {
        if (!settingsNotificationHistoryEnabled)
            currentTab = 0;
    }

    TransientSurfaceTracker {
        id: localSurfaces
    }

    NotificationKeyboardController {
        id: keyboard
        listView: list
        isOpen: root.live
    }

    Keys.onPressed: event => event.accepted = handleKeyEvent(event)

    TapHandler {
        enabled: !root.shortcutSheetOpened
        onPressedChanged: {
            if (!pressed)
                return;
            root.forceActiveFocus(Qt.MouseFocusReason);
            const inHints = root.mapToItem(keyboardHints, point.position.x, point.position.y);
            if (keyboardHints.contains(inHints))
                return;
            root.hideKeyboardHints();
        }
    }

    KeyboardNavigatedNotificationList {
        id: list
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: -root.swipeBleed
        anchors.rightMargin: -root.swipeBleed
        anchors.bottom: keyboardHints.top
        nested: root.nested
        swipeBleed: root.swipeBleed
        visible: root.currentTab === 0
        showScrollBar: false
        keyboardController: keyboard
        focusAllowed: root.activeFocus
        transientSurfaceTracker: root.surfaces
        trackStableContentHeight: root.sizeToContent
        cardAnimateExpansion: root.live
    }

    Loader {
        id: historyLoader
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: keyboardHints.top
        active: root.currentTab === 1
        visible: active
        sourceComponent: HistoryNotificationList {
            focusAllowed: root.activeFocus
            showScrollBar: false
            nested: root.nested
            swipeBleed: root.swipeBleed
        }
    }

    DCommon.PressBounce {
        id: footerBounce

        readonly property real side: NotificationMetrics.shortcutWidth

        // Clear All takes the space the side buttons leave; only widths follow the press.
        slots: [
            {
                "x": 0,
                "y": 0,
                "w": side,
                "h": 1
            },
            {
                "x": side + footer.spacing,
                "y": 0,
                "w": footer.width - (side + footer.spacing) * 2,
                "h": 1
            },
            {
                "x": footer.width - side,
                "y": 0,
                "w": side,
                "h": 1
            }
        ]
        animated: root.live
    }

    Row {
        id: footer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        spacing: Theme.spacingS
        height: NotificationMetrics.footerHeight

        NotificationShortcutSlot {
            id: leadingSlot
            settingKey: "notificationLeadingShortcut"
            width: NotificationMetrics.shortcutWidth + footerBounce.dw(0)
            shortcut: root.slotAction(SettingsData.notificationLeadingShortcut)
            historyActive: root.currentTab === 1
            hintsActive: root.showKeyboardHints
            restColor: Theme.foregroundColor(root.nested ? Theme.chipSurface : Theme.cardSurface, Theme.isFloatingWindow(root))
            onPressedChanged: footerBounce.press(0, pressed)
            onClicked: root.triggerShortcut(leadingSlot)
            onEditRequested: root.editShortcut(leadingSlot, leadingSlot.visualFocus)
        }

        DButton {
            id: clearButton
            width: Math.max(0, footer.width - leadingSlot.width - trailingSlot.width - footer.spacing * 2)
            text: I18n.tr("Clear All")
            buttonHeight: NotificationMetrics.footerHeight
            variant: "tonal"
            enabled: root.currentTab === 0 ? NotificationService.notifications.length > 0 : NotificationService.historyList.length > 0
            onPressedChanged: footerBounce.press(1, pressed)
            onClicked: {
                if (root.currentTab === 0) {
                    NotificationService.clearAllNotifications();
                    return;
                }
                NotificationService.clearHistory();
            }
        }

        NotificationShortcutSlot {
            id: trailingSlot
            settingKey: "notificationTrailingShortcut"
            width: NotificationMetrics.shortcutWidth + footerBounce.dw(2)
            shortcut: root.slotAction(SettingsData.notificationTrailingShortcut)
            historyActive: root.currentTab === 1
            hintsActive: root.showKeyboardHints
            restColor: Theme.foregroundColor(root.nested ? Theme.chipSurface : Theme.cardSurface, Theme.isFloatingWindow(root))
            onPressedChanged: footerBounce.press(2, pressed)
            onClicked: root.triggerShortcut(trailingSlot)
            onEditRequested: root.editShortcut(trailingSlot, trailingSlot.visualFocus)
        }
    }

    NotificationKeyboardHints {
        id: keyboardHints
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footer.top
        anchors.bottomMargin: Theme.spacingM
        showHints: root.showKeyboardHints
        historyTab: root.currentTab === 1
        onCloseRequested: root.closeKeyboardHints()
    }

    Loader {
        id: shortcutSheet
        anchors.fill: parent
        active: false

        sourceComponent: NotificationShortcutSheet {
            bottomInset: footer.height + Theme.spacingS
            onChosen: action => root.assignShortcut(action)
            onVisibleChanged: {
                if (!visible)
                    root.releaseShortcutSheet();
            }
        }
    }

    Loader {
        id: duration
        active: false

        sourceComponent: DDropdown {
            showTrigger: false
            popupAnchorItem: leadingSlot
            popupWidth: NotificationMetrics.menuWidth
            openUpwards: true
            transientSurfaceTracker: root.surfaces
            options: [I18n.tr("Off")].concat(DndPresets.presetOptions.map(option => option.label))
            onValueChanged: value => {
                if (value === I18n.tr("Off")) {
                    SessionData.setDoNotDisturb(false);
                    return;
                }
                const option = DndPresets.presetOptions.find(option => option.label === value);
                if (option)
                    DndPresets.selectPreset(option);
            }
        }
    }
}
