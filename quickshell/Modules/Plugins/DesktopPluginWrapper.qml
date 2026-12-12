import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets

Item {
    id: root

    required property string pluginId
    required property var screen

    property string instanceId: ""
    property var instanceData: null
    property bool widgetEnabled: true

    readonly property string configuredLayer: {
        const raw = instanceData?.config?.layer;
        if (raw === "wallpaper")
            return "background";
        if (raw === "background" || raw === "bottom" || raw === "overlay")
            return raw;
        return (instanceData?.config?.showOnOverlay ?? false) ? "overlay" : "bottom";
    }
    readonly property bool showOnOverlay: configuredLayer === "overlay"
    readonly property bool showOnOverview: instanceData?.config?.showOnOverview ?? false
    readonly property bool showOnOverviewOnly: instanceData?.config?.showOnOverviewOnly ?? false
    readonly property bool overviewActive: CompositorService.isNiri && NiriService.inOverview
    readonly property bool hiddenInOverview: CompositorService.isNiri && (SettingsData.blurWallpaperOnOverview ?? false) && overviewActive && configuredLayer === "background" && !showOnOverview && !showOnOverviewOnly
    readonly property bool clickThrough: instanceData?.config?.clickThrough ?? false

    // Unmapping with the widget still in the last buffer leaves a stale image in
    // Hyprland's blur cache behind transparent tiled windows (#2955), so hide the
    // content, present a transparent frame, then unmap.
    readonly property bool contentShowing: widgetEnabled && content.activeComponent !== null && (!showOnOverviewOnly || overviewActive)
    property bool surfaceLingering: false
    property bool awaitingFrame: false

    function settlePendingFrame() {
        if (!awaitingFrame)
            return;
        awaitingFrame = false;
        DesktopWidgetRegistry.pendingRestores = Math.max(0, DesktopWidgetRegistry.pendingRestores - 1);
    }

    Component.onDestruction: settlePendingFrame()

    onContentShowingChanged: {
        if (contentShowing) {
            lingerTimer.stop();
            surfaceLingering = false;
            if (DesktopWidgetRegistry.restoring && !awaitingFrame && !frameGate.ready) {
                awaitingFrame = true;
                DesktopWidgetRegistry.pendingRestores += 1;
            }
            return;
        }
        settlePendingFrame();
        surfaceLingering = true;
        lingerTimer.restart();
    }

    Timer {
        id: lingerTimer
        interval: Timing.settleShort
        onTriggered: root.surfaceLingering = false
    }

    DesktopWidgetGeometry {
        id: geometry
        instanceId: root.instanceId
        instanceData: root.instanceData
        screen: root.screen
        minWidth: content.contentMinWidth
        minHeight: content.contentMinHeight
        forceSquare: content.contentForceSquare
    }

    PanelWindow {
        id: widgetWindow
        screen: root.screen
        visible: root.contentShowing || root.surfaceLingering
        color: "transparent"

        Region {
            id: emptyMask
        }

        mask: (root.clickThrough || root.hiddenInOverview) ? emptyMask : null

        WlrLayershell.namespace: "dms:desktop-widget:" + root.pluginId + (root.instanceId ? ":" + root.instanceId : "")
        WlrLayershell.layer: {
            if (root.overviewActive && (root.showOnOverview || root.showOnOverviewOnly))
                return WlrLayer.Overlay;
            switch (root.configuredLayer) {
            case "background":
                return WlrLayer.Background;
            case "overlay":
                return WlrLayer.Overlay;
            case "bottom":
            default:
                return WlrLayer.Bottom;
            }
        }
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: {
            if (PopoutManager.screenshotActive)
                return WlrKeyboardFocus.None;
            if (content.acceptsKeyboardFocus)
                return WlrKeyboardFocus.OnDemand;
            return WlrKeyboardFocus.None;
        }

        anchors {
            left: true
            top: true
        }

        WlrLayershell.margins {
            left: geometry.widgetX
            top: geometry.widgetY
        }

        implicitWidth: geometry.widgetWidth
        implicitHeight: geometry.widgetHeight

        MouseArea {
            anchors.fill: parent
            enabled: CompositorService.desktopContextMenuEnabled && !root.hiddenInOverview
            acceptedButtons: Qt.RightButton
            onClicked: mouse => PopoutService.desktopMenu()?.openForWidget(root.screen, geometry.widgetX + mouse.x, geometry.widgetY + mouse.y, root.instanceId)
        }

        DesktopWidgetContent {
            id: content
            anchors.fill: parent
            active: root.widgetEnabled
            visible: root.contentShowing && opacity > 0
            opacity: root.hiddenInOverview ? 0 : 1
            pluginId: root.pluginId
            instanceId: root.instanceId
            instanceData: root.instanceData
            screen: root.screen
            geometry: geometry

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                }
            }
        }

        SurfaceFrameGate {
            id: frameGate
            surfaceVisible: root.contentShowing
            onReadyChanged: {
                if (ready)
                    root.settlePendingFrame();
            }
        }
    }
}
