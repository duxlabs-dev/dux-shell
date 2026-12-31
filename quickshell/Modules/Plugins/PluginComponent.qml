import QtQuick
import Quickshell.Io
import qs.Common
import qs.DCommon.Widgets
import qs.Services
import "../../Common/NotchMenubar.js" as NotchMenubar

Item {
    id: root

    property string layerNamespacePlugin: "plugin"

    property var surfaceContext: null
    property var hostContext: null
    property string widgetInstanceId: ""
    readonly property string popoutTriggerId: widgetInstanceId || pluginId
    property Component attachedContent: null
    readonly property bool usesAttachedExpansion: !!attachedContent && ((surfaceContext?.inlineExpansion ?? false) || !hasPopout)
    readonly property bool surfaceLive: (surfaceContext?.live ?? true) && effectiveVisible
    readonly property bool attachedActive: surfaceContext?.host?.expansionOwner === root
    readonly property bool interactionActive: attachedActive || pluginPopout.shouldBeVisible
    property var axis: null
    property string section: "center"
    property var parentScreen: null
    property real widgetThickness: 30
    property real barThickness: 48
    property real barSpacing: 4
    property bool notchBlackoutActive: false
    property var barConfig: null
    property var blurBarWindow: null
    property string pluginId: ""
    property var pluginService: null
    property bool isFirst: false
    property bool isLast: false
    property bool isLeftBarEdge: false
    property bool isRightBarEdge: false
    property bool isTopBarEdge: false
    property bool isBottomBarEdge: false
    property real sectionSpacing: 0
    property string segmentRole: "solo"
    property real crossEdgeExtension: 0

    property string visibilityCommand: ""
    property int visibilityInterval: 0
    property bool conditionVisible: true
    property bool _visibilityOverride: false
    property bool _visibilityOverrideValue: true
    readonly property bool _barRevealed: surfaceContext?.live ?? blurBarWindow?.barRevealed ?? true

    readonly property bool effectiveVisible: {
        if (_visibilityOverride)
            return _visibilityOverrideValue;
        if (!visibilityCommand)
            return true;
        return conditionVisible;
    }
    readonly property bool surfaceHidden: !effectiveVisible

    property Component horizontalBarPill: null
    property Component verticalBarPill: null
    property string pillIcon: ""
    property string pillText: ""
    property bool pillActive: false
    property color pillIconColor: pillActive ? (notchBlackoutActive ? Theme.notchWidgetActiveIconColor : Theme.widgetActiveIconColor) : (notchBlackoutActive ? Theme.notchWidgetIconColor : Theme.widgetIconColor)
    property color pillTextColor: pillActive ? (notchBlackoutActive ? Theme.notchWidgetActiveTextColor : Theme.widgetActiveTextColor) : (notchBlackoutActive ? Theme.notchWidgetTextColor : Theme.widgetTextColor)
    property bool pillSpinning: false
    property Component popoutContent: null
    property real popoutWidth: 400
    property real popoutHeight: 0
    property var pillClickAction: null
    property var pillRightClickAction: null
    property var pillMiddleClickAction: null
    property var pillWheelAction: null
    property var pillDropAction: null

    property Component controlCenterWidget: null
    property string ccWidgetIcon: ""
    property string ccWidgetPrimaryText: ""
    property string ccWidgetSecondaryText: ""
    property bool ccWidgetIsActive: false
    property bool ccWidgetIsToggle: true
    property Component ccExpandedContent: null
    // Unused; kept so older plugins still load.
    property Component ccFooterContent: null
    property real ccExpandedMinimumHeight: Theme.listItemHeight
    property Component ccDetailContent: null
    property real ccDetailHeight: 250

    signal ccWidgetToggled
    signal ccWidgetExpanded

    property var pluginData: ({})
    property var variants: []

    readonly property bool isVertical: (surfaceContext?.isVertical ?? axis?.isVertical) ?? false
    readonly property bool hasDefaultPill: pillIcon !== "" || pillText !== ""
    readonly property Component effectiveHorizontalPill: horizontalBarPill ?? (hasDefaultPill ? defaultBarPill : null)
    readonly property Component effectiveVerticalPill: verticalBarPill ?? (hasDefaultPill ? defaultBarPill : null)
    readonly property bool hasHorizontalPill: effectiveHorizontalPill !== null
    readonly property bool hasVerticalPill: effectiveVerticalPill !== null
    readonly property bool hasPopout: popoutContent !== null

    readonly property int iconSize: Theme.barIconSize(barThickness, -4, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
    readonly property int iconSizeLarge: Theme.barIconSize(barThickness, undefined, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
    readonly property int textSize: Theme.barTextSize(barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)

    Component.onCompleted: {
        loadPluginData();
        if (visibilityCommand)
            Qt.callLater(checkVisibility);
    }

    onPluginServiceChanged: {
        loadPluginData();
    }

    onPluginIdChanged: {
        loadPluginData();
    }

    Connections {
        target: pluginService
        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === pluginId) {
                loadPluginData();
            }
        }
    }

    function loadPluginData() {
        if (!pluginService || !pluginId) {
            pluginData = {};
            variants = [];
            return;
        }
        pluginData = SettingsData.getPluginSettingsForPlugin(pluginId);
        variants = pluginService.getPluginVariants(pluginId);
    }

    function checkVisibility() {
        if (!visibilityCommand) {
            conditionVisible = true;
            return;
        }
        visibilityProcess.running = true;
    }

    function setVisibilityOverride(visible) {
        _visibilityOverride = true;
        _visibilityOverrideValue = visible;
    }

    function clearVisibilityOverride() {
        _visibilityOverride = false;
        if (visibilityCommand)
            checkVisibility();
    }

    onVisibilityCommandChanged: {
        if (visibilityCommand)
            Qt.callLater(checkVisibility);
        else
            conditionVisible = true;
    }

    on_BarRevealedChanged: {
        if (_barRevealed && visibilityCommand && !_visibilityOverride)
            checkVisibility();
    }

    onVisibilityIntervalChanged: {
        if (visibilityInterval > 0 && visibilityCommand) {
            visibilityTimer.restart();
        } else {
            visibilityTimer.stop();
        }
    }

    Timer {
        id: visibilityTimer
        interval: root.visibilityInterval * 1000
        repeat: true
        running: root.visibilityInterval > 0 && root.visibilityCommand !== "" && root._barRevealed && !root._visibilityOverride
        onTriggered: root.checkVisibility()
    }

    Process {
        id: visibilityProcess
        command: ["sh", "-c", root.visibilityCommand]
        running: false
        onExited: (exitCode, exitStatus) => {
            root.conditionVisible = (exitCode === 0);
        }
    }

    function createVariant(variantName, variantConfig) {
        if (!pluginService || !pluginId) {
            return null;
        }
        return pluginService.createPluginVariant(pluginId, variantName, variantConfig);
    }

    function removeVariant(variantId) {
        if (!pluginService || !pluginId) {
            return;
        }
        pluginService.removePluginVariant(pluginId, variantId);
    }

    function updateVariant(variantId, variantConfig) {
        if (!pluginService || !pluginId) {
            return;
        }
        pluginService.updatePluginVariant(pluginId, variantId, variantConfig);
    }

    Component {
        id: defaultBarPill

        Item {
            id: pillItem
            readonly property int effectiveIconSize: root.iconSize > 0 ? root.iconSize : Theme.iconSizeSmall
            readonly property bool isDock: (root.surfaceContext && root.surfaceContext.kind === "dock") ? true : false
            readonly property bool hasIcon: root.pillIcon !== ""
            readonly property bool hasText: root.pillText !== ""
            property bool draggingOver: false

            implicitWidth: root.isVertical ? Math.max(effectiveIconSize, pillGrid.implicitWidth) : (hasText ? pillGrid.implicitWidth : effectiveIconSize)
            implicitHeight: root.isVertical ? (hasText ? pillGrid.implicitHeight : effectiveIconSize) : (isDock ? effectiveIconSize : Theme.iconSize)
            anchors.verticalCenter: root.isVertical ? undefined : parent.verticalCenter
            anchors.horizontalCenter: root.isVertical ? parent.horizontalCenter : undefined

            Grid {
                id: pillGrid
                anchors.centerIn: parent
                columns: root.isVertical ? 1 : ((pillItem.hasIcon && pillItem.hasText) ? 2 : 1)
                spacing: (pillItem.hasIcon && pillItem.hasText) ? (root.isVertical ? Theme.spacingXXS : Theme.spacingXS) : 0
                horizontalItemAlignment: Grid.AlignHCenter
                verticalItemAlignment: Grid.AlignVCenter
                scale: pillItem.draggingOver ? 1.2 : 1.0

                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.shortDuration
                        easing.type: Easing.OutBack
                    }
                }

                DIcon {
                    id: pillIcon
                    visible: pillItem.hasIcon
                    name: root.pillIcon
                    size: pillItem.effectiveIconSize
                    color: pillItem.draggingOver ? (root.notchBlackoutActive ? Theme.notchPrimary : Theme.primary) : root.pillIconColor

                    RotationAnimator on rotation {
                        from: 0
                        to: 360
                        duration: Theme.extraLongDuration
                        loops: Animation.Infinite
                        running: root.pillSpinning && root.surfaceLive && !Theme.motionOff
                        onRunningChanged: {
                            if (!running)
                                pillIcon.rotation = 0;
                        }
                    }
                }

                StyledText {
                    visible: pillItem.hasText
                    text: root.pillText
                    color: pillItem.draggingOver ? (root.notchBlackoutActive ? Theme.notchPrimary : Theme.primary) : root.pillTextColor
                    font.pixelSize: root.textSize
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                }
            }

            DropArea {
                anchors.fill: parent
                enabled: root.pillDropAction !== null
                onEntered: pillItem.draggingOver = true
                onExited: pillItem.draggingOver = false
                onDropped: drop => {
                    pillItem.draggingOver = false;
                    if (root.pillDropAction)
                        root.pillDropAction(drop);
                }
            }
        }
    }

    width: isVertical ? (hasVerticalPill ? verticalPill.width : 0) : (hasHorizontalPill ? horizontalPill.width : 0)
    height: isVertical ? (hasVerticalPill ? verticalPill.height : 0) : (hasHorizontalPill ? horizontalPill.height : 0)

    BasePill {
        id: horizontalPill
        visible: !isVertical && hasHorizontalPill
        axis: root.axis
        section: root.section
        popoutTarget: hasPopout ? pluginPopout : null
        parentScreen: root.parentScreen
        widgetThickness: root.widgetThickness
        barThickness: root.barThickness
        barSpacing: root.barSpacing
        notchBlackoutActive: root.notchBlackoutActive
        barConfig: root.barConfig
        blurBarWindow: root.blurBarWindow
        content: root.effectiveHorizontalPill
        acceptMiddleClick: root.pillMiddleClickAction !== null
        isFirst: root.isFirst
        isLast: root.isLast
        segmentRole: root.segmentRole
        isLeftBarEdge: root.isLeftBarEdge
        isRightBarEdge: root.isRightBarEdge
        isTopBarEdge: root.isTopBarEdge
        isBottomBarEdge: root.isBottomBarEdge
        sectionSpacing: root.sectionSpacing
        crossEdgeExtension: root.crossEdgeExtension

        onClicked: root.triggerPopout()
        onRightClicked: root.runPillAction(root.pillRightClickAction)
        onMiddleClicked: root.runPillAction(root.pillMiddleClickAction)
        onWheel: wheelEvent => {
            if (root.pillWheelAction) {
                wheelEvent.accepted = true;
                root.pillWheelAction(wheelEvent);
            }
        }
    }

    BasePill {
        id: verticalPill
        visible: isVertical && hasVerticalPill
        axis: root.axis
        section: root.section
        popoutTarget: hasPopout ? pluginPopout : null
        parentScreen: root.parentScreen
        widgetThickness: root.widgetThickness
        barThickness: root.barThickness
        barSpacing: root.barSpacing
        notchBlackoutActive: root.notchBlackoutActive
        barConfig: root.barConfig
        blurBarWindow: root.blurBarWindow
        content: root.effectiveVerticalPill
        acceptMiddleClick: root.pillMiddleClickAction !== null
        isVerticalOrientation: true
        isFirst: root.isFirst
        isLast: root.isLast
        segmentRole: root.segmentRole
        isLeftBarEdge: root.isLeftBarEdge
        isRightBarEdge: root.isRightBarEdge
        isTopBarEdge: root.isTopBarEdge
        isBottomBarEdge: root.isBottomBarEdge
        sectionSpacing: root.sectionSpacing
        crossEdgeExtension: root.crossEdgeExtension

        onClicked: root.triggerPopout()
        onRightClicked: root.runPillAction(root.pillRightClickAction)
        onMiddleClicked: root.runPillAction(root.pillMiddleClickAction)
        onWheel: wheelEvent => {
            if (root.pillWheelAction) {
                wheelEvent.accepted = true;
                root.pillWheelAction(wheelEvent);
            }
        }
    }

    readonly property bool _adaptNotchCustomPill: notchBlackoutActive && Theme.lightSurfaces && (horizontalBarPill !== null || verticalBarPill !== null)
    property var _notchColorEntries: []
    property var _notchObservedContainers: []
    property bool _notchSyncScheduled: false

    Component {
        id: notchColorBindingComponent

        Binding {
            property: "color"
            restoreMode: Binding.RestoreBindingOrValue
            when: false
        }
    }

    function _isTextNode(item) {
        return !!item && typeof item.text === "string" && "font" in item && "color" in item;
    }

    function _isRectNode(item) {
        return !!item && "radius" in item && "border" in item && "color" in item && !("text" in item);
    }

    function _hasTextDescendant(item) {
        if (!item || !item.children)
            return false;
        const kids = item.children;
        for (let i = 0; i < kids.length; i++) {
            const child = kids[i];
            if (_isTextNode(child) || _hasTextDescendant(child))
                return true;
        }
        return false;
    }

    function _findNotchEntry(item) {
        for (let i = 0; i < _notchColorEntries.length; i++) {
            if (_notchColorEntries[i].item === item)
                return _notchColorEntries[i];
        }
        return null;
    }

    function _detachNotchEntry(entry) {
        if (!entry)
            return;
        if (entry.item) {
            try {
                if (entry.onColor && entry.item.colorChanged)
                    entry.item.colorChanged.disconnect(entry.onColor);
            } catch (e) {}
            try {
                if (entry.onText && entry.item.textChanged)
                    entry.item.textChanged.disconnect(entry.onText);
            } catch (e) {}
            try {
                if (entry.onVisible && entry.item.visibleChanged)
                    entry.item.visibleChanged.disconnect(entry.onVisible);
            } catch (e) {}
            try {
                if (entry.onDestruction && entry.item.Component)
                    entry.item.Component.destruction.disconnect(entry.onDestruction);
            } catch (e) {}
        }
        if (entry.binding) {
            entry.binding.when = false;
            entry.binding.destroy();
            entry.binding = null;
        }
    }

    function _clearNotchColorAdapters() {
        for (let i = 0; i < _notchObservedContainers.length; i++) {
            const obs = _notchObservedContainers[i];
            if (obs && obs.item && obs.onChildren) {
                try {
                    obs.item.childrenChanged.disconnect(obs.onChildren);
                } catch (e) {}
            }
        }
        _notchObservedContainers = [];
        for (let i = 0; i < _notchColorEntries.length; i++)
            _detachNotchEntry(_notchColorEntries[i]);
        _notchColorEntries = [];
    }

    function _resyncNotchEntry(entry) {
        if (!entry || !entry.item || !entry.binding)
            return;
        if (!_adaptNotchCustomPill) {
            entry.binding.when = false;
            return;
        }
        if (entry.syncing)
            return;
        entry.syncing = true;
        try {
            entry.binding.when = false;
            const raw = entry.item.color;
            if (!raw || raw.a <= 0.001)
                return;
            if (entry.isRect && raw.a >= 0.5 && _hasTextDescendant(entry.item))
                return;
            const adapted = NotchMenubar.adaptColorForBlack(raw, Theme.notchAdaptPalette(), c => Theme.notchReadableColor(Qt.rgba(c.r, c.g, c.b, c.a), Theme.notchSurfaceText, 4.5), 4.5);
            if (adapted) {
                entry.binding.value = Qt.rgba(adapted.r, adapted.g, adapted.b, adapted.a);
                entry.binding.when = true;
            }
        } finally {
            entry.syncing = false;
        }
    }

    function _trackNotchContainer(item) {
        if (!item || !item.childrenChanged)
            return;
        for (let i = 0; i < _notchObservedContainers.length; i++) {
            if (_notchObservedContainers[i].item === item)
                return;
        }
        const onChildren = () => root._scheduleNotchColorSync();
        item.childrenChanged.connect(onChildren);
        _notchObservedContainers.push({
            "item": item,
            "onChildren": onChildren
        });
    }

    function _trackNotchItem(item, isRect) {
        let entry = _findNotchEntry(item);
        if (!entry) {
            const binding = notchColorBindingComponent.createObject(item, {
                "target": item
            });
            if (!binding)
                return;
            entry = {
                "item": item,
                "binding": binding,
                "isRect": isRect,
                "syncing": false,
                "onColor": null,
                "onText": null,
                "onVisible": null,
                "onDestruction": null
            };
            entry.onColor = () => {
                if (!entry.syncing && entry.binding && !entry.binding.when)
                    Qt.callLater(() => root._resyncNotchEntry(entry));
            };
            entry.onVisible = () => {
                if (!entry.syncing)
                    Qt.callLater(() => root._resyncNotchEntry(entry));
            };
            entry.onDestruction = () => {
                const idx = root._notchColorEntries.indexOf(entry);
                if (idx >= 0)
                    root._notchColorEntries.splice(idx, 1);
                entry.binding = null;
                entry.item = null;
            };
            if (item.colorChanged)
                item.colorChanged.connect(entry.onColor);
            if (!isRect && item.textChanged) {
                entry.onText = () => {
                    if (!entry.syncing)
                        Qt.callLater(() => root._resyncNotchEntry(entry));
                };
                item.textChanged.connect(entry.onText);
            }
            if (item.visibleChanged)
                item.visibleChanged.connect(entry.onVisible);
            if (item.Component && item.Component.destruction)
                item.Component.destruction.connect(entry.onDestruction);
            _notchColorEntries.push(entry);
        }
        _resyncNotchEntry(entry);
    }

    function _walkNotchSubtree(item) {
        if (!item)
            return;
        _trackNotchContainer(item);
        if (_isTextNode(item))
            _trackNotchItem(item, false);
        else if (_isRectNode(item))
            _trackNotchItem(item, true);
        const kids = item.children;
        if (!kids)
            return;
        for (let i = 0; i < kids.length; i++)
            _walkNotchSubtree(kids[i]);
    }

    function _syncNotchCustomPillColors() {
        _notchSyncScheduled = false;
        if (!_adaptNotchCustomPill) {
            _clearNotchColorAdapters();
            return;
        }
        if (horizontalBarPill !== null && horizontalPill.contentItem)
            _walkNotchSubtree(horizontalPill.contentItem);
        if (verticalBarPill !== null && verticalPill.contentItem)
            _walkNotchSubtree(verticalPill.contentItem);
        for (let i = _notchColorEntries.length - 1; i >= 0; i--) {
            const entry = _notchColorEntries[i];
            if (!entry || !entry.item || !entry.binding) {
                _notchColorEntries.splice(i, 1);
                continue;
            }
            _resyncNotchEntry(entry);
        }
    }

    function _scheduleNotchColorSync() {
        if (_notchSyncScheduled)
            return;
        _notchSyncScheduled = true;
        Qt.callLater(_syncNotchCustomPillColors);
    }

    on_AdaptNotchCustomPillChanged: _scheduleNotchColorSync()

    Connections {
        target: Theme
        enabled: root._adaptNotchCustomPill
        function onSurfaceTextChanged() {
            root._scheduleNotchColorSync();
        }
        function onSurfaceVariantTextChanged() {
            root._scheduleNotchColorSync();
        }
        function onPrimaryChanged() {
            root._scheduleNotchColorSync();
        }
        function onErrorChanged() {
            root._scheduleNotchColorSync();
        }
        function onNotchSurfaceTextChanged() {
            root._scheduleNotchColorSync();
        }
        function onNotchPrimaryChanged() {
            root._scheduleNotchColorSync();
        }
    }

    Connections {
        target: horizontalPill
        function onContentItemChanged() {
            root._scheduleNotchColorSync();
        }
    }

    Connections {
        target: verticalPill
        function onContentItemChanged() {
            root._scheduleNotchColorSync();
        }
    }

    Component.onDestruction: {
        _clearNotchColorAdapters();
        if (attachedActive)
            surfaceContext.dismissExpansion();
    }

    function closePopout() {
        if (attachedActive)
            surfaceContext.dismissExpansion();
        if (pluginPopout) {
            pluginPopout.close();
        }
    }

    function closePopoutImmediately() {
        if (attachedActive)
            surfaceContext.dismissExpansion();
        if (pluginPopout && typeof pluginPopout.instantClose === "function") {
            pluginPopout.instantClose();
        } else if (pluginPopout) {
            pluginPopout.close();
        }
    }

    function runAfterPopoutClosed(action) {
        closePopoutImmediately();
        if (action)
            Qt.callLater(action);
    }

    function pillAnchor() {
        const pill = isVertical ? verticalPill : horizontalPill;
        if (surfaceContext?.popupAnchor)
            return surfaceContext.popupAnchor(pill, section);
        const screen = parentScreen || Screen;
        const position = barConfig?.position ?? (isVertical ? 2 : 0);
        return {
            trigger: SettingsData.getPopupTriggerPosition(pill.visualContent.mapToItem(null, 0, 0), screen, barThickness, pill.visualWidth, barSpacing, position, barConfig),
            screen,
            section,
            position,
            thickness: barThickness,
            spacing: barSpacing,
            config: barConfig
        };
    }

    function runPillAction(action) {
        if (!action)
            return;
        if (action.length === 0) {
            action();
            return;
        }
        const anchor = pillAnchor();
        if (anchor)
            action(anchor.trigger.x, anchor.trigger.y, anchor.trigger.width, section, anchor.screen);
    }

    function positionPopout() {
        const anchor = pillAnchor();
        if (!anchor)
            return false;
        pluginPopout.setTriggerPosition(anchor.trigger.x, anchor.trigger.y, anchor.trigger.width, section, anchor.screen, anchor.position, anchor.thickness, anchor.spacing, anchor.config, root);
        return true;
    }

    function triggerPopout() {
        surfaceContext?.ensureVisible(root);
        if (pillClickAction) {
            runPillAction(pillClickAction);
            return;
        }
        if (usesAttachedExpansion && surfaceContext?.requestExpansion(root))
            return;
        if (hasPopout && positionPopout())
            PopoutManager.requestPopout(pluginPopout, undefined, popoutTriggerId);
    }

    function triggerHoverPopout() {
        if (pillClickAction) {
            triggerPopout();
            return;
        }
        if (!hasPopout || !positionPopout())
            return;
        PopoutManager.requestHoverPopout(pluginPopout, undefined, popoutTriggerId);
    }

    PluginPopout {
        id: pluginPopout
        pluginId: root.pluginId
        contentWidth: root.popoutWidth
        contentHeight: root.popoutHeight
        pluginContent: root.popoutContent
    }
}
