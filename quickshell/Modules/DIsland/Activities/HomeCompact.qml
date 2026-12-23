pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.SystemTray
import qs.Common
import qs.Modules.DBar
import qs.Modules.DBar.Widgets
import qs.Modules.SurfaceWidgets
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import "../../../DCommon/Common/LayoutCodes.js" as LayoutCodes
import "../NotchSplit.js" as NotchSplit

Item {
    id: root

    required property var controller
    required property var systemModel
    property color foreground: Theme.surfaceText
    readonly property color mediumForeground: Theme.withAlpha(root.foreground, Theme.surfaceTextMedium.a)
    readonly property color secondaryForeground: Theme.withAlpha(root.foreground, Theme.surfaceTextSecondary.a)
    readonly property color hoverLayer: Theme.withAlpha(root.foreground, Theme.surfaceTextHover.a)
    readonly property color pressedLayer: Theme.withAlpha(root.foreground, Theme.stateLayerPressed)

    readonly property bool tight: root.controller.homeCompactTight
    readonly property real slotSize: root.tight ? Theme.iconSize : Theme.iconSizeLarge
    readonly property real textSize: root.tight ? Theme.fontSizeSmall : Theme.fontSizeMedium
    readonly property real iconSize: root.textSize + Theme.spacingXS
    readonly property real statusIconSize: root.textSize + Theme.spacingXXS

    Ref {
        service: PrivacyService
    }
    readonly property real groupSpacing: root.controller.homeSlotMargin
    readonly property bool isVertical: root.controller.isVertical
    readonly property string clockDisplay: root.controller.homeClockDisplay
    readonly property real edgePad: Math.max(root.groupSpacing, ((root.isVertical ? root.height - compactColumn.height : root.width - compactRow.width)) / 2)
    readonly property bool weatherSlotEnabled: root.controller.homeWeatherEnabled
    readonly property bool keyboardLayoutSlotEnabled: root.controller.homeLeftGroups.indexOf("keyboardLayout") !== -1 || root.controller.homeRightGroups.indexOf("keyboardLayout") !== -1
    readonly property string keyboardLayoutLabel: KeyboardLayoutService.layoutKnown ? LayoutCodes.layoutCode(KeyboardLayoutService.currentLayout) : ""
    readonly property string brightnessDeviceId: BrightnessService.screenLeadDevice(root.controller.screen)
    readonly property var brightnessDevice: BrightnessService.getCurrentDeviceInfoByName(root.brightnessDeviceId)
    readonly property real brightnessLevel: {
        BrightnessService.brightnessVersion;
        return BrightnessService.getDeviceBrightness(root.brightnessDeviceId);
    }
    readonly property real brightnessMaximum: BrightnessService.brightnessMaximum(root.brightnessDevice)
    readonly property int brightnessPercent: root.brightnessMaximum > 0 ? Math.round(root.brightnessLevel / root.brightnessMaximum * 100) : 0
    readonly property int volumePercent: AudioService.sinkVolumePercent
    readonly property var slots: root.controller.homeEntries.filter(entry => !SettingsData.isIslandHomeGroup(entry.id) || root.groupShown(entry.id))
    readonly property bool hasBarWidgets: root.slots.some(entry => !SettingsData.isIslandHomeGroup(entry.id))
    readonly property real touchpadThreshold: 100
    property real wheelAccumulator: 0
    property bool weatherRefHeld: false
    property bool keyboardLayoutRefHeld: false
    // Same options as the bar's switcher widget
    readonly property var workspaceWidgetData: SettingsData.barWidgetEntry(root.controller.barConfig, "workspaceSwitcher")

    function workspaceOption(key) {
        return SettingsData.widgetOption("workspaceSwitcher", root.workspaceWidgetData, key);
    }

    WorkspaceSwitcherModel {
        id: workspaces

        screenName: root.controller.screen?.name ?? ""
        screen: root.controller.screen
        followFocus: root.workspaceOption("workspaceFollowFocus")
        moveToOutput: root.workspaceOption("workspaceMoveToOutput")
        occupiedOnly: root.workspaceOption("showOccupiedWorkspacesOnly")
        showAllTags: root.workspaceOption("dwlShowAllTags")
        showPadding: root.workspaceOption("showWorkspacePadding")
        paddingCount: root.workspaceOption("workspacePaddingCount")
        showSpecial: root.workspaceOption("showSpecialWorkspaces")
        showEmpty: root.workspaceOption("showEmptyWorkspaces")
        reverseScrolling: root.workspaceOption("reverseScrolling")
    }

    readonly property bool traySlotEnabled: (root.controller.homeLeftGroups.indexOf("tray") !== -1 || root.controller.homeRightGroups.indexOf("tray") !== -1)
    readonly property var allTrayItems: traySlotEnabled ? TrayMenuManager.filterHidden(SystemTray.items.values) : []
    readonly property var allSortedTrayItems: TrayMenuManager.sortByPreferredOrder(allTrayItems, SessionData.trayItemOrder)
    // Same options as the bar's tray widget (a satellite entry on island bars)
    readonly property var trayWidgetData: SettingsData.barWidgetEntry(root.controller.barConfig, "systemTray")
    readonly property var visibleSortedTrayItems: allSortedTrayItems.filter(item => !SessionData.isHiddenTrayId(TrayMenuManager.getTrayItemKey(item)))
    readonly property int trayVisibleLimit: {
        const shown = root.visibleSortedTrayItems.length;
        if (!SettingsData.widgetOption("systemTray", root.trayWidgetData, "trayAutoOverflow"))
            return shown;
        const limit = Number(SettingsData.widgetOption("systemTray", root.trayWidgetData, "trayMaxVisibleItems") || 0);
        return limit > 0 ? Math.max(1, Math.min(shown, limit)) : shown;
    }
    readonly property var visibleTrayItems: visibleSortedTrayItems.slice(0, trayVisibleLimit)
    readonly property var autoOverflowTrayItems: visibleSortedTrayItems.slice(trayVisibleLimit)
    readonly property var hiddenTrayItems: allSortedTrayItems.filter(item => !root.visibleTrayItems.includes(item))

    function isManualHiddenTrayItem(item) {
        return SessionData.isHiddenTrayId(TrayMenuManager.getTrayItemKey(item));
    }

    function isAutoOverflowTrayItem(item) {
        return root.autoOverflowTrayItems.includes(item);
    }

    function promoteTrayItemToBar(item) {
        const key = TrayMenuManager.getTrayItemKey(item);
        if (!key)
            return;
        if (SessionData.isHiddenTrayId(key)) {
            SessionData.showTrayId(key);
            return;
        }
        const order = root.allSortedTrayItems.map(entry => TrayMenuManager.getTrayItemKey(entry));
        const from = order.indexOf(key);
        if (from < 0)
            return;
        order.splice(from, 1);
        order.splice(Math.max(0, Math.min(root.trayVisibleLimit - 1, order.length)), 0, key);
        SessionData.setTrayItemOrder(order);
    }

    property int trayDraggedIndex: -1
    property int trayDropTargetIndex: -1
    property bool suppressTrayShiftAnimation: false

    function beginTrayDrag(visualIndex) {
        root.trayDraggedIndex = visualIndex;
        root.trayDropTargetIndex = visualIndex;
    }

    function updateTrayDrag(axisOffset, visualIndex, itemSize) {
        const slotOffset = Math.round(axisOffset / itemSize);
        const visualTargetIndex = Math.max(0, Math.min(root.visibleTrayItems.length - 1, visualIndex + slotOffset));
        if (visualTargetIndex !== root.trayDropTargetIndex)
            root.trayDropTargetIndex = visualTargetIndex;
    }

    function finishTrayDrag() {
        const fromIdx = root.trayDraggedIndex;
        const toIdx = root.trayDropTargetIndex;
        root.trayDraggedIndex = -1;
        root.trayDropTargetIndex = -1;

        const didReorder = toIdx >= 0 && fromIdx >= 0 && toIdx !== fromIdx;
        if (didReorder) {
            const fromItem = root.visibleTrayItems[fromIdx];
            const toItem = root.visibleTrayItems[toIdx];
            const fromKey = TrayMenuManager.getTrayItemKey(fromItem);
            const toKey = TrayMenuManager.getTrayItemKey(toItem);
            const allKeys = root.allSortedTrayItems.map(item => TrayMenuManager.getTrayItemKey(item));
            const nextOrder = TrayMenuManager.reorderItemKeys(allKeys, fromKey, toKey);
            if (nextOrder) {
                root.suppressTrayShiftAnimation = true;
                SessionData.setTrayItemOrder(nextOrder);
                Qt.callLater(() => root.suppressTrayShiftAnimation = false);
            }
        }
        return didReorder;
    }

    Connections {
        target: TrayMenuManager
        enabled: root.traySlotEnabled

        function onOpenTrayMenuRequested() {
            Qt.callLater(() => {
                const screen = root.controller.screen;
                const request = TrayMenuManager.claimMenuRequest(screen?.name);
                if (!request)
                    return;

                const item = TrayMenuManager.findTrayItem(request.itemId);
                if (!item || !item.hasMenu || !root.trayContextMenu)
                    return;

                const edge = root.controller.edge;
                let targetX = 0;
                let targetY = 0;
                if (edge === "bottom" || edge === "top") {
                    targetX = root.screenPosAt(root, root.width / 2, 0).x;
                    targetY = root.islandEdgeCoord();
                } else {
                    targetX = root.islandEdgeCoord();
                    targetY = root.screenPosAt(root, 0, root.height / 2).y;
                }

                root.trayContextMenu.openFor(item, targetX, targetY, screen, edge);
            });
        }
    }

    // The island sits inside a host window, so mapToGlobal is window-relative, not screen space.
    function screenPosAt(item, x, y) {
        const p = item.mapToItem(null, x, y);
        return Qt.point(p.x + root.controller.sectionOriginX, p.y + root.controller.sectionOriginY);
    }

    function islandEdgeCoord() {
        const edge = root.controller.edge;
        switch (edge) {
        case "bottom":
            return root.screenPosAt(root, 0, 0).y;
        case "top":
            return root.screenPosAt(root, 0, root.height).y;
        case "left":
            return root.screenPosAt(root, root.width, 0).x;
        case "right":
            return root.screenPosAt(root, 0, 0).x;
        }
        return 0;
    }

    function trayIconSourceFor(trayItem) {
        return TrayMenuManager.iconSourceFor(trayItem);
    }

    function groupShown(id) {
        switch (id) {
        case "weather":
            return root.controller.homeWeatherEnabled && WeatherService.weather.available;
        case "notifications":
            return root.controller.homeNotificationBadge;
        case "volume":
            return !!AudioService.sink?.audio;
        case "brightness":
            return BrightnessService.brightnessAvailable && !!root.brightnessDevice;
        case "privacy":
            return PrivacyService.anyPrivacyActive;
        case "workspaces":
            return workspaces.available;
        case "keyboardLayout":
            return KeyboardLayoutService.available && KeyboardLayoutService.layoutKnown;
        case "tray":
            return root.visibleTrayItems.length > 0 || root.hiddenTrayItems.length > 0;
        }
        return true;
    }

    function wheelDirection(delta) {
        const isMouseWheel = Math.abs(delta) >= 120 && Math.abs(delta) % 120 === 0;
        if (isMouseWheel)
            return delta > 0 ? 1 : -1;
        root.wheelAccumulator += delta;
        if (Math.abs(root.wheelAccumulator) < root.touchpadThreshold)
            return 0;
        const direction = root.wheelAccumulator > 0 ? 1 : -1;
        root.wheelAccumulator = 0;
        return direction;
    }

    function activateGroup(groupId) {
        switch (groupId) {
        case "media":
            if (root.controller.mediaAvailable) {
                root.controller.requestActivity("media", true, true);
                return;
            }
            root.controller.requestLauncher("", "", false);
            return;
        case "weather":
            root.controller.requestWeather(false);
            return;
        case "notifications":
            root.controller.requestNotificationCenter(false);
            return;
        case "volume":
        case "brightness":
            root.systemModel.open(groupId);
            return;
        case "privacy":
            root.controller.requestControlCenter("audioInput", false);
            return;
        case "keyboardLayout":
            KeyboardLayoutService.cycle();
            return;
        }
        root.controller.requestControlCenter("", false);
    }

    function adjustSystemLevel(activityId, delta) {
        const direction = root.wheelDirection(delta);
        if (direction === 0)
            return;
        switch (activityId) {
        case "volume":
            root.adjustVolume(direction);
            return;
        case "brightness":
            root.adjustBrightness(direction);
            return;
        }
    }

    function adjustVolume(direction) {
        if (!AudioService.sink?.audio)
            return;
        SessionData.suppressOSDTemporarily();
        AudioService.adjustDefaultSinkVolume(AudioService.wheelVolumeStep, direction);
        AudioService.playVolumeChangeSoundIfEnabled();
    }

    function adjustBrightness(direction) {
        if (!root.brightnessDevice)
            return;
        SessionData.suppressOSDTemporarily();
        const next = Math.max(BrightnessService.brightnessMinimum(root.brightnessDevice), Math.min(root.brightnessMaximum, root.brightnessLevel + direction * 5));
        BrightnessService.setGroupBrightness(next, BrightnessService.screenTargets(root.controller.screen), true);
    }

    function connectivityIconName(type) {
        if (type === "wifi") {
            if (!NetworkService.wifiAvailable || !NetworkService.networkAvailable)
                return "wifi_off";
            if (NetworkService.wifiToggling)
                return "sync";
            if (!NetworkService.wifiEnabled)
                return "wifi_off";
            return NetworkService.wifiSignalIcon;
        }

        if (!BluetoothService.available)
            return "bluetooth_disabled";
        return BluetoothService.connected ? "bluetooth_connected" : "bluetooth";
    }

    function connectivityIconColor(type) {
        if (type === "wifi") {
            if (!NetworkService.wifiAvailable || !NetworkService.networkAvailable)
                return root.mediumForeground;
            if (NetworkService.wifiToggling || NetworkService.isWifiConnecting || NetworkService.wifiConnected)
                return Theme.widgetActiveIconColor;
            if (!NetworkService.wifiEnabled)
                return root.mediumForeground;
            return root.foreground;
        }

        if (!BluetoothService.available || !BluetoothService.enabled)
            return root.mediumForeground;
        return (BluetoothService.connected || BluetoothService.connecting) ? Theme.widgetActiveIconColor : root.foreground;
    }

    function connectivityIconOpacity(type) {
        if (type === "wifi")
            return NetworkService.wifiAvailable && NetworkService.networkAvailable && (NetworkService.wifiEnabled || NetworkService.wifiToggling) ? 1 : 0.5;
        return BluetoothService.available && BluetoothService.enabled ? 1 : 0.5;
    }

    function connectivityBusy(type) {
        return type === "wifi" ? (NetworkService.wifiToggling || NetworkService.isWifiConnecting) : BluetoothService.connecting;
    }

    function toggleConnectivity(type) {
        if (type === "wifi") {
            if (!NetworkService.wifiAvailable || !NetworkService.networkAvailable || NetworkService.wifiToggling || NetworkService.isWifiConnecting)
                return;
            NetworkService.toggleWifiRadio();
            return;
        }

        if (!BluetoothService.available || BluetoothService.connecting)
            return;
        BluetoothService.toggleBluetooth();
    }

    function syncWeatherRef(wanted) {
        if (wanted === weatherRefHeld)
            return;
        weatherRefHeld = wanted;
        if (wanted) {
            WeatherService.addRef();
            return;
        }
        WeatherService.removeRef();
    }

    // Hidden, the Grids count no visible children and collapse to one column, so the face reports once shown.
    function pushMeasuredLength() {
        if (!root.visible)
            return;
        root.controller.setHomeContentLength(root.isVertical ? compactColumn.implicitHeight : compactRow.implicitWidth);
    }

    function cellAt(index: int): var {
        return slotRepeater.itemAt(index);
    }

    // itemAt is not a binding dependency, so delegate churn bumps this instead.
    property int cellRevision: 0
    // Planned on unsplit widths, so opening the gap never moves the split.
    readonly property var splitPlan: {
        if (root.isVertical || root.controller.notchGap <= 0)
            return null;
        root.cellRevision;
        const cells = [];
        for (let i = 0; i < slotRepeater.count; i++) {
            const cell = root.cellAt(i);
            if (!cell?.shown)
                continue;
            const clock = cell.clock?.splittable ? cell.clock : null;
            cells.push({
                index: i,
                width: cell.baseWidth,
                lead: clock ? clock.leadWidth : -1,
                trail: clock ? clock.trailWidth : -1
            });
        }
        return NotchSplit.plan(cells, root.groupSpacing, root.controller.alongOffset - (root.controller.hardwareNotch?.along ?? 0));
    }
    readonly property real boundaryGap: Math.max(0, root.controller.notchGap - root.groupSpacing)
    readonly property real clockGap: Math.max(0, root.controller.notchGap - Theme.spacingS * 2)
    readonly property int splitIndex: root.splitPlan?.index ?? -1
    readonly property bool splitInside: root.splitPlan?.inside ?? false
    readonly property real splitOffset: {
        if (root.splitIndex < 0)
            return NaN;
        root.cellRevision;
        const cell = root.cellAt(root.splitIndex);
        if (!cell)
            return NaN;
        const centre = root.splitInside ? cell.x + (cell.clock?.splitCentre ?? 0) : cell.x + (cell.spacer - root.groupSpacing) / 2;
        return Math.round(centre - compactRow.width / 2);
    }
    function pushSplit() {
        if (root.visible)
            root.controller.setFaceSplit("home", root.splitOffset);
    }
    onSplitOffsetChanged: root.pushSplit()
    onVisibleChanged: {
        root.pushMeasuredLength();
        root.pushSplit();
    }

    function syncKeyboardLayoutRef(wanted) {
        if (wanted === keyboardLayoutRefHeld)
            return;
        keyboardLayoutRefHeld = wanted;
        KeyboardLayoutService.consumers += wanted ? 1 : -1;
    }

    onWeatherSlotEnabledChanged: root.syncWeatherRef(root.weatherSlotEnabled)
    onKeyboardLayoutSlotEnabledChanged: root.syncKeyboardLayoutRef(root.keyboardLayoutSlotEnabled)
    onIsVerticalChanged: root.pushMeasuredLength()
    onVisibleTrayItemsChanged: root.pushMeasuredLength()
    Component.onCompleted: {
        root.syncWeatherRef(root.weatherSlotEnabled);
        root.syncKeyboardLayoutRef(root.keyboardLayoutSlotEnabled);
        root.pushMeasuredLength();
        root.pushSplit();
    }
    Component.onDestruction: {
        root.syncWeatherRef(false);
        root.syncKeyboardLayoutRef(false);
    }

    component IslandClock: ClockContent {
        vertical: root.isVertical
        displayMode: root.clockDisplay
        dateFormat: root.controller.homeClockDateFormat
        fontSize: root.textSize
        availableWidth: root.width
        textColor: root.foreground
        dateColor: root.mediumForeground
        separatorColor: Theme.primary
    }

    component ConnectivityIcon: Item {
        id: connectivityIcon

        required property string type

        width: root.iconSize
        height: root.iconSize
        opacity: root.connectivityIconOpacity(connectivityIcon.type)

        DIcon {
            id: connectivityGlyph

            anchors.centerIn: parent
            name: root.connectivityIconName(connectivityIcon.type)
            size: root.statusIconSize
            color: root.connectivityIconColor(connectivityIcon.type)

            DBlink {
                target: connectivityGlyph
                running: connectivityIcon.visible && root.connectivityBusy(connectivityIcon.type)
            }
        }
    }

    component PrivacyIcon: DIcon {
        required property bool active

        visible: active
        size: root.statusIconSize
        color: Theme.error
        filled: true
    }

    component GroupHoverArea: IslandSlotHoverArea {
        id: slotArea

        required property var group

        enabled: !group.isClock
        controller: root.controller
        acceptedButtons: group.isTray ? Qt.NoButton : (Qt.LeftButton | Qt.MiddleButton)

        function connectivityTypeAt(event) {
            const clickPos = group.vertical ? event.y : event.x;
            const groupMid = group.leadPad + (group.vertical ? group.height : group.width) / 2;
            return clickPos < groupMid ? "wifi" : "bluetooth";
        }

        onClicked: event => {
            if (event.button === Qt.MiddleButton) {
                if (group.usesConnectivity)
                    root.toggleConnectivity(connectivityTypeAt(event));
                if (group.isPrivacy && PrivacyService.microphoneActive && AudioService.source?.audio) {
                    SessionData.suppressOSDTemporarily();
                    AudioService.toggleMicMute();
                }
                if (group.isMedia && root.controller.mediaAvailable && MprisController.activePlayer?.canTogglePlaying) {
                    SessionData.suppressOSDTemporarily();
                    MprisController.activePlayer.togglePlaying();
                }
                if (group.isVolume && AudioService.sink?.audio) {
                    SessionData.suppressOSDTemporarily();
                    AudioService.toggleMute();
                }
                if (group.isWorkspaces)
                    workspaces.secondaryAction(null);
                return;
            }
            if (group.isWorkspaces) {
                const pager = group.pager;
                if (!pager)
                    return;
                const point = pager.mapFromItem(slotArea, event.x, event.y);
                workspaces.switchTo(pager.entryAt(point.x, point.y));
                return;
            }
            root.activateGroup(group.groupId);
        }
        onWheel: wheel => {
            if (group.isWorkspaces) {
                workspaces.handleWheel(wheel);
                wheel.accepted = true;
                return;
            }
            // A connected onWheel accepts by default; hand the rest to the bar's workspace scroll.
            if (!group.isVolume && !group.isBrightness) {
                wheel.accepted = false;
                return;
            }
            root.adjustSystemLevel(group.groupId, wheel.angleDelta.y || wheel.angleDelta.x);
            wheel.accepted = true;
        }
    }

    component HomeGroup: Item {
        id: group

        required property string groupId
        required property int slotIndex

        readonly property bool vertical: root.isVertical
        readonly property real leadPad: group.slotIndex === 0 ? root.edgePad : root.groupSpacing / 2
        readonly property real trailPad: group.slotIndex === root.slots.length - 1 ? root.edgePad : root.groupSpacing / 2
        readonly property bool isClock: group.groupId === "clock"
        readonly property bool isMedia: group.groupId === "media"
        readonly property bool isWeather: group.groupId === "weather"
        readonly property bool isStatus: group.groupId === "status"
        readonly property bool isNotifications: group.groupId === "notifications"
        readonly property bool isVolume: group.groupId === "volume"
        readonly property bool isBrightness: group.groupId === "brightness"
        readonly property bool isPrivacy: group.groupId === "privacy"
        readonly property bool isKeyboardLayout: group.groupId === "keyboardLayout"
        readonly property bool isWorkspaces: group.groupId === "workspaces"
        readonly property bool isTray: group.groupId === "tray"
        readonly property bool isSystemLevel: group.isVolume || group.isBrightness
        readonly property var pager: pagerLoader.item
        readonly property bool usesConnectivity: group.isStatus && root.controller.homeStatusContent === "connectivity"
        readonly property bool usesBattery: group.isStatus && !group.usesConnectivity && BatteryService.batteryAvailable
        readonly property bool iconOnly: group.isMedia || (group.isStatus && !group.usesBattery && !group.usesConnectivity)
        readonly property string levelDisplay: group.isVolume ? root.controller.homeVolumeDisplay : root.controller.homeBrightnessDisplay
        readonly property int levelPercent: group.isVolume ? root.volumePercent : root.brightnessPercent
        readonly property string levelReserve: group.isVolume ? String(AudioService.sinkMaxVolume) : "100"
        readonly property var clock: clockLoader.item
        readonly property real baseWidth: group.clock ? group.clock.unsplitWidth : group.width

        width: group.vertical ? root.width : (group.iconOnly ? root.iconSize : content.implicitWidth)
        height: group.vertical ? content.implicitHeight : root.slotSize

        GroupHoverArea {
            id: groupArea

            group: group
            anchors.verticalCenter: group.vertical ? undefined : parent.verticalCenter
            anchors.horizontalCenter: group.vertical ? parent.horizontalCenter : undefined
            x: group.vertical ? 0 : -group.leadPad
            y: group.vertical ? -group.leadPad : 0
            width: group.vertical ? root.width : parent.width + group.leadPad + group.trailPad
            height: group.vertical ? parent.height + group.leadPad + group.trailPad : root.height
        }

        Rectangle {
            anchors.centerIn: parent
            width: group.vertical ? root.slotSize : parent.width + Theme.spacingS
            height: group.vertical ? parent.height + Theme.spacingXS : root.slotSize
            radius: group.vertical ? Theme.cornerRadius : Theme.fullRadius(width, height)
            color: groupArea.containsMouse ? root.hoverLayer : "transparent"
            visible: !group.isClock && !group.isTray && (group.vertical || !group.usesBattery)
        }

        Grid {
            id: content

            anchors.centerIn: parent
            columns: group.vertical ? 1 : Math.max(1, content.visibleChildren.length)
            spacing: group.vertical ? 0 : Theme.spacingXXS
            horizontalItemAlignment: Grid.AlignHCenter
            verticalItemAlignment: Grid.AlignVCenter

            Loader {
                id: clockLoader
                active: group.isClock
                visible: active
                sourceComponent: IslandClock {
                    splitGap: root.splitInside && root.splitIndex === group.slotIndex ? root.clockGap : 0
                }
            }

            Loader {
                id: pagerLoader

                active: group.isWorkspaces
                visible: active
                sourceComponent: WorkspacePager {
                    model: workspaces
                    vertical: group.vertical
                    dotSize: Math.round(root.iconSize / 2)
                    occupiedColor: root.mediumForeground
                    emptyColor: Theme.withAlpha(root.foreground, Theme.surfaceTextAlpha.a)
                }
            }

            AudioVisualization {
                width: root.iconSize + Theme.spacingXS
                height: width
                maxBarHeight: Math.max(3, height - 2)
                idleIconName: "graphic_eq"
                visible: group.isMedia && root.controller.mediaAvailable
            }

            DIcon {
                visible: group.isMedia && !root.controller.mediaAvailable
                name: "search"
                size: root.iconSize
                color: root.mediumForeground
            }

            DIcon {
                visible: group.isWeather
                name: WeatherService.getWeatherIcon(WeatherService.weather.wCode)
                size: root.statusIconSize
                color: root.secondaryForeground
            }

            StyledText {
                visible: group.isWeather
                text: WeatherService.currentTempText()
                color: root.secondaryForeground
                font.pixelSize: root.textSize
            }

            DIcon {
                visible: group.isNotifications
                name: "notifications"
                size: root.statusIconSize
                color: Theme.secondary
            }

            StyledText {
                visible: group.isNotifications
                text: root.controller.unreadNotificationCount
                color: root.secondaryForeground
                font.pixelSize: root.textSize
            }

            NumericText {
                visible: group.isKeyboardLayout
                text: root.keyboardLayoutLabel
                color: root.secondaryForeground
                font.pixelSize: root.textSize
            }

            DIcon {
                visible: group.isSystemLevel && (group.vertical || group.levelDisplay !== "percentage")
                name: group.isVolume ? AudioService.sinkVolumeIconName : BrightnessService.brightnessIconName(root.brightnessDevice, root.brightnessLevel)
                size: root.statusIconSize
                color: root.secondaryForeground
            }

            NumericText {
                visible: group.isSystemLevel && group.levelDisplay !== "icon"
                text: group.vertical ? group.levelPercent : group.levelPercent + "%"
                reserveText: group.vertical ? group.levelReserve : group.levelReserve + "%"
                // At the pill's end, the unused reserve goes inside so the edge gap stays even.
                horizontalAlignment: group.vertical || root.slots.length === 1 ? Text.AlignHCenter : group.slotIndex === root.slots.length - 1 ? Text.AlignRight : group.slotIndex === 0 ? Text.AlignLeft : Text.AlignHCenter
                color: root.secondaryForeground
                font.pixelSize: root.textSize
            }

            BatteryMeter {
                visible: group.usesBattery
                vertical: group.vertical
                thickness: root.statusIconSize
                fontSize: root.textSize
                hovered: groupArea.containsMouse
                meterStyle: root.controller.batteryStyle
                colorMode: root.controller.barConfig?.batteryColorMode ?? SettingsData.barConfigDefault("batteryColorMode")
                foreground: root.foreground
            }

            Grid {
                visible: group.usesConnectivity
                columns: group.vertical ? 1 : 2
                spacing: Theme.spacingXXS

                ConnectivityIcon {
                    type: "wifi"
                }

                ConnectivityIcon {
                    type: "bluetooth"
                }
            }

            Grid {
                visible: group.isPrivacy
                columns: group.vertical ? 1 : 3
                spacing: Theme.spacingXXS

                PrivacyIcon {
                    // Same muted check as the bar's PrivacyIndicator
                    name: {
                        const sourceAudio = AudioService.source?.audio;
                        const muted = !sourceAudio || sourceAudio.muted || sourceAudio.volume === 0.0;
                        return muted ? "mic_off" : "mic";
                    }
                    active: PrivacyService.microphoneActive
                }

                PrivacyIcon {
                    name: "camera_video"
                    active: PrivacyService.cameraActive
                }

                PrivacyIcon {
                    name: "screen_share"
                    active: PrivacyService.screensharingActive
                }
            }

            DIcon {
                visible: group.isStatus && !group.usesBattery && !group.usesConnectivity
                name: "tune"
                size: root.iconSize
                color: root.foreground
            }

            Repeater {
                model: group.isTray ? root.visibleTrayItems : []

                Item {
                    id: trayItemRoot

                    required property var modelData
                    required property int index
                    readonly property var trayItem: modelData
                    property bool hovered: false

                    readonly property real itemStep: (group.vertical ? height : width) + content.spacing
                    property real shiftOffset: TrayMenuManager.dragShiftOffset(index, root.trayDraggedIndex, root.trayDropTargetIndex, itemStep)

                    width: group.vertical ? root.slotSize : (root.iconSize + Theme.spacingXS)
                    height: group.vertical ? (root.iconSize + Theme.spacingXS) : root.slotSize
                    z: dragHandler.dragging ? 100 : 0

                    transform: Translate {
                        x: !group.vertical ? trayItemRoot.shiftOffset : 0
                        y: group.vertical ? trayItemRoot.shiftOffset : 0
                        Behavior on x {
                            enabled: !root.suppressTrayShiftAnimation && !group.vertical
                            NumberAnimation {
                                duration: Theme.expressiveDurations.expressiveFastSpatial
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                            }
                        }
                        Behavior on y {
                            enabled: !root.suppressTrayShiftAnimation && group.vertical
                            NumberAnimation {
                                duration: Theme.expressiveDurations.expressiveFastSpatial
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
                            }
                        }
                    }

                    Item {
                        id: visualContent
                        anchors.fill: parent

                        transform: Translate {
                            x: dragHandler.dragging && !group.vertical ? dragHandler.dragAxisOffset : 0
                            y: dragHandler.dragging && group.vertical ? dragHandler.dragAxisOffset : 0
                        }

                        Rectangle {
                            id: trayHighlightBg
                            anchors.fill: parent
                            radius: Theme.fullRadius(width, height)
                            color: trayMouseArea.pressed ? root.pressedLayer : (trayItemRoot.hovered ? root.hoverLayer : "transparent")
                            border.width: dragHandler.dragging ? Theme.outlineWidthFocused : 0
                            border.color: Theme.primary
                            opacity: dragHandler.dragging ? 0.8 : 1.0
                        }

                        TrayItemIcon {
                            anchors.centerIn: parent
                            trayItem: trayItemRoot.trayItem
                            source: root.trayIconSourceFor(trayItemRoot.trayItem)
                            iconSize: root.statusIconSize
                            iconColor: root.foreground
                            fallbackTextColor: root.secondaryForeground
                        }
                    }

                    Item {
                        id: dragHandler
                        anchors.fill: parent
                        property bool dragInitiated: false
                        property bool dragging: false
                        property bool wasDragging: false
                        property point dragStartPos: Qt.point(0, 0)
                        property real dragAxisOffset: 0
                    }

                    MouseArea {
                        id: trayMouseArea
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: dragHandler.dragging ? Qt.DragMoveCursor : Qt.PointingHandCursor

                        onContainsMouseChanged: {
                            trayItemRoot.hovered = containsMouse;
                            if (containsMouse) {
                                root.controller.slotHoverEntered();
                            } else {
                                if (!dragHandler.dragging)
                                    root.controller.slotHoverExited();
                            }
                        }

                        Component.onDestruction: {
                            dragHandler.dragging = false;
                            dragHandler.dragInitiated = false;
                            if (trayItemRoot.hovered) {
                                trayItemRoot.hovered = false;
                                root.controller.slotHoverExited();
                            }
                        }

                        onPressed: mouse => {
                            dragHandler.wasDragging = false;
                            if (mouse.button === Qt.LeftButton) {
                                dragHandler.dragInitiated = true;
                                dragHandler.dragStartPos = Qt.point(mouse.x, mouse.y);
                                root.controller.hoverOpenTimer.stop();
                                root.controller.hoverHeld = true;
                            }
                        }

                        onReleased: mouse => {
                            dragHandler.dragInitiated = false;
                            const wasDragging = dragHandler.dragging;
                            dragHandler.dragging = false;
                            dragHandler.dragAxisOffset = 0;
                            if (wasDragging) {
                                dragHandler.wasDragging = true;
                                root.finishTrayDrag();
                                if (!trayMouseArea.containsMouse)
                                    root.controller.slotHoverExited();
                            }
                            root.controller.hoverOpenTimer.stop();
                            Qt.callLater(() => {
                                root.controller.hoverOpenTimer.stop();
                                if (!trayMouseArea.containsMouse)
                                    root.controller.hoverHeld = false;
                            });
                        }

                        onPositionChanged: mouse => {
                            if (!dragHandler.dragInitiated || (mouse.buttons & Qt.LeftButton) === 0)
                                return;

                            root.controller.hoverOpenTimer.stop();
                            root.controller.hoverHeld = true;

                            const dist = Math.hypot(mouse.x - dragHandler.dragStartPos.x, mouse.y - dragHandler.dragStartPos.y);
                            if (!dragHandler.dragging && dist > 5) {
                                dragHandler.dragging = true;
                                root.beginTrayDrag(trayItemRoot.index);
                            }
                            if (!dragHandler.dragging)
                                return;

                            const axisDelta = group.vertical ? (mouse.y - dragHandler.dragStartPos.y) : (mouse.x - dragHandler.dragStartPos.x);
                            dragHandler.dragAxisOffset = axisDelta;
                            root.updateTrayDrag(axisDelta, trayItemRoot.index, trayItemRoot.itemStep);
                        }

                        onClicked: mouse => {
                            if (dragHandler.wasDragging) {
                                dragHandler.wasDragging = false;
                                return;
                            }
                            if (!trayItemRoot.trayItem)
                                return;
                            const screen = root.controller.screen;
                            const screenX = screen?.x || 0;
                            const screenY = screen?.y || 0;
                            const edge = root.controller.edge;
                            let targetX = 0;
                            let targetY = 0;
                            if (edge === "bottom" || edge === "top") {
                                targetX = root.screenPosAt(trayMouseArea, trayItemRoot.width / 2, 0).x;
                                targetY = root.islandEdgeCoord();
                            } else {
                                targetX = root.islandEdgeCoord();
                                targetY = root.screenPosAt(trayMouseArea, 0, trayItemRoot.height / 2).y;
                            }
                            if (mouse.button === Qt.RightButton) {
                                if (trayItemRoot.trayItem.hasMenu && root.trayContextMenu) {
                                    root.trayContextMenu.openFor(trayItemRoot.trayItem, targetX, targetY, screen, edge);
                                    return;
                                }
                                const mousePt = root.screenPosAt(trayMouseArea, mouse.x, mouse.y);
                                TrayMenuManager.callContextMenuFallback(trayItemRoot.trayItem.id, screenX + mousePt.x, screenY + mousePt.y);
                                return;
                            }
                            if (!trayItemRoot.trayItem.onlyMenu) {
                                trayItemRoot.trayItem.activate();
                                return;
                            }
                            if (trayItemRoot.trayItem.hasMenu && root.trayContextMenu) {
                                root.trayContextMenu.openFor(trayItemRoot.trayItem, targetX, targetY, screen, edge);
                            }
                        }
                    }
                }
            }

            Item {
                id: caretRoot
                visible: group.isTray && root.hiddenTrayItems.length > 0
                width: group.vertical ? root.slotSize : (root.iconSize + Theme.spacingXS)
                height: group.vertical ? (root.iconSize + Theme.spacingXS) : root.slotSize
                property bool hovered: false

                Rectangle {
                    anchors.fill: parent
                    radius: Theme.fullRadius(width, height)
                    color: caretArea.pressed ? root.pressedLayer : (caretRoot.hovered ? root.hoverLayer : "transparent")
                }

                DIcon {
                    anchors.centerIn: parent
                    name: {
                        const edge = root.controller.edge;
                        const open = root.trayOverflowMenu ? root.trayOverflowMenu.openState : false;
                        switch (edge) {
                        case "left":
                            return open ? "keyboard_arrow_left" : "keyboard_arrow_right";
                        case "right":
                            return open ? "keyboard_arrow_right" : "keyboard_arrow_left";
                        case "bottom":
                            return open ? "keyboard_arrow_down" : "keyboard_arrow_up";
                        case "top":
                        default:
                            return open ? "keyboard_arrow_up" : "keyboard_arrow_down";
                        }
                    }
                    size: root.statusIconSize
                    color: root.foreground
                }

                MouseArea {
                    id: caretArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor

                    onContainsMouseChanged: {
                        caretRoot.hovered = containsMouse;
                        if (containsMouse) {
                            root.controller.slotHoverEntered();
                        } else {
                            root.controller.slotHoverExited();
                        }
                    }

                    Component.onDestruction: {
                        if (caretRoot.hovered) {
                            caretRoot.hovered = false;
                            root.controller.slotHoverExited();
                        }
                    }

                    onClicked: {
                        if (!root.trayOverflowMenu)
                            return;
                        if (root.trayOverflowMenu.openState) {
                            root.trayOverflowMenu.hide();
                            return;
                        }
                        const screen = root.controller.screen;
                        const edge = root.controller.edge;
                        let triggerX = 0;
                        let triggerY = 0;
                        if (edge === "bottom" || edge === "top") {
                            triggerX = root.screenPosAt(caretArea, caretRoot.width / 2, 0).x;
                            triggerY = root.islandEdgeCoord();
                        } else {
                            triggerX = root.islandEdgeCoord();
                            triggerY = root.screenPosAt(caretArea, 0, caretRoot.height / 2).y;
                        }
                        root.trayOverflowMenu.openAt(triggerX, triggerY, screen, edge);
                    }
                }
            }
        }
    }

    readonly property var trayContextMenu: trayMenusLoader.item?.contextMenu ?? null
    readonly property var trayOverflowMenu: trayMenusLoader.item?.overflowMenu ?? null

    Loader {
        id: trayMenusLoader
        active: root.traySlotEnabled
        sourceComponent: Component {
            Item {
                id: trayMenusHost
                readonly property alias contextMenu: ctxMenu
                readonly property alias overflowMenu: ovMenu

                TrayContextMenu {
                    id: ctxMenu
                    bar: root
                }

                TrayOverflowMenu {
                    id: ovMenu
                    hiddenItems: root.hiddenTrayItems
                    contextMenu: ctxMenu
                }
            }
        }
    }

    // Bar widgets share one context, built only while the list holds any.
    Loader {
        id: barWidgetSupport

        active: root.hasBarWidgets
        sourceComponent: Item {
            readonly property AxisContext axis: AxisContext {
                id: supportAxis

                edge: root.controller.edge
            }
            readonly property SurfaceContext context: SurfaceContext {
                id: supportContext

                host: root.controller.widgetHost
                config: root.controller.barConfig
                axis: supportAxis
                screen: root.controller.screen
                islandController: root.controller
                thickness: root.controller.compactFaceThickness
                widgetThickness: root.controller.compactIconSize
                availableSize: root.isVertical ? root.controller.dashboardAvailableHeight : root.controller.dashboardAvailableWidth
            }
            readonly property SurfaceWidgetFactory factory: SurfaceWidgetFactory {
                surfaceContext: supportContext
            }
        }
    }

    component IslandBarWidget: Item {
        id: barWidget

        required property var entry
        required property int slotIndex
        readonly property var support: barWidgetSupport.item
        readonly property bool shown: widgetHost.active && widgetHost.width > 0
        readonly property bool vertical: root.isVertical
        readonly property real leadPad: barWidget.slotIndex === 0 ? root.edgePad : root.groupSpacing / 2
        readonly property real trailPad: barWidget.slotIndex === root.slots.length - 1 ? root.edgePad : root.groupSpacing / 2

        width: widgetHost.width
        height: widgetHost.height
        onVisibleChanged: slotHover.sync()

        // The widget's MouseArea hides hover from siblings behind it, so the guard is a HoverHandler on its parent.
        Item {
            id: hoverZone

            x: barWidget.vertical ? (barWidget.width - hoverZone.width) / 2 : -barWidget.leadPad
            y: barWidget.vertical ? -barWidget.leadPad : (barWidget.height - hoverZone.height) / 2
            width: barWidget.vertical ? root.width : barWidget.width + barWidget.leadPad + barWidget.trailPad
            height: barWidget.vertical ? barWidget.height + barWidget.leadPad + barWidget.trailPad : root.height

            HoverHandler {
                id: slotHover

                property bool counted: false

                function sync() {
                    const wanted = slotHover.hovered && barWidget.visible;
                    if (wanted === slotHover.counted)
                        return;
                    slotHover.counted = wanted;
                    if (wanted) {
                        root.controller.slotHoverEntered();
                        return;
                    }
                    root.controller.slotHoverExited();
                }

                onHoveredChanged: sync()
                Component.onDestruction: {
                    if (slotHover.counted)
                        root.controller.slotHoverExited();
                }
            }

            SurfaceWidgetHost {
                id: widgetHost

                x: barWidget.vertical ? (hoverZone.width - widgetHost.width) / 2 : barWidget.leadPad
                y: barWidget.vertical ? barWidget.leadPad : (hoverZone.height - widgetHost.height) / 2
                widgetId: barWidget.entry.id
                // Island groups draw no pill, so bar widgets follow unless the entry says otherwise.
                widgetData: Object.assign({
                    "background": false
                }, barWidget.entry)
                spacerSize: barWidget.entry.size ?? 20
                // Layout entries keep the bare widget id; the slot keeps repeated widgets apart, as on a bar.
                instanceId: barWidget.entry.id + "_" + barWidget.slotIndex
                occurrenceOrder: barWidget.slotIndex
                components: barWidget.support?.factory.componentMap ?? null
                axis: barWidget.support?.axis ?? null
                surfaceContext: barWidget.support?.context ?? null
                section: "center"
                parentScreen: root.controller.screen
                barConfig: root.controller.barConfig
                barThickness: root.controller.compactFaceThickness
                widgetThickness: root.controller.compactIconSize
                sectionAvailablePrimarySize: barWidget.support?.context.availableSize ?? 0
                isInColumn: root.isVertical
                live: root.visible && root.enabled
            }
        }
    }

    component HomeSlot: Loader {
        id: slot

        required property var modelData
        required property int index

        visible: slot.item?.shown ?? false
        sourceComponent: SettingsData.isIslandHomeGroup(slot.modelData.id) ? groupSlot : widgetSlot

        Component {
            id: groupSlot

            HomeGroup {
                readonly property bool shown: true

                groupId: String(slot.modelData.id)
                slotIndex: slot.index
            }
        }

        Component {
            id: widgetSlot

            IslandBarWidget {
                entry: slot.modelData
                slotIndex: slot.index
            }
        }
    }

    Row {
        id: compactRow

        anchors.centerIn: parent
        visible: !root.isVertical
        onImplicitWidthChanged: root.pushMeasuredLength()
        height: root.slotSize
        spacing: root.groupSpacing

        Repeater {
            id: slotRepeater

            model: root.isVertical ? [] : root.slots
            onItemAdded: {
                if (root.controller.notchGap > 0)
                    root.cellRevision++;
            }
            onItemRemoved: {
                if (root.controller.notchGap > 0)
                    root.cellRevision++;
            }

            Item {
                id: slotCell

                required property var modelData
                required property int index
                readonly property bool shown: cellSlot.item?.shown ?? false
                readonly property real spacer: !root.splitInside && root.splitIndex === slotCell.index ? root.boundaryGap : 0
                readonly property var clock: cellSlot.item?.clock ?? null
                readonly property real baseWidth: cellSlot.item?.baseWidth ?? cellSlot.width

                anchors.verticalCenter: parent?.verticalCenter
                visible: slotCell.shown
                width: slotCell.spacer + cellSlot.width
                height: cellSlot.height

                HomeSlot {
                    id: cellSlot

                    x: slotCell.spacer
                    modelData: slotCell.modelData
                    index: slotCell.index
                }
            }
        }
    }

    Column {
        id: compactColumn

        anchors.centerIn: parent
        visible: root.isVertical
        onImplicitHeightChanged: root.pushMeasuredLength()
        width: root.width
        spacing: root.groupSpacing

        Repeater {
            model: root.isVertical ? root.slots : []

            HomeSlot {
                anchors.horizontalCenter: parent?.horizontalCenter
            }
        }
    }
}
