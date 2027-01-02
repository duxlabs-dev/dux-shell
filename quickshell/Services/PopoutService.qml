pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services

Singleton {
    id: root

    property var controlCenterPopout: null
    property var controlCenterLoader: null
    property var notificationCenterPopout: null
    property var notificationCenterLoader: null
    property var appDrawerPopout: null
    property var appDrawerLoader: null
    property var processListPopout: null
    property var processListPopoutLoader: null
    property var dankDashPopout: null
    property var dankDashPopoutLoader: null
    property var batteryPopout: null
    property var batteryPopoutLoader: null
    property var vpnPopout: null
    property var vpnPopoutLoader: null
    property var colorPickerPopout: null
    property var colorPickerPopoutLoader: null
    property var systemUpdatePopout: null
    property var systemUpdateLoader: null
    property var layoutPopout: null
    property var layoutPopoutLoader: null
    property var clipboardHistoryPopout: null
    property var clipboardHistoryPopoutLoader: null

    property var desktopContextMenu: null
    property var desktopContextMenuLoader: null
    property var settingsModal: null
    property var settingsModalLoader: null
    property var clipboardHistoryModal: null
    property var clipboardHistoryModalLoader: null
    property var dankLauncherV2Modal: null
    property var dankLauncherV2ModalLoader: null
    property var dankIslandRouter: null
    property var dockLauncherHosts: []
    readonly property bool dockLauncherOpen: dockLauncherHosts.some(host => host?.launcherOpen === true)

    function registerDockLauncherHost(host) {
        if (!host || dockLauncherHosts.includes(host))
            return;
        dockLauncherHosts = dockLauncherHosts.concat([host]);
    }

    function unregisterDockLauncherHost(host) {
        if (!host || !dockLauncherHosts.includes(host))
            return;
        dockLauncherHosts = dockLauncherHosts.filter(item => item !== host);
    }

    function dockLauncherHostForScreen(screen) {
        const name = screen?.name ?? "";
        const eligible = dockLauncherHosts.filter(host => host && host.hasApps && host.config?.enabled && !host.usesConnectedFrameChrome && !host.hiddenForFullscreen && !(host.fullscreenOnScreen && !host.usesOverlayLayer && !SettingsData.launcherUseOverlayLayer) && (host.hostWindow?.visible ?? true) && (!name || host.modelData?.name === name));
        if (eligible.length === 0)
            return null;
        return eligible.find(host => host.config.mode !== "taskbar") ?? eligible[0];
    }

    function openDockLauncher(query, mode, screen) {
        const target = screen ?? CompositorService.getFocusedScreen();
        const host = dockLauncherHostForScreen(target);
        if (!host)
            return false;
        for (const other of dockLauncherHosts) {
            if (other !== host && other?.launcherOpen)
                other.closeLauncher();
        }
        return host.openLauncher(query || "", mode || "");
    }

    function toggleDockLauncher(query, mode, screen) {
        const target = screen ?? CompositorService.getFocusedScreen();
        const host = dockLauncherHostForScreen(target);
        if (!host)
            return false;
        if (host.launcherOpen) {
            host.closeLauncher();
            return true;
        }
        return openDockLauncher(query, mode, target);
    }

    function closeDockLauncher() {
        let closed = false;
        for (const host of dockLauncherHosts) {
            if (!host?.launcherOpen)
                continue;
            host.closeLauncher();
            closed = true;
        }
        return closed;
    }
    property var spotlightBarModal: null
    property var spotlightBarModalLoader: null
    property var powerMenuModal: null
    property var powerMenuModalLoader: null
    property var powerMenuPopout: null
    property var powerMenuPopoutLoader: null
    property var profilePickerModal: null
    property var profilePickerModalLoader: null
    property var switchUserModalLoader: null
    property var durationPopout: null
    property var durationPopoutLoader: null
    property var inputMethodPopout: null
    property var inputMethodPopoutLoader: null
    property var processListModal: null
    property var processListModalLoader: null
    property var keybindsModal: null
    property var keybindsModalLoader: null
    property var systemUpdateModal: null
    property var systemUpdateModalLoader: null
    property var colorPickerModal: null
    property var notificationModal: null
    property var wifiPasswordModal: null
    property var wifiPasswordModalLoader: null
    property var wifiQRCodeModal: null
    property var wifiQRCodeModalLoader: null
    property var qrGeneratorModal: null
    property var qrGeneratorModalLoader: null
    property var polkitAuthModal: null
    property var polkitAuthModalLoader: null
    property var bluetoothPairingModal: null
    property var bluetoothPairingModalLoader: null
    property var networkInfoModal: null
    property var windowRuleModalLoader: null
    property var powerProfileModal: null
    property var powerProfileModalLoader: null

    property var notepadSlideouts: []

    property string pendingThemeInstall: ""
    property string pendingPluginInstall: ""
    property string pendingWallpaperInstall: ""

    // Closed surfaces unload after a short grace, so a quick reopen keeps its tree.
    property var _pendingUnloads: ({})

    Timer {
        id: unloadTimer
        interval: Timing.holdMedium
        onTriggered: root._flushPendingUnloads()
    }

    function _scheduleUnload(key) {
        _pendingUnloads[key] = true;
        unloadTimer.restart();
    }

    function _flushPendingUnloads() {
        const keys = Object.keys(_pendingUnloads);
        _pendingUnloads = ({});
        for (let i = 0; i < keys.length; i++) {
            const unload = _deferredUnloaders[keys[i]];
            if (unload)
                unload();
        }
    }

    // Keybinds and IPC can arrive before DMSShell registers its loaders.
    property var _waitingForLoader: ({})

    function _withLoader(loaderName, action) {
        if (root[loaderName]) {
            action();
            return;
        }
        _waitingForLoader[loaderName] = action;
    }

    function _loaderRegistered(loaderName) {
        const action = _waitingForLoader[loaderName];
        if (!action || !root[loaderName])
            return;
        delete _waitingForLoader[loaderName];
        action();
    }

    onSettingsModalLoaderChanged: _loaderRegistered("settingsModalLoader")
    onSpotlightBarModalLoaderChanged: _loaderRegistered("spotlightBarModalLoader")
    onPowerProfileModalLoaderChanged: _loaderRegistered("powerProfileModalLoader")
    onSystemUpdateModalLoaderChanged: _loaderRegistered("systemUpdateModalLoader")
    onProcessListModalLoaderChanged: _loaderRegistered("processListModalLoader")
    onNotepadPopoutLoaderChanged: _loaderRegistered("notepadPopoutLoader")

    function _popoutStillPresented(popout) {
        return !!popout && (popout.shouldBeVisible === true || popout.isClosing === true);
    }

    function _unloadPopoutNow(popoutName, loaderName) {
        const loader = root[loaderName];
        if (!loader)
            return;
        if (_popoutStillPresented(root[popoutName]))
            return;
        root[popoutName] = null;
        loader.active = false;
    }

    readonly property var _deferredUnloaders: ({
            "dankDash": () => _unloadPopoutNow("dankDashPopout", "dankDashPopoutLoader"),
            "controlCenter": () => _unloadPopoutNow("controlCenterPopout", "controlCenterLoader"),
            "notificationCenter": () => _unloadPopoutNow("notificationCenterPopout", "notificationCenterLoader"),
            "appDrawer": () => _unloadPopoutNow("appDrawerPopout", "appDrawerLoader"),
            "processList": () => _unloadPopoutNow("processListPopout", "processListPopoutLoader"),
            "battery": () => _unloadPopoutNow("batteryPopout", "batteryPopoutLoader"),
            "vpn": () => _unloadPopoutNow("vpnPopout", "vpnPopoutLoader"),
            "colorPicker": () => _unloadPopoutNow("colorPickerPopout", "colorPickerPopoutLoader"),
            "powerMenuPopout": () => _unloadPopoutNow("powerMenuPopout", "powerMenuPopoutLoader"),
            "duration": () => _unloadPopoutNow("durationPopout", "durationPopoutLoader"),
            "inputMethod": () => _unloadPopoutNow("inputMethodPopout", "inputMethodPopoutLoader"),
            "systemUpdate": () => _unloadPopoutNow("systemUpdatePopout", "systemUpdateLoader"),
            "layout": () => _unloadPopoutNow("layoutPopout", "layoutPopoutLoader"),
            "clipboardHistory": () => _unloadPopoutNow("clipboardHistoryPopout", "clipboardHistoryPopoutLoader"),
            "settings": () => unloadSettingsNow()
        })

    property var _prewarmed: ({})

    // A hover lands a few hundred ms before the click, so the surface's types load off the open path.
    function prewarm(loader) {
        const source = loader?.source?.toString() ?? "";
        if (!source || loader.item || _prewarmed[source])
            return;
        const url = source.includes("://") ? source : Qt.resolvedUrl("../" + source);
        _prewarmed[source] = Qt.createComponent(url, Component.Asynchronous);
    }

    function desktopMenu() {
        if (desktopContextMenuLoader)
            desktopContextMenuLoader.active = true;
        return desktopContextMenu;
    }

    function setPosition(popout, x, y, width, section, screen) {
        if (popout && popout.setTriggerPosition && arguments.length >= 6) {
            popout.setTriggerPosition(x, y, width, section, screen);
        }
    }

    function _sharedTriggerIsland(screen, activity) {
        const target = screen ?? CompositorService.getFocusedScreen();
        const config = target ? SettingsData.sharedTriggerIslandConfig(target, activity) : null;
        if (!config || dankIslandRouter?.hasHostForScreen?.(target, config.id) !== true)
            return null;
        return {
            screen: target,
            barId: config.id
        };
    }

    function dashIslandActivity(tabId) {
        switch (tabId) {
        case "overview":
            return "home";
        case "media":
        case "wallpaper":
        case "weather":
        case "profiles":
            return tabId;
        default:
            return "";
        }
    }

    function dashRoutesToIsland(tabId, screen) {
        const activity = dashIslandActivity(tabId);
        return activity !== "" && _sharedTriggerIsland(screen, activity) !== null;
    }

    readonly property bool islandControlCenterOpen: dankIslandRouter?.controlCenterOpen ?? false

    function routeToIsland(activityId, screen, shouldToggle, section, barId) {
        if (barId && dankIslandRouter?.hasHostForScreen(screen, barId) !== true)
            return false;
        const shared = barId ? null : _sharedTriggerIsland(screen, activityId);
        if (!barId && !shared)
            return false;
        const targetScreen = shared?.screen ?? screen ?? null;
        const targetBar = barId || shared.barId;
        if (shouldToggle === true)
            return dankIslandRouter.toggleActivity(activityId, targetScreen, section || "", targetBar) === true;
        return dankIslandRouter.openActivity(activityId, targetScreen, section || "", targetBar) === true;
    }

    function closeIslandActivity(activityId) {
        return dankIslandRouter?.closeActivity?.(activityId) === true;
    }

    function openControlCenter(x, y, width, section, screen) {
        if (routeToIsland("controlcenter", screen, false, section))
            return;
        if (controlCenterPopout) {
            setPosition(controlCenterPopout, x, y, width, section, screen);
            controlCenterPopout.open();
        }
    }

    function closeControlCenter() {
        closeIslandActivity("controlcenter");
        controlCenterPopout?.close();
    }

    function unloadControlCenter() {
        _scheduleUnload("controlCenter");
    }

    function toggleControlCenter(x, y, width, section, screen) {
        if (routeToIsland("controlcenter", screen, true, section))
            return;
        if (controlCenterPopout) {
            setPosition(controlCenterPopout, x, y, width, section, screen);
            controlCenterPopout.toggle();
        }
    }

    function openNotificationCenter(x, y, width, section, screen) {
        if (routeToIsland("notificationcenter", screen, false))
            return;
        if (notificationCenterPopout) {
            setPosition(notificationCenterPopout, x, y, width, section, screen);
            notificationCenterPopout.open();
        }
    }

    function closeNotificationCenter() {
        closeIslandActivity("notificationcenter");
        notificationCenterPopout?.close();
    }

    function unloadNotificationCenter() {
        _scheduleUnload("notificationCenter");
    }

    function toggleNotificationCenter(x, y, width, section, screen) {
        if (routeToIsland("notificationcenter", screen, true))
            return;
        if (notificationCenterPopout) {
            setPosition(notificationCenterPopout, x, y, width, section, screen);
            notificationCenterPopout.toggle();
        }
    }

    function openAppDrawer(x, y, width, section, screen) {
        if (appDrawerPopout) {
            setPosition(appDrawerPopout, x, y, width, section, screen);
            appDrawerPopout.open();
        }
    }

    function closeAppDrawer() {
        appDrawerPopout?.close();
    }

    function unloadAppDrawer() {
        _scheduleUnload("appDrawer");
    }

    function toggleAppDrawer(x, y, width, section, screen) {
        if (appDrawerPopout) {
            setPosition(appDrawerPopout, x, y, width, section, screen);
            appDrawerPopout.toggle();
        }
    }

    // An open popout keeps its style, so a toggle closes what is shown.
    function _prepareProcessList(x, y, width, section, screen) {
        if (!processListPopout.shouldBeVisible)
            processListPopout.configure({
                style: "processes"
            });
        setPosition(processListPopout, x, y, width, section, screen);
    }

    function openProcessList(x, y, width, section, screen) {
        if (processListPopout) {
            _prepareProcessList(x, y, width, section, screen);
            processListPopout.open();
        }
    }

    function closeProcessList() {
        processListPopout?.close();
    }

    function unloadProcessListPopout() {
        _scheduleUnload("processList");
    }

    function toggleProcessList(x, y, width, section, screen) {
        if (processListPopout) {
            _prepareProcessList(x, y, width, section, screen);
            processListPopout.toggle();
        }
    }

    property bool _dankDashWantsOpen: false
    property bool _dankDashWantsToggle: false
    property bool _dankDashWantsEdit: false
    property var _dankDashPendingTab: 0
    property real _dankDashPendingX: 0
    property real _dankDashPendingY: 0
    property real _dankDashPendingWidth: 0
    property string _dankDashPendingSection: ""
    property var _dankDashPendingScreen: null
    property bool _dankDashHasPosition: false

    function _storeDankDashPosition(x, y, width, section, screen, hasPos) {
        _dankDashPendingX = x;
        _dankDashPendingY = y;
        _dankDashPendingWidth = width;
        _dankDashPendingSection = section;
        _dankDashPendingScreen = screen;
        _dankDashHasPosition = hasPos;
    }

    function openDankDash(tab, x, y, width, section, screen) {
        _dankDashWantsEdit = false;
        _dankDashPendingTab = tab || 0;
        if (dankDashPopout) {
            if (arguments.length >= 6)
                setPosition(dankDashPopout, x, y, width, section, screen);
            dankDashPopout.requestTab(_dankDashPendingTab);
            dankDashPopout.dashVisible = true;
            return;
        }
        if (!dankDashPopoutLoader)
            return;
        _storeDankDashPosition(x, y, width, section, screen, arguments.length >= 6);
        _dankDashWantsOpen = true;
        _dankDashWantsToggle = false;
        dankDashPopoutLoader.active = true;
    }

    function closeDankDash() {
        _dankDashWantsEdit = false;
        if (dankDashPopout)
            dankDashPopout.dashVisible = false;
        dankIslandRouter?.closeDash?.();
    }

    function toggleDankDash(tab, x, y, width, section, screen) {
        _dankDashWantsEdit = false;
        _dankDashPendingTab = tab || 0;
        if (dankDashPopout) {
            if (arguments.length >= 6)
                setPosition(dankDashPopout, x, y, width, section, screen);
            if (dankDashPopout.dashVisible) {
                dankDashPopout.dashVisible = false;
            } else {
                dankDashPopout.requestTab(_dankDashPendingTab);
                dankDashPopout.dashVisible = true;
            }
            return;
        }
        if (!dankDashPopoutLoader)
            return;
        _storeDankDashPosition(x, y, width, section, screen, arguments.length >= 6);
        _dankDashWantsToggle = true;
        _dankDashWantsOpen = false;
        dankDashPopoutLoader.active = true;
    }

    function _onDankDashPopoutLoaded() {
        if (!dankDashPopout)
            return;

        if (_dankDashWantsEdit) {
            _showDankDashEditor();
            return;
        }

        if (_dankDashHasPosition)
            setPosition(dankDashPopout, _dankDashPendingX, _dankDashPendingY, _dankDashPendingWidth, _dankDashPendingSection, _dankDashPendingScreen);

        if (_dankDashWantsOpen) {
            _dankDashWantsOpen = false;
            dankDashPopout.requestTab(_dankDashPendingTab);
            dankDashPopout.dashVisible = true;
            return;
        }
        if (_dankDashWantsToggle) {
            _dankDashWantsToggle = false;
            if (dankDashPopout.dashVisible) {
                dankDashPopout.dashVisible = false;
            } else {
                dankDashPopout.requestTab(_dankDashPendingTab);
                dankDashPopout.dashVisible = true;
            }
        }
    }

    function openDankDashEditor(tab, screen) {
        const target = screen ?? Quickshell.screens.find(candidate => candidate.name === CompositorService.getFocusedScreenName()) ?? Quickshell.screens[0];
        if (!target || (!dankDashPopout && !dankDashPopoutLoader))
            return;
        closeSettings();
        _dankDashPendingTab = tab;
        _dankDashPendingScreen = target;
        _dankDashHasPosition = false;
        _dankDashWantsOpen = false;
        _dankDashWantsToggle = false;
        _dankDashWantsEdit = true;
        if (dankDashPopout) {
            _showDankDashEditor();
            return;
        }
        dankDashPopoutLoader.active = true;
    }

    function _showDankDashEditor() {
        _dankDashWantsEdit = false;
        const target = _dankDashPendingScreen;
        const anchor = BarWidgetService.naturalPopoutAnchor(target, null, "center");
        dankDashPopout.setTriggerPosition(anchor.trigger.x, anchor.trigger.y, anchor.trigger.width, anchor.section, target, anchor.position, anchor.thickness, anchor.spacing, anchor.config);
        dankDashPopout.requestTab(_dankDashPendingTab);
        dankDashPopout.editMode = true;
        dankDashPopout.dashVisible = true;
    }

    function openBattery(x, y, width, section, screen) {
        if (batteryPopout) {
            setPosition(batteryPopout, x, y, width, section, screen);
            batteryPopout.open();
        }
    }

    function closeBattery() {
        batteryPopout?.close();
    }

    function unloadBattery() {
        _scheduleUnload("battery");
    }

    function toggleBattery(x, y, width, section, screen) {
        if (batteryPopout) {
            setPosition(batteryPopout, x, y, width, section, screen);
            batteryPopout.toggle();
        }
    }

    function openVpn(x, y, width, section, screen) {
        if (vpnPopout) {
            setPosition(vpnPopout, x, y, width, section, screen);
            vpnPopout.open();
        }
    }

    function closeVpn() {
        vpnPopout?.close();
    }

    function unloadVpn() {
        _scheduleUnload("vpn");
    }

    function toggleVpn(x, y, width, section, screen) {
        if (vpnPopout) {
            setPosition(vpnPopout, x, y, width, section, screen);
            vpnPopout.toggle();
        }
    }

    function openSystemUpdate(x, y, width, section, screen) {
        if (systemUpdatePopout) {
            if (arguments.length >= 5)
                setPosition(systemUpdatePopout, x, y, width, section, screen);
            systemUpdatePopout.open();
        }
    }

    function closeSystemUpdate() {
        systemUpdatePopout?.close();
    }

    function unloadSystemUpdate() {
        _scheduleUnload("systemUpdate");
    }

    function toggleSystemUpdate(x, y, width, section, screen) {
        if (systemUpdatePopout) {
            if (arguments.length >= 5)
                setPosition(systemUpdatePopout, x, y, width, section, screen);
            systemUpdatePopout.toggle();
        }
    }

    property bool _settingsWantsOpen: false
    property bool _settingsWantsToggle: false

    property string _settingsPendingTab: ""
    property int _settingsPendingTabIndex: -1

    property double _settingsShownAt: 0

    function _settingsWindowDead() {
        if (!settingsModal?.visible)
            return false;
        // toplevel registration is async; a freshly shown window looks dead
        if (Date.now() - _settingsShownAt < 2000)
            return false;
        const settingsTitle = I18n.tr("Settings", "settings window title");
        for (const toplevel of ToplevelManager.toplevels.values) {
            if (toplevel.title === "Settings" || toplevel.title === settingsTitle)
                return false;
        }
        return true;
    }

    function _rebuildDeadSettings() {
        settingsModal.visible = false;
        settingsModal = null;
        settingsModalLoader.active = false;
        _settingsWantsOpen = true;
        _settingsWantsToggle = false;
        Qt.callLater(() => {
            if (settingsModalLoader)
                settingsModalLoader.activeAsync = true;
        });
    }

    function openSettings() {
        if (settingsModal) {
            if (_settingsWindowDead()) {
                _rebuildDeadSettings();
                return;
            }
            settingsModal.show();
        } else {
            _settingsWantsOpen = true;
            _settingsWantsToggle = false;
            _loadSettings();
        }
    }

    function _loadSettings() {
        _withLoader("settingsModalLoader", () => settingsModalLoader.activeAsync = true);
    }

    property var _settingsReturnOrigin: null
    property var _settingsReturnReopen: null

    Connections {
        target: root.settingsModal
        function onClosingModal() {
            root._restoreSettingsOrigin();
        }
        function onVisibleChanged() {
            if (root.settingsModal?.visible)
                root._settingsShownAt = Date.now();
        }
    }

    function _restoreSettingsOrigin() {
        const origin = _settingsReturnOrigin;
        const reopen = _settingsReturnReopen;
        _settingsReturnOrigin = null;
        _settingsReturnReopen = null;
        if (!origin || !reopen)
            return;
        reopen();
    }

    function openSettingsWithTab(tabName: string, returnOrigin, reopen) {
        _settingsReturnOrigin = returnOrigin ?? null;
        _settingsReturnReopen = reopen ?? null;
        if (settingsModal) {
            if (_settingsWindowDead()) {
                _settingsPendingTab = tabName;
                _rebuildDeadSettings();
                return;
            }
            settingsModal.showWithTabName(tabName);
            return;
        }
        _settingsPendingTab = tabName;
        _settingsWantsOpen = true;
        _settingsWantsToggle = false;
        _loadSettings();
    }

    function openConnectionEditor(uuid: string, title: string) {
        SettingsUiState.selectConnection(uuid, title, "");
        openSettingsWithTab("network_connection");
    }

    function openSettingsWithTabIndex(tabIndex: int) {
        if (settingsModal) {
            if (_settingsWindowDead()) {
                _settingsPendingTabIndex = tabIndex;
                _rebuildDeadSettings();
                return;
            }
            settingsModal.showWithTab(tabIndex);
            return;
        }
        _settingsPendingTabIndex = tabIndex;
        _settingsWantsOpen = true;
        _settingsWantsToggle = false;
        _loadSettings();
    }

    // origin picks the clicked instance when a surface holds several.
    function openBarWidgetSettings(widgetId, barId, origin) {
        const found = !barId && SettingsData.locateBarWidget(widgetId, barId);
        const inBars = found && SettingsData.barDrawsSection(SettingsData.getBarConfig(found.barId), found.section);
        const dock = SettingsData.getDockConfig(barId) ?? (!barId && !inBars ? SettingsData.dockConfigs.find(config => (config.widgets ?? []).some(entry => entry.widgetId === widgetId)) ?? null : null);
        if (dock) {
            const item = dock.widgets.find(entry => entry.widgetId === widgetId && entry.id === origin?.occurrenceId) ?? dock.widgets.find(entry => entry.widgetId === widgetId);
            if (!item) {
                openSettingsWithTab("dock_widgets");
                return;
            }
            const widget = BarWidgetCatalog.get(widgetId);
            SettingsUiState.dockHubSelection = dock.id;
            SettingsUiState.selectedDockId = dock.id;
            SettingsUiState.selectedDockWidgetId = item.id;
            SettingsUiState.selectedWidgetTitle = widget?.text ?? widgetId;
            SettingsUiState.selectedWidgetDescription = widget?.description ?? "";
            SettingsUiState.selectedWidgetIcon = widget?.icon ?? "widgets";
            openSettingsWithTab("bar_widget");
            return;
        }
        const slotted = !!origin && origin.barId === barId && !origin.surface?.islandController;
        const list = slotted ? SettingsData.barSectionWidgets(SettingsData.getBarConfig(barId), origin.section) : [];
        const entry = list[origin?.occurrenceOrder];
        const exact = entry && (typeof entry === "string" ? entry : entry.id) === widgetId;
        const where = exact ? {
            "barId": barId,
            "section": origin.section,
            "index": origin.occurrenceOrder
        } : SettingsData.locateBarWidget(widgetId, barId);
        if (!where || !SettingsData.barDrawsSection(SettingsData.getBarConfig(where.barId), where.section)) {
            if (where)
                SettingsUiState.selectedBarId = where.barId;
            openSettingsWithTab("dankbar_widgets");
            return;
        }
        SettingsUiState.selectBarWidget(widgetId, where);
        openSettingsWithTab("bar_widget");
    }

    function closeSettings() {
        delete _waitingForLoader["settingsModalLoader"];
        _settingsWantsOpen = false;
        _settingsWantsToggle = false;
        _settingsPendingTab = "";
        _settingsPendingTabIndex = -1;
        settingsModal?.hide();
    }

    function toggleSettings() {
        if (settingsModal) {
            settingsModal.toggle();
        } else {
            _settingsWantsToggle = true;
            _settingsWantsOpen = false;
            _loadSettings();
        }
    }

    function toggleSettingsWithTab(tabName: string) {
        if (settingsModal) {
            settingsModal.setPageName(tabName);
            settingsModal.toggle();
            return;
        }
        _settingsPendingTab = tabName;
        _settingsWantsToggle = true;
        _settingsWantsOpen = false;
        _loadSettings();
    }

    function focusOrToggleSettings() {
        if (settingsModal?.visible) {
            const settingsTitle = I18n.tr("Settings", "settings window title");
            for (const toplevel of ToplevelManager.toplevels.values) {
                if (toplevel.title !== "Settings" && toplevel.title !== settingsTitle)
                    continue;
                if (toplevel.activated) {
                    settingsModal.hide();
                    return;
                }
                CompositorService.activateToplevel(toplevel);
                return;
            }
        }
        openSettings();
    }

    function focusOrToggleSettingsWithTab(tabName: string) {
        if (settingsModal?.visible) {
            const settingsTitle = I18n.tr("Settings", "settings window title");
            for (const toplevel of ToplevelManager.toplevels.values) {
                if (toplevel.title !== "Settings" && toplevel.title !== settingsTitle)
                    continue;
                if (toplevel.activated) {
                    settingsModal.hide();
                    return;
                }
                settingsModal.setPageName(tabName);
                CompositorService.activateToplevel(toplevel);
                return;
            }
        }
        openSettingsWithTab(tabName);
    }

    function unloadSettingsNow() {
        if (!settingsModalLoader)
            return;
        if (settingsModal && settingsModal.visible)
            return;
        delete _pendingUnloads["settings"];
        settingsModal = null;
        settingsModalLoader.active = false;
    }

    function _onSettingsModalLoaded() {
        if (_settingsWantsOpen) {
            _settingsWantsOpen = false;
            if (_settingsPendingTabIndex >= 0) {
                settingsModal?.showWithTab(_settingsPendingTabIndex);
                _settingsPendingTabIndex = -1;
            } else if (_settingsPendingTab) {
                settingsModal?.showWithTabName(_settingsPendingTab);
                _settingsPendingTab = "";
            } else {
                settingsModal?.show();
            }
            return;
        }
        if (_settingsWantsToggle) {
            _settingsWantsToggle = false;
            if (_settingsPendingTabIndex >= 0) {
                settingsModal?.setTabIndex(_settingsPendingTabIndex);
                _settingsPendingTabIndex = -1;
            } else if (_settingsPendingTab) {
                settingsModal?.setPageName(_settingsPendingTab);
                _settingsPendingTab = "";
            }
            settingsModal?.toggle();
        }
    }

    function clipboardModal() {
        if (clipboardHistoryModalLoader)
            clipboardHistoryModalLoader.active = true;
        return clipboardHistoryModal;
    }

    function openClipboardHistory() {
        if (routeToIsland("clipboard", null, false))
            return;
        clipboardModal()?.show();
    }

    function closeClipboardHistory() {
        closeIslandActivity("clipboard");
        clipboardHistoryModal?.hide();
    }

    function toggleClipboardHistory() {
        if (clipboardHistoryModal?.shouldBeVisible) {
            clipboardHistoryModal.hide();
            return;
        }
        if (routeToIsland("clipboard", null, true))
            return;
        clipboardModal()?.toggle();
    }

    function unloadClipboardHistoryPopout() {
        _scheduleUnload("clipboardHistory");
    }

    function unloadLayoutPopout() {
        _scheduleUnload("layout");
    }

    property bool _dankLauncherV2WantsOpen: false
    property bool _dankLauncherV2WantsToggle: false
    property string _dankLauncherV2PendingQuery: ""
    property string _dankLauncherV2PendingMode: ""
    property bool _dankLauncherV2TriggerUsesOverlayLayer: false
    property bool _dankLauncherV2EdgeHoverManaged: false

    function _setDankLauncherV2TriggerUsesOverlayLayer(value) {
        _dankLauncherV2TriggerUsesOverlayLayer = value === true;
        // Disable edge-hover by default on every open/toggle path unless explicitly enabled.
        _setDankLauncherV2EdgeHoverManaged(false);
        if (dankLauncherV2Modal)
            dankLauncherV2Modal.triggerUsesOverlayLayer = _dankLauncherV2TriggerUsesOverlayLayer;
    }

    // Set edgeHoverManaged to enable hover retraction for edge-hover triggered launcher sessions.
    function _setDankLauncherV2EdgeHoverManaged(value) {
        _dankLauncherV2EdgeHoverManaged = value === true;
        if (dankLauncherV2Modal)
            dankLauncherV2Modal.edgeHoverManaged = _dankLauncherV2EdgeHoverManaged;
    }

    function _routeSharedLauncher(query, mode, toggle) {
        const screen = CompositorService.getFocusedScreen();
        if (!SettingsData.sharedShortcutsOverridden(screen, "launcher"))
            return false;
        const shared = _sharedTriggerIsland(screen, "launcher");
        if (!shared)
            return false;
        return toggle ? dankIslandRouter.toggleLauncher(query, mode, shared.screen, shared.barId) : dankIslandRouter.openLauncher(query, mode, shared.screen, shared.barId);
    }

    function _loadDankLauncherV2() {
        if (dankLauncherV2ModalLoader)
            dankLauncherV2ModalLoader.active = true;
    }

    onDankLauncherV2ModalLoaderChanged: {
        if (_dankLauncherV2WantsOpen || _dankLauncherV2WantsToggle)
            _loadDankLauncherV2();
    }

    function openDankLauncherV2(triggerUsesOverlayLayer, edgeHoverManaged) {
        if (_routeSharedLauncher("", "", false))
            return;
        _setDankLauncherV2TriggerUsesOverlayLayer(triggerUsesOverlayLayer);
        _setDankLauncherV2EdgeHoverManaged(edgeHoverManaged);
        if (dankLauncherV2Modal) {
            dankLauncherV2Modal.show();
        } else {
            _dankLauncherV2WantsOpen = true;
            _dankLauncherV2WantsToggle = false;
            _loadDankLauncherV2();
        }
    }

    function openDankLauncherV2WithQuery(query: string, triggerUsesOverlayLayer) {
        if (_routeSharedLauncher(query, "", false))
            return;
        _setDankLauncherV2TriggerUsesOverlayLayer(triggerUsesOverlayLayer);
        if (dankLauncherV2Modal) {
            dankLauncherV2Modal.showWithQuery(query);
        } else {
            _dankLauncherV2PendingQuery = query;
            _dankLauncherV2WantsOpen = true;
            _dankLauncherV2WantsToggle = false;
            _loadDankLauncherV2();
        }
    }

    function openDankLauncherV2WithMode(mode: string, triggerUsesOverlayLayer) {
        if (_routeSharedLauncher("", mode, false))
            return;
        _setDankLauncherV2TriggerUsesOverlayLayer(triggerUsesOverlayLayer);
        if (dankLauncherV2Modal) {
            dankLauncherV2Modal.showWithMode(mode);
        } else {
            _dankLauncherV2PendingMode = mode;
            _dankLauncherV2WantsOpen = true;
            _dankLauncherV2WantsToggle = false;
            _loadDankLauncherV2();
        }
    }

    function closeDankLauncherV2() {
        _dankLauncherV2WantsOpen = false;
        _dankLauncherV2WantsToggle = false;
        _dankLauncherV2PendingQuery = "";
        _dankLauncherV2PendingMode = "";
        closeIslandActivity("launcher");
        dankLauncherV2Modal?.hide();
    }

    function unloadDankLauncherV2() {
        if (dankLauncherV2ModalLoader) {
            dankLauncherV2Modal = null;
            dankLauncherV2ModalLoader.active = false;
        }
    }

    function toggleDankLauncherV2(triggerUsesOverlayLayer) {
        if (_routeSharedLauncher("", "", true))
            return;
        _setDankLauncherV2TriggerUsesOverlayLayer(triggerUsesOverlayLayer);
        if (dankLauncherV2Modal) {
            dankLauncherV2Modal.toggle();
        } else {
            _dankLauncherV2WantsToggle = true;
            _dankLauncherV2WantsOpen = false;
            _loadDankLauncherV2();
        }
    }

    function toggleDankLauncherV2WithMode(mode: string, triggerUsesOverlayLayer) {
        if (_routeSharedLauncher("", mode, true))
            return;
        _setDankLauncherV2TriggerUsesOverlayLayer(triggerUsesOverlayLayer);
        if (dankLauncherV2Modal) {
            dankLauncherV2Modal.toggleWithMode(mode);
        } else {
            _dankLauncherV2PendingMode = mode;
            _dankLauncherV2WantsToggle = true;
            _dankLauncherV2WantsOpen = false;
            _loadDankLauncherV2();
        }
    }

    function toggleDankLauncherV2WithQuery(query: string, triggerUsesOverlayLayer) {
        if (_routeSharedLauncher(query, "", true))
            return;
        _setDankLauncherV2TriggerUsesOverlayLayer(triggerUsesOverlayLayer);
        if (dankLauncherV2Modal) {
            dankLauncherV2Modal.toggleWithQuery(query);
        } else {
            _dankLauncherV2PendingQuery = query;
            _dankLauncherV2WantsOpen = true;
            _dankLauncherV2WantsToggle = false;
            _loadDankLauncherV2();
        }
    }

    function _onDankLauncherV2ModalLoaded() {
        if (dankLauncherV2Modal) {
            dankLauncherV2Modal.triggerUsesOverlayLayer = _dankLauncherV2TriggerUsesOverlayLayer;
            dankLauncherV2Modal.edgeHoverManaged = _dankLauncherV2EdgeHoverManaged;
        }
        if (_dankLauncherV2WantsOpen) {
            _dankLauncherV2WantsOpen = false;
            if (_dankLauncherV2PendingQuery) {
                dankLauncherV2Modal?.showWithQuery(_dankLauncherV2PendingQuery);
                _dankLauncherV2PendingQuery = "";
            } else if (_dankLauncherV2PendingMode) {
                dankLauncherV2Modal?.showWithMode(_dankLauncherV2PendingMode);
                _dankLauncherV2PendingMode = "";
            } else {
                dankLauncherV2Modal?.show();
            }
            return;
        }
        if (_dankLauncherV2WantsToggle) {
            _dankLauncherV2WantsToggle = false;
            if (_dankLauncherV2PendingMode) {
                dankLauncherV2Modal?.toggleWithMode(_dankLauncherV2PendingMode);
                _dankLauncherV2PendingMode = "";
            } else {
                dankLauncherV2Modal?.toggle();
            }
        }
    }

    property bool _spotlightBarWantsOpen: false
    property bool _spotlightBarWantsToggle: false
    property string _spotlightBarPendingQuery: ""
    property string _spotlightBarPendingMode: ""

    function openSpotlightBar() {
        if (spotlightBarModal) {
            spotlightBarModal.show();
        } else {
            _spotlightBarWantsOpen = true;
            _spotlightBarWantsToggle = false;
            _withLoader("spotlightBarModalLoader", () => spotlightBarModalLoader.active = true);
        }
    }

    function openSpotlightBarWithQuery(query: string) {
        if (spotlightBarModal) {
            spotlightBarModal.showWithQuery(query);
        } else {
            _spotlightBarPendingQuery = query;
            _spotlightBarWantsOpen = true;
            _spotlightBarWantsToggle = false;
            _withLoader("spotlightBarModalLoader", () => spotlightBarModalLoader.active = true);
        }
    }

    function openSpotlightBarWithMode(mode: string) {
        if (spotlightBarModal) {
            spotlightBarModal.showWithMode(mode);
        } else {
            _spotlightBarPendingMode = mode;
            _spotlightBarWantsOpen = true;
            _spotlightBarWantsToggle = false;
            _withLoader("spotlightBarModalLoader", () => spotlightBarModalLoader.active = true);
        }
    }

    function closeSpotlightBar() {
        delete _waitingForLoader["spotlightBarModalLoader"];
        _spotlightBarWantsOpen = false;
        _spotlightBarWantsToggle = false;
        _spotlightBarPendingQuery = "";
        _spotlightBarPendingMode = "";
        spotlightBarModal?.hide();
    }

    function toggleSpotlightBar() {
        if (spotlightBarModal) {
            spotlightBarModal.toggle();
        } else {
            _spotlightBarWantsToggle = true;
            _spotlightBarWantsOpen = false;
            _withLoader("spotlightBarModalLoader", () => spotlightBarModalLoader.active = true);
        }
    }

    function toggleSpotlightBarWithMode(mode: string) {
        if (spotlightBarModal) {
            spotlightBarModal.toggleWithMode(mode);
        } else {
            _spotlightBarPendingMode = mode;
            _spotlightBarWantsToggle = true;
            _spotlightBarWantsOpen = false;
            _withLoader("spotlightBarModalLoader", () => spotlightBarModalLoader.active = true);
        }
    }

    function toggleSpotlightBarWithQuery(query: string) {
        if (spotlightBarModal) {
            spotlightBarModal.toggleWithQuery(query);
        } else {
            _spotlightBarPendingQuery = query;
            _spotlightBarWantsOpen = true;
            _spotlightBarWantsToggle = false;
            _withLoader("spotlightBarModalLoader", () => spotlightBarModalLoader.active = true);
        }
    }

    function _onSpotlightBarModalLoaded() {
        if (_spotlightBarWantsOpen) {
            _spotlightBarWantsOpen = false;
            if (_spotlightBarPendingQuery) {
                spotlightBarModal?.showWithQuery(_spotlightBarPendingQuery);
                _spotlightBarPendingQuery = "";
            } else if (_spotlightBarPendingMode) {
                spotlightBarModal?.showWithMode(_spotlightBarPendingMode);
                _spotlightBarPendingMode = "";
            } else {
                spotlightBarModal?.show();
            }
            return;
        }
        if (_spotlightBarWantsToggle) {
            _spotlightBarWantsToggle = false;
            if (_spotlightBarPendingMode) {
                spotlightBarModal?.toggleWithMode(_spotlightBarPendingMode);
                _spotlightBarPendingMode = "";
            } else {
                spotlightBarModal?.toggle();
            }
        }
    }

    function _powerMenuModalItem() {
        if (powerMenuModalLoader)
            powerMenuModalLoader.active = true;
        return powerMenuModalLoader?.item ?? powerMenuModal;
    }

    function openPowerMenu() {
        if (routeToIsland("powermenu", null, false))
            return;
        _powerMenuModalItem()?.openCentered();
    }

    function closePowerMenu() {
        closeIslandActivity("powermenu");
        (powerMenuModalLoader?.item ?? powerMenuModal)?.close();
    }

    function togglePowerMenu() {
        const loaded = powerMenuModalLoader?.item ?? powerMenuModal;
        if (loaded?.shouldBeVisible) {
            loaded.close();
            return;
        }
        if (routeToIsland("powermenu", null, true))
            return;
        _powerMenuModalItem()?.openCentered();
    }

    function toggleProfilePicker() {
        const modal = profilePickerModalLoader?.item ?? profilePickerModal;
        if (modal?.shouldBeVisible) {
            modal.close();
            return;
        }
        if (profilePickerModalLoader)
            profilePickerModalLoader.active = true;
        (profilePickerModalLoader?.item ?? profilePickerModal)?.openOn(CompositorService.getFocusedScreen(), SettingsData.configProfilePickerView);
    }

    function openSwitchUser() {
        if (!switchUserModalLoader)
            return;
        switchUserModalLoader.active = true;
        Qt.callLater(() => {
            if (switchUserModalLoader.loadedModal)
                switchUserModalLoader.loadedModal.showFromPowerMenu();
        });
    }

    function openPowerProfileModal() {
        if (powerProfileModal) {
            powerProfileModal.openCentered();
        } else {
            _withLoader("powerProfileModalLoader", () => {
                powerProfileModalLoader.active = true;
                Qt.callLater(() => powerProfileModal?.openCentered());
            });
        }
    }

    function closePowerProfileModal() {
        delete _waitingForLoader["powerProfileModalLoader"];
        powerProfileModal?.close();
    }

    function togglePowerProfileModal() {
        if (powerProfileModal) {
            if (powerProfileModal.shouldBeVisible) {
                powerProfileModal.close();
            } else {
                powerProfileModal.openCentered();
            }
        } else {
            _withLoader("powerProfileModalLoader", () => {
                powerProfileModalLoader.active = true;
                Qt.callLater(() => {
                    if (powerProfileModal) {
                        if (powerProfileModal.shouldBeVisible) {
                            powerProfileModal.close();
                        } else {
                            powerProfileModal.openCentered();
                        }
                    }
                });
            });
        }
    }

    function showProcessListModal(target) {
        const open = () => target ? processListModal?.showPage(target) : processListModal?.show();
        if (processListModal) {
            open();
            return;
        }
        _withLoader("processListModalLoader", () => {
            processListModalLoader.active = true;
            if (processListModal)
                open();
            else
                Qt.callLater(open);
        });
    }

    function hideProcessListModal() {
        delete _waitingForLoader["processListModalLoader"];
        processListModal?.hide();
    }

    function showKeybindsModal() {
        if (keybindsModal) {
            keybindsModal.open();
            return;
        }
        if (!keybindsModalLoader)
            return;
        keybindsModalLoader.active = true;
        Qt.callLater(() => keybindsModal?.open());
    }

    function unloadProcessListModal() {
        if (processListModalLoader) {
            processListModal = null;
            processListModalLoader.active = false;
        }
    }

    function showSystemUpdateModal() {
        if (systemUpdateModal) {
            systemUpdateModal.show();
        } else {
            _withLoader("systemUpdateModalLoader", () => {
                systemUpdateModalLoader.active = true;
                Qt.callLater(() => systemUpdateModal?.show());
            });
        }
    }

    function unloadSystemUpdateModal() {
        if (!systemUpdateModalLoader)
            return;
        systemUpdateModal = null;
        systemUpdateModalLoader.active = false;
    }

    function toggleProcessListModal() {
        if (processListModal) {
            processListModal.toggle();
        } else {
            _withLoader("processListModalLoader", () => {
                processListModalLoader.active = true;
                Qt.callLater(() => processListModal?.show());
            });
        }
    }

    function showColorPicker() {
        colorPickerModal?.show();
    }

    function hideColorPicker() {
        colorPickerModal?.close();
    }

    function unloadColorPicker() {
        _scheduleUnload("colorPicker");
    }

    function unloadPowerMenuPopout() {
        _scheduleUnload("powerMenuPopout");
    }

    function unloadDurationPopout() {
        _scheduleUnload("duration");
    }

    function unloadInputMethodPopout() {
        _scheduleUnload("inputMethod");
    }

    function ensureBluetoothPairingModal() {
        if (bluetoothPairingModal)
            return bluetoothPairingModal;
        if (!bluetoothPairingModalLoader)
            return null;
        bluetoothPairingModalLoader.active = true;
        return bluetoothPairingModalLoader.item;
    }

    function showNotificationModal() {
        notificationModal?.open();
    }

    function hideNotificationModal() {
        notificationModal?.close();
    }

    function showWifiPasswordModal(ssid) {
        if (wifiPasswordModalLoader)
            wifiPasswordModalLoader.active = true;
        if (wifiPasswordModal) {
            wifiPasswordModal.show(ssid);
        } else {
            Qt.callLater(() => wifiPasswordModal?.show(ssid));
        }
    }

    function showWifiQRCodeModal(ssid) {
        if (wifiQRCodeModalLoader)
            wifiQRCodeModalLoader.active = true;
        if (wifiQRCodeModal)
            wifiQRCodeModal.show(ssid);
    }

    function showQRGeneratorModal(initialText) {
        if (qrGeneratorModalLoader)
            qrGeneratorModalLoader.active = true;
        if (qrGeneratorModal)
            qrGeneratorModal.show(initialText || "");
    }

    function showHiddenNetworkModal() {
        if (wifiPasswordModalLoader)
            wifiPasswordModalLoader.active = true;
        if (wifiPasswordModal) {
            wifiPasswordModal.showHidden();
        } else {
            Qt.callLater(() => wifiPasswordModal?.showHidden());
        }
    }

    function hideWifiPasswordModal() {
        wifiPasswordModal?.hide();
    }

    function showNetworkInfoModal() {
        networkInfoModal?.show();
    }

    function hideNetworkInfoModal() {
        networkInfoModal?.close();
    }

    function closeNotepadSlideouts() {
        for (var i = 0; i < notepadSlideouts.length; i++) {
            if (notepadSlideouts[i] && notepadSlideouts[i].isVisible)
                notepadSlideouts[i].hide();
        }
    }

    function notepadSlideoutForFocusedScreen() {
        if (!notepadSlideouts || notepadSlideouts.length === 0)
            return null;
        const focused = BarWidgetService.getFocusedScreenName();
        if (focused) {
            for (var i = 0; i < notepadSlideouts.length; i++) {
                if (notepadSlideouts[i]?.modelData?.name === focused)
                    return notepadSlideouts[i];
            }
        }
        return notepadSlideouts[0];
    }

    function _slideoutForEdge(screen, edge) {
        const screenName = screen?.name ?? "";
        if (!screenName || !notepadSlideouts)
            return null;
        for (let i = 0; i < notepadSlideouts.length; i++) {
            const s = notepadSlideouts[i];
            if (s && s.mappedVisible && s.modelData?.name === screenName && s.slideEdge === edge)
                return s;
        }
        return null;
    }

    function slideoutClearance(screen, edge) {
        return _slideoutForEdge(screen, edge)?.currentClearance ?? 0;
    }

    function slideoutTargetClearance(screen, edge) {
        return _slideoutForEdge(screen, edge)?.targetClearance ?? 0;
    }

    // The remembered mode wins until the user changes the default in settings.
    readonly property string notepadResolvedMode: SessionData.notepadLastMode || SettingsData.notepadDefaultMode

    function openNotepadSlideout() {
        SessionData.setNotepadLastMode("slideout");
        notepadPopout?.hide();
        if (notepadSlideouts.length > 0)
            notepadSlideoutForFocusedScreen()?.show();
        else
            _notepadSlideoutWantsOpen = true;
    }

    property bool _notepadSlideoutWantsOpen: false

    onNotepadSlideoutsChanged: {
        if (!_notepadSlideoutWantsOpen || notepadSlideouts.length === 0)
            return;
        _notepadSlideoutWantsOpen = false;
        notepadSlideoutForFocusedScreen()?.show();
    }

    // Keep the notepad in a single presentation for default modes
    Connections {
        target: SettingsData
        function onNotepadDefaultModeChanged() {
            SessionData.setNotepadLastMode(SettingsData.notepadDefaultMode);
            if (SettingsData.notepadDefaultMode === "popout") {
                var hadSlideout = false;
                for (var i = 0; i < root.notepadSlideouts.length; i++) {
                    if (root.notepadSlideouts[i] && root.notepadSlideouts[i].isVisible) {
                        hadSlideout = true;
                        root.notepadSlideouts[i].hide();
                    }
                }
                if (hadSlideout)
                    root.openNotepadPopout();
            } else if (root.notepadPopout && root.notepadPopout.visible) {
                root.notepadPopout.hide();
                root.openNotepadSlideout();
            }
        }
    }

    function openNotepad() {
        if (notepadResolvedMode === "popout") {
            openNotepadPopout();
            return;
        }
        openNotepadSlideout();
    }

    function closeNotepad() {
        _notepadSlideoutWantsOpen = false;
        delete _waitingForLoader["notepadPopoutLoader"];
        _notepadPopoutWantsOpen = false;
        _notepadPendingOpenFilePath = "";
        if (notepadResolvedMode === "popout") {
            notepadPopout?.hide();
            return;
        }
        if (notepadSlideouts.length > 0) {
            notepadSlideoutForFocusedScreen()?.hide();
        }
    }

    function toggleNotepad() {
        if (notepadResolvedMode === "popout") {
            toggleNotepadPopout();
            return;
        }
        if (notepadSlideouts.length > 0)
            notepadSlideoutForFocusedScreen()?.toggle();
        else
            _notepadSlideoutWantsOpen = true;
    }

    property var notepadPopout: null
    property var notepadPopoutLoader: null
    property bool _notepadPopoutWantsOpen: false
    property string _notepadPendingOpenFilePath: ""

    function openNotepadPopout() {
        SessionData.setNotepadLastMode("popout");
        closeNotepadSlideouts();
        if (notepadPopout) {
            notepadPopout.show();
        } else {
            _notepadPopoutWantsOpen = true;
            _withLoader("notepadPopoutLoader", () => notepadPopoutLoader.active = true);
        }
    }

    function openNotepadPopoutWithFile(path) {
        closeNotepadSlideouts();
        if (notepadPopout) {
            notepadPopout.show();
            notepadPopout.notepad?.openExternalFile(path);
        } else {
            _notepadPendingOpenFilePath = path;
            _notepadPopoutWantsOpen = true;
            _withLoader("notepadPopoutLoader", () => notepadPopoutLoader.active = true);
        }
    }

    function _onNotepadPopoutLoaded() {
        if (_notepadPopoutWantsOpen && notepadPopout) {
            _notepadPopoutWantsOpen = false;
            notepadPopout.show();
            if (_notepadPendingOpenFilePath) {
                const pendingPath = _notepadPendingOpenFilePath;
                _notepadPendingOpenFilePath = "";
                notepadPopout.notepad?.openExternalFile(pendingPath);
            }
        }
    }

    function toggleNotepadPopout() {
        if (notepadPopout) {
            if (!notepadPopout.visible)
                closeNotepadSlideouts();
            notepadPopout.toggle();
        } else {
            openNotepadPopout();
        }
    }
}
