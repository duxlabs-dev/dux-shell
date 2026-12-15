pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Modals.FileBrowser
import qs.Modules.ColorPicker
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/WallpaperFormats.js" as WallpaperFormats

DFloatingWindow {
    id: settingsModal

    property var profileBrowser: profileBrowserLoader.item
    property var wallpaperBrowser: wallpaperBrowserLoader.item

    property var profilePickCallback: null

    function openProfileBrowser(allowStacking, onPicked) {
        profileBrowserLoader.active = true;
        if (!profileBrowserLoader.item)
            return;
        if (allowStacking !== undefined)
            profileBrowserLoader.item.allowStacking = allowStacking;
        profilePickCallback = typeof onPicked === "function" ? onPicked : null;
        profileBrowserLoader.item.open();
    }

    function openWallpaperBrowser(allowStacking) {
        wallpaperBrowserLoader.active = true;
        if (!wallpaperBrowserLoader.item)
            return;
        if (allowStacking !== undefined)
            wallpaperBrowserLoader.item.allowStacking = allowStacking;
        wallpaperBrowserLoader.item.open();
    }
    property alias sidebar: sidebar
    readonly property alias modalFocusScope: contentFocusScope
    readonly property alias focusPane: contentFocusScope.activePane
    property string currentPage: "personalization"
    property var pageHistory: []
    property var tabHistory: []
    property var forwardHistory: []
    readonly property int currentTabIndex: SettingsTabs.tabIndexForPage(currentPage)
    readonly property string currentParentId: SettingsTabs.parentOf(currentPage)
    readonly property string activeCategoryId: currentParentId || currentPage
    readonly property bool isPluginPage: SettingsTabs.isPluginPage(currentPage)
    readonly property bool canGoUp: currentParentId !== "" && (isPluginPage || SettingsTabs.visibleLeaves(currentParentId).length > 1 || !!SettingsTabs.page(currentParentId)?.hubHeader)
    // Tab history is for the mouse Back button only; the header arrow means there is a page above this one
    readonly property bool canGoBack: pageHistory.length > 0 || canGoUp
    property bool shouldHaveFocus: visible
    property bool allowFocusOverride: false
    property bool shouldBeVisible: false
    readonly property bool readyToMap: shouldBeVisible && content.currentPageSettled
    readonly property bool searchFocused: sidebar.searchFocused
    property bool isCompactMode: width < SettingsMetrics.splitBreakpoint
    // Compositor title bars replace any chrome of our own, so the layout applies only while DMS decorates
    readonly property string chromeLayout: {
        if (!windowControls.ownDecorations)
            return "integrated";
        const layout = SettingsData.settingsWindowLayout;
        return layout === "handle" || layout === "hidden" ? layout : "integrated";
    }
    readonly property bool closesOnEscape: chromeLayout === "hidden"
    property bool menuVisible: false
    property real menuReveal: 0
    property string keybindSearchQuery: ""

    signal closingModal

    function show() {
        if (visible && !backingWindowVisible) {
            visible = false;
        }
        CompositorService.closeNiriOverviewOnWindowFocus();
        if (!shouldBeVisible && isCompactMode)
            menuVisible = true;
        shouldBeVisible = true;
        if (readyToMap)
            visible = true;
        if (backingWindowVisible)
            contentFocusScope.Window.window?.requestActivate();
    }

    function hide() {
        shouldBeVisible = false;
        visible = false;
    }

    function toggle() {
        const shown = visible ? backingWindowVisible : shouldBeVisible;
        if (shown) {
            hide();
            return;
        }
        show();
    }

    function setPage(pageId: string): bool {
        const resolved = SettingsTabs.resolvePage(pageId);
        if (!resolved)
            return false;
        const backPage = SettingsTabs.page(resolved)?.backPage;
        forwardHistory = [];
        pageHistory = backPage ? [backPage] : [];
        content.keyboardNavigation = contentFocusScope.keyboardDriven();
        currentPage = resolved;
        return true;
    }

    // Rows report how they were activated; buttons and cards fall back to the focused control's reason
    function navigateTo(pageId, keyboard = contentFocusScope.keyboardDriven()): bool {
        const resolved = SettingsTabs.resolvePage(pageId);
        if (!resolved || resolved === currentPage)
            return false;
        content.rememberFocus();
        forwardHistory = [];
        pageHistory = pageHistory.concat([currentPage]);
        currentPage = resolved;
        focusCurrentPage(keyboard);
        return true;
    }

    function setPageName(name: string): bool {
        return setPage(name);
    }

    function revealItem(item) {
        content.reveal(item);
    }

    function goBack(keyboard = contentFocusScope.keyboardDriven()) {
        if (pageHistory.length === 0 && tabHistory.length === 0 && !currentParentId)
            return;
        forwardHistory = forwardHistory.concat([
            {
                "page": currentPage,
                "history": pageHistory,
                "tabs": tabHistory
            }
        ]);
        if (pageHistory.length > 0) {
            const history = pageHistory.slice();
            const target = history.pop();
            pageHistory = history;
            currentPage = target;
            focusCurrentPage(keyboard);
            return;
        }
        if (!canGoUp && tabHistory.length > 0) {
            currentPage = tabHistory[tabHistory.length - 1];
            tabHistory = tabHistory.slice(0, -1);
            focusCurrentPage(keyboard);
            return;
        }
        currentPage = currentParentId;
        focusCurrentPage(keyboard);
    }

    function goForward(keyboard = contentFocusScope.keyboardDriven()) {
        const state = forwardHistory[forwardHistory.length - 1];
        if (!state)
            return;
        forwardHistory = forwardHistory.slice(0, -1);
        pageHistory = state.history;
        tabHistory = state.tabs;
        currentPage = state.page;
        focusCurrentPage(keyboard);
    }

    function setTabIndex(tabIndex: int) {
        if (tabIndex < 0)
            return;
        setPage(SettingsTabs.pageForTabIndex(tabIndex));
    }

    function showWithTab(tabIndex: int) {
        setTabIndex(tabIndex);
        show();
    }

    function showWithTabName(tabName: string) {
        setPage(tabName);
        show();
    }

    function resolveTabIndex(tabName: string): int {
        return SettingsTabs.tabIndexForPage(SettingsTabs.resolvePage(tabName));
    }

    function showKeybindsSearch(query: string) {
        keybindSearchQuery = query || "";
        // From inside settings keep the history so back returns to the calling page
        if (visible) {
            navigateTo("keybinds");
            return;
        }
        showWithTabName("keybinds");
    }

    function openPluginSettings(pluginId: string) {
        if (!pluginId)
            return;
        setPage(SettingsTabs.pluginPrefix + pluginId);
        show();
    }

    function focusCurrentPage(keyboard = true) {
        contentFocusScope.focusContent(keyboard);
    }

    function focusSidebar() {
        contentFocusScope.focusSidebar();
    }

    function focusSearch() {
        contentFocusScope.focusSearch();
    }

    function toggleMenu() {
        menuVisible = !menuVisible;
        if (menuVisible)
            focusSearch();
    }

    // Color pickers opened from a settings page show inside the content pane like every other settings dialog
    readonly property bool hostsColorPicker: visible && (contentFocusScope.Window.window?.active ?? false)

    function pickColor(source) {
        colorDialog.present(source);
    }

    function dialogHostFor(item): Item {
        for (let p = item; p; p = p.parent) {
            if (p.dialogLayer)
                return p.dialogLayer;
        }
        return null;
    }

    objectName: "settingsModal"
    title: I18n.tr("Settings", "settings window title")
    minimumSize: fittedMinimumSize(SettingsMetrics.windowMinWidth, SettingsMetrics.windowMinHeight)
    implicitWidth: fittedWidth(SettingsMetrics.windowWidth)
    implicitHeight: fittedHeight(SettingsMetrics.windowHeight)
    visible: false

    onClosed: hide()

    // Hidden has no control to restore a maximized window
    onChromeLayoutChanged: {
        if (chromeLayout === "hidden" && maximized)
            maximized = false;
    }

    onReadyToMapChanged: {
        if (readyToMap)
            visible = true;
    }

    onIsCompactModeChanged: {
        if (isCompactMode)
            menuVisible = contentFocusScope.activePane === "sidebar";
        menuRevealAnimation.stop();
        menuReveal = isCompactMode && menuVisible ? 1 : 0;
    }

    onMenuVisibleChanged: {
        const target = menuVisible ? 1 : 0;
        menuRevealAnimation.stop();
        if (!isCompactMode || !visible || Theme.reduceMotion) {
            menuReveal = target;
            return;
        }
        menuRevealAnimation.to = target;
        menuRevealAnimation.start();
    }

    onCurrentPageChanged: {
        if (isCompactMode)
            menuVisible = false;
    }

    onVisibleChanged: {
        if (!visible) {
            pageHistory = [];
            tabHistory = [];
            forwardHistory = [];
            UsersService.forgetPasswords();
            closingModal();
        } else {
            const revision = contentFocusScope.focusRevision;
            Qt.callLater(() => {
                if (settingsModal.visible && revision === contentFocusScope.focusRevision)
                    settingsModal.focusSearch();
            });
        }
    }

    Connections {
        target: PluginService

        function onPluginListUpdated() {
            if (!settingsModal.isPluginPage)
                return;
            if (PluginService.availablePluginsList.length === 0)
                return;
            if (PluginService.availablePlugins[SettingsTabs.pluginIdOf(settingsModal.currentPage)])
                return;
            settingsModal.setPage("plugins");
        }
    }

    // The printers page is gated on the cups capability, which core only probes once someone subscribes.
    Ref {
        service: CupsService
        active: settingsModal.visible
    }

    LazyLoader {
        id: profileBrowserLoader
        active: false

        FileBrowserModal {
            id: profileBrowserItem

            allowStacking: true
            parentModal: settingsModal
            browserTitle: I18n.tr("Select Profile Image", "profile image file browser title")
            bucket: "profile"
            showHiddenFiles: true
            filters: ["*.jpg", "*.jpeg", "*.png", "*.bmp", "*.gif", "*.webp", "*.jxl", "*.avif", "*.heif", "*.exr", "*.svg"]
            onAccepted: paths => {
                if (settingsModal.profilePickCallback)
                    settingsModal.profilePickCallback(paths[0]);
                else
                    PortalService.setProfileImage(paths[0]);
            }
            onDialogClosed: () => {
                settingsModal.profilePickCallback = null;
                allowStacking = true;
                Qt.callLater(() => profileBrowserLoader.active = false);
            }
        }
    }

    LazyLoader {
        id: wallpaperBrowserLoader
        active: false

        FileBrowserModal {
            id: wallpaperBrowserItem

            allowStacking: true
            parentModal: settingsModal
            browserTitle: I18n.tr("Select Wallpaper", "wallpaper file browser title")
            bucket: "wallpaper"
            showHiddenFiles: true
            filters: WallpaperFormats.nameFilters(true)
            onAccepted: paths => {
                SessionData.applyWallpaperPick("", paths[0]);
            }
            onDialogClosed: () => {
                allowStacking = true;
                Qt.callLater(() => wallpaperBrowserLoader.active = false);
            }
        }
    }

    SettingsPaneNavigation {
        id: contentFocusScope

        sidebar: sidebar
        content: content
        parentModal: settingsModal

        LayoutMirroring.enabled: I18n.isRtl
        LayoutMirroring.childrenInherit: true

        anchors.fill: parent
        focus: true

        Keys.onBackPressed: event => {
            settingsModal.goBack();
            event.accepted = true;
        }

        Rectangle {
            x: sidebar.x
            width: sidebar.width
            height: parent.height
            color: SettingsMetrics.windowSidebarColor
            visible: sidebar.visible && color.a > 0
        }

        Rectangle {
            id: contentBackdrop

            x: contentPane.x
            width: contentPane.width
            height: parent.height
            color: SettingsMetrics.windowPaneColor

            Rectangle {
                anchors.left: parent.left
                width: Theme.layerOutlineWidth
                height: parent.height
                color: Theme.outlineMedium
                visible: width > 0 && !settingsModal.isCompactMode && SettingsMetrics.sidebarTwoTone
            }
        }

        Column {
            anchors.fill: parent
            topPadding: titleBar.fullWidth ? titleBar.height : 0
            spacing: 0

            Item {
                id: readOnlyBanner

                property bool showBanner: (SettingsData.isReadOnly && SettingsData.unsavedUserChanges) || (SessionData._isReadOnly && SessionData._hasUnsavedChanges)

                width: parent.width
                height: showBanner ? bannerContent.implicitHeight + Theme.spacingM * 2 : 0
                visible: showBanner
                clip: true

                Rectangle {
                    anchors.fill: parent
                    anchors.leftMargin: SettingsMetrics.paneMargin
                    anchors.rightMargin: SettingsMetrics.paneMargin
                    radius: SettingsMetrics.paneRadius
                    color: SettingsMetrics.rowColor
                    border.width: Theme.layerOutlineWidth
                    border.color: Theme.outlineMedium
                }

                Behavior on height {
                    NumberAnimation {
                        duration: SettingsMetrics.fadeDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }

                Row {
                    id: bannerContent

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Theme.spacingM
                    anchors.leftMargin: SettingsMetrics.paneMargin + SettingsMetrics.panePadding
                    anchors.rightMargin: SettingsMetrics.paneMargin + SettingsMetrics.panePadding
                    spacing: Theme.spacingM

                    DIcon {
                        name: "info"
                        size: Theme.iconSize
                        color: Theme.warning
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    StyledText {
                        id: bannerText

                        text: I18n.tr("Settings are read-only. Changes will not persist.", "read-only settings warning for NixOS home-manager users")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(SettingsMetrics.bannerTextMinWidth, parent.width - (copySettingsButton.visible ? copySettingsButton.width + Theme.spacingM : 0) - (copySessionButton.visible ? copySessionButton.width + Theme.spacingM : 0) - Theme.spacingM * 2 - Theme.iconSize)
                        wrapMode: Text.WordWrap
                    }

                    DButton {
                        id: copySettingsButton

                        visible: SettingsData.isReadOnly && SettingsData.unsavedUserChanges
                        text: "settings.json"
                        iconName: "content_copy"
                        buttonHeight: Theme.buttonHeightXS
                        horizontalPadding: Theme.spacingM
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: {
                            Quickshell.execDetached(["dms", "cl", "copy", SettingsData.getCurrentSettingsJson()]);
                            ToastService.showInfo(I18n.tr("Copied to clipboard"));
                        }
                    }

                    DButton {
                        id: copySessionButton

                        visible: SessionData._isReadOnly && SessionData._hasUnsavedChanges
                        text: "session.json"
                        iconName: "content_copy"
                        buttonHeight: Theme.buttonHeightXS
                        horizontalPadding: Theme.spacingM
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: {
                            Quickshell.execDetached(["dms", "cl", "copy", SessionData.getCurrentSessionJson()]);
                            ToastService.showInfo(I18n.tr("Copied to clipboard"));
                        }
                    }
                }
            }

            Item {
                id: body

                width: parent.width
                height: parent.height - parent.topPadding - readOnlyBanner.height
                clip: true

                SettingsSidebar {
                    id: sidebar

                    anchors.left: parent.left
                    anchors.leftMargin: settingsModal.isCompactMode ? (settingsModal.menuReveal - 1) * body.width : 0
                    width: settingsModal.isCompactMode ? parent.width : sidebar.implicitWidth
                    parentModal: settingsModal
                    topInset: titleBar.fullWidth ? 0 : SettingsMetrics.paneMargin
                    windowDragControls: settingsModal.chromeLayout !== "integrated" ? windowControls : null
                    windowDoubleClickMaximizes: !settingsModal.closesOnEscape
                    visible: !settingsModal.isCompactMode || settingsModal.menuReveal > 0
                    currentPage: settingsModal.currentPage
                    activeCategoryId: settingsModal.activeCategoryId
                    onPageAnticipated: pageId => content.anticipate(pageId)
                    onPageRequested: pageId => {
                        const from = settingsModal.currentPage;
                        settingsModal.setPage(pageId);
                        if (settingsModal.currentPage !== from)
                            settingsModal.tabHistory = settingsModal.tabHistory.concat([from]);
                        if (settingsModal.isCompactMode)
                            settingsModal.menuVisible = false;
                    }
                }

                Item {
                    id: contentPane
                    enabled: !settingsModal.isCompactMode || !settingsModal.menuVisible

                    x: {
                        if (!settingsModal.isCompactMode)
                            return I18n.isRtl ? 0 : sidebar.width;
                        const offset = settingsModal.menuReveal * body.width;
                        return I18n.isRtl ? -offset : offset;
                    }
                    width: settingsModal.isCompactMode ? body.width : body.width - sidebar.width
                    height: body.height

                    NumberAnimation {
                        id: menuRevealAnimation
                        target: settingsModal
                        property: "menuReveal"
                        duration: SettingsMetrics.pageTransitionDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: SettingsMetrics.pageTransitionCurve
                    }

                    SettingsContent {
                        id: content

                        anchors.fill: parent
                        parentModal: settingsModal
                        currentPage: settingsModal.currentPage
                        dialogHost: dialogOverlay
                        windowButtonsReserve: titleBar.ownsPageHeader ? titleBar.buttonsReserve : 0
                        windowDragControls: titleBar.ownsPageHeader || settingsModal.chromeLayout !== "integrated" ? windowControls : null
                        windowDoubleClickMaximizes: !settingsModal.closesOnEscape
                    }
                }
            }
        }

        DWindowHeader {
            id: titleBar

            readonly property bool shown: settingsModal.chromeLayout === "integrated"
            readonly property bool integrated: !settingsModal.isCompactMode
            readonly property bool ownsPageHeader: shown && integrated && !compositorDecorated
            readonly property bool fullWidth: shown && !integrated

            anchors.right: parent.right
            y: integrated ? readOnlyBanner.height : 0
            width: integrated ? buttonsReserve : parent.width
            visible: fullWidth || ownsPageHeader
            controls: windowControls
            onCloseRequested: settingsModal.hide()
        }

        Item {
            id: dialogOverlay
            anchors.fill: contentBackdrop

            Loader {
                id: colorDialog

                property var source: null
                property bool shown: false
                property Item returnFocusTo: null

                function present(source) {
                    colorDialog.source = source;
                    returnFocusTo = Window.window?.activeFocusItem ?? null;
                    shown = true;
                    if (item)
                        item.present();
                    else
                        active = true;
                }

                function dismiss() {
                    if (!shown)
                        return;
                    shown = false;
                    item.opened = false;
                    source.onColorSelectedCallback = null;
                    const focusItem = returnFocusTo;
                    returnFocusTo = null;
                    if (focusItem?.visible && focusItem.enabled)
                        focusItem.forceActiveFocus(Qt.OtherFocusReason);
                }

                anchors.fill: parent
                z: 1000
                active: false
                onLoaded: item.present()

                sourceComponent: ColorPickerContent {
                    popout: false
                    embedded: false
                    opened: false
                    maximumWidth: Theme.dialogMaxWidth
                    surfaceColor: Theme.hostSurface
                    pickerTitle: colorDialog.source.pickerTitle
                    showSaveButton: typeof colorDialog.source.onColorSelectedCallback === "function"
                    onColorSelected: color => colorDialog.source.colorSelected(color)
                    onCloseRequested: colorDialog.dismiss()
                    onHideRequested: {
                        opened = false;
                        startScreenPick();
                    }
                    onShowRequested: opened = true
                    onActiveChanged: {
                        if (!active && !colorDialog.shown)
                            colorDialog.active = false;
                    }

                    function present() {
                        setColor(colorDialog.source.selectedColor);
                        opened = true;
                        forceActiveFocus();
                        focusInitial();
                    }
                }
            }
        }
    }

    FloatingWindowControls {
        id: windowControls
        targetWindow: settingsModal
    }

    // Handle layout grip, after the resize edges so the top edge under it moves the window instead
    Loader {
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        width: SettingsMetrics.windowGripHitWidth
        height: SettingsMetrics.windowGripHitHeight
        active: settingsModal.chromeLayout === "handle"

        sourceComponent: MouseArea {
            id: grip

            readonly property bool engaged: containsMouse || pressed

            function openMenuFromKeyboard() {
                windowMenu.openAtItem(grip, grip.width / 2, grip.height, true);
            }

            acceptedButtons: Qt.LeftButton | Qt.RightButton
            hoverEnabled: true
            activeFocusOnTab: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            Accessible.role: Accessible.Grip
            Accessible.name: settingsModal.title
            Accessible.focusable: true
            Accessible.onPressAction: openMenuFromKeyboard()
            Keys.onPressed: event => {
                const mods = event.modifiers & ~Qt.KeypadModifier;
                const plain = mods === Qt.NoModifier;
                const opens = (plain && (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Menu)) || (mods === Qt.ShiftModifier && event.key === Qt.Key_F10);
                if (!opens)
                    return;
                openMenuFromKeyboard();
                event.accepted = true;
            }
            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    windowMenu.openAtItem(grip, mouse.x, mouse.y, false);
                    return;
                }
                windowControls.tryStartMove();
            }
            onDoubleClicked: mouse => {
                if (mouse.button === Qt.LeftButton)
                    windowControls.tryToggleMaximize();
            }

            Rectangle {
                anchors.centerIn: parent
                width: grip.engaged ? SettingsMetrics.windowGripActiveWidth : SettingsMetrics.windowGripWidth
                height: SettingsMetrics.windowGripThickness
                radius: Theme.fullRadius(width, height)
                color: grip.engaged ? Theme.surfaceVariantText : Theme.outlineVariant

                FocusRing {
                    visible: grip.activeFocus
                }

                Behavior on width {
                    NumberAnimation {
                        duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveFastSpatial
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                    }
                }

                Behavior on color {
                    ColorAnimation {
                        duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveFastEffects
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                    }
                }
            }

            DContextMenu {
                id: windowMenu

                keyboardNavigable: true
                menuItems: [
                    {
                        "type": "item",
                        "text": settingsModal.maximized ? I18n.tr("Restore") : I18n.tr("Maximize"),
                        "icon": settingsModal.maximized ? "fullscreen_exit" : "fullscreen",
                        "hidden": !windowControls.canMaximize,
                        "action": () => windowControls.tryToggleMaximize()
                    },
                    {
                        "type": "item",
                        "text": I18n.tr("Close"),
                        "icon": "close",
                        "action": () => settingsModal.hide()
                    }
                ]
            }
        }
    }
}
