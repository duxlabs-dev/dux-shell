import QtQuick
import Quickshell.Io
import qs.Common

// The root of a sandboxed plugin's widget, with the properties of the shell's own
// PluginComponent. The pill, the popout frame and the control center tile are drawn by the
// shell; this side supplies their state and the content that goes inside.
Item {
    id: root

    property string layerNamespacePlugin: "plugin"

    // Where the shell shows this instance, as plain data and a few calls back to the shell.
    // The shell's own objects for the bar, its screen and its window stay in the shell.
    property var surfaceContext: null
    property var hostContext: null
    property string widgetInstanceId: ""
    readonly property string popoutTriggerId: widgetInstanceId || pluginId
    property Component attachedContent: null
    readonly property bool usesAttachedExpansion: !!attachedContent && ((surfaceContext?.inlineExpansion ?? false) || !hasPopout)
    readonly property bool surfaceLive: (surfaceContext?.live ?? true) && effectiveVisible
    property bool attachedActive: false
    readonly property bool interactionActive: attachedActive || popoutOpen
    property var axis: null
    property string section: "center"
    property var parentScreen: null
    property real widgetThickness: 30
    property real barThickness: 48
    property real barSpacing: Theme.spacingXS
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
    readonly property bool _barRevealed: surfaceContext?.live ?? true

    readonly property bool effectiveVisible: {
        if (_visibilityOverride)
            return _visibilityOverrideValue;
        if (!visibilityCommand)
            return true;
        return conditionVisible;
    }

    property Component horizontalBarPill: null
    property Component verticalBarPill: null
    property string pillIcon: ""
    property string pillText: ""
    property bool pillActive: false
    property color pillIconColor: pillActive ? Theme.widgetActiveIconColor : Theme.widgetIconColor
    property color pillTextColor: pillActive ? Theme.widgetActiveTextColor : Theme.widgetTextColor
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
    // The pill made from pillIcon and pillText is drawn by the shell, so there is no component for it here.
    readonly property Component effectiveHorizontalPill: horizontalBarPill
    readonly property Component effectiveVerticalPill: verticalBarPill
    readonly property bool hasHorizontalPill: horizontalBarPill !== null || hasDefaultPill
    readonly property bool hasVerticalPill: verticalBarPill !== null || hasDefaultPill
    readonly property bool hasPopout: popoutContent !== null

    readonly property int iconSize: Theme.barIconSize(barThickness, -4, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
    readonly property int iconSizeLarge: Theme.barIconSize(barThickness, undefined, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
    readonly property int textSize: Theme.barTextSize(barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)

    // Set while the shell shows this instance's popout.
    property bool popoutOpen: false

    // For the worker's side of the instance, which passes them on to the shell.
    signal closePopoutRequested(bool immediately)
    signal triggerPopoutRequested(bool hover)

    visible: false
    width: 0
    height: 0

    Component.onCompleted: {
        loadPluginData();
        if (visibilityCommand)
            Qt.callLater(checkVisibility);
    }

    onPluginServiceChanged: loadPluginData()
    onPluginIdChanged: loadPluginData()

    Connections {
        target: root.pluginService

        function onPluginDataChanged(changedPluginId) {
            if (changedPluginId === root.pluginId)
                root.loadPluginData();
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

    Timer {
        interval: root.visibilityInterval * 1000
        repeat: true
        running: root.visibilityInterval > 0 && root.visibilityCommand !== "" && root._barRevealed && !root._visibilityOverride
        onTriggered: root.checkVisibility()
    }

    // Runs in the shell, which needs an exec grant for it like any other command.
    Process {
        id: visibilityProcess
        command: ["sh", "-c", root.visibilityCommand]
        running: false
        onExited: (exitCode, exitStatus) => {
            root.conditionVisible = (exitCode === 0);
        }
    }

    function createVariant(variantName, variantConfig) {
        if (!pluginService || !pluginId)
            return null;
        return pluginService.createPluginVariant(pluginId, variantName, variantConfig);
    }

    function removeVariant(variantId) {
        if (!pluginService || !pluginId)
            return;
        pluginService.removePluginVariant(pluginId, variantId);
    }

    function updateVariant(variantId, variantConfig) {
        if (!pluginService || !pluginId)
            return;
        pluginService.updatePluginVariant(pluginId, variantId, variantConfig);
    }

    function closePopout() {
        if (attachedActive)
            surfaceContext?.dismissExpansion();
        closePopoutRequested(false);
    }

    function closePopoutImmediately() {
        if (attachedActive)
            surfaceContext?.dismissExpansion();
        closePopoutRequested(true);
    }

    function runAfterPopoutClosed(action) {
        closePopoutImmediately();
        if (action)
            Qt.callLater(action);
    }

    // Where the pill is on screen is the shell's to know.
    function pillAnchor() {
        return null;
    }

    function runPillAction(action) {
        if (action)
            action();
    }

    function positionPopout() {
        return hasPopout;
    }

    function triggerPopout() {
        triggerPopoutRequested(false);
    }

    function triggerHoverPopout() {
        triggerPopoutRequested(true);
    }
}
