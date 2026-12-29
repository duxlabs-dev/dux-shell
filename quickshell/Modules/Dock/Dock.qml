pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets

Variants {
    id: dockVariants
    readonly property var dockSlots: {
        SettingsData.dockConfigs;
        SettingsData.barConfigs;
        const slots = [];
        for (const screen of ShellLayout.realScreens) {
            for (const config of SettingsData.dockConfigsForScreen(screen)) {
                if (CompositorService.frameHostsDockForConfig(screen, config))
                    continue;
                slots.push(JSON.stringify([screen.name, config.id]));
            }
        }
        return slots;
    }

    model: dockVariants.dockSlots

    property var contextMenu
    property var trashContextMenu

    delegate: PanelWindow {
        id: dock
        readonly property alias body: body

        required property var modelData
        readonly property var identity: JSON.parse(modelData)
        readonly property var targetScreen: ShellLayout.screenForName(identity[0])
        readonly property var resolvedConfig: SettingsData.getDockConfig(identity[1])
        // Keep the last resolved config so the body never sees a shapeless one while the delegate is torn down.
        property var config: resolvedConfig
        onResolvedConfigChanged: if (resolvedConfig)
            config = resolvedConfig

        screen: dock.targetScreen
        color: "transparent"

        WlrLayershell.namespace: "dms:dock"
        WlrLayershell.layer: body.editMode || body.usesOverlayLayer || (body.dockLauncherExpanded && SettingsData.launcherUseOverlayLayer) ? WlrLayer.Overlay : WlrLayer.Top

        // Edit mode expands anchors over the whole screen; dock launcher grows implicit size so exclusiveZone stays locked and tiled windows never shift.
        anchors {
            top: body.editMode || (!body.isVertical ? (dock.config.position === SettingsData.Position.Top) : true)
            bottom: body.editMode || (!body.isVertical ? (dock.config.position === SettingsData.Position.Bottom) : true)
            left: body.editMode || (!body.isVertical ? true : (dock.config.position === SettingsData.Position.Left))
            right: body.editMode || (!body.isVertical ? true : (dock.config.position === SettingsData.Position.Right))
        }
        margins.top: SurfaceRecovery.marginNudge(anchors.top)
        margins.bottom: SurfaceRecovery.marginNudge(anchors.bottom)
        margins.left: SurfaceRecovery.marginNudge(anchors.left)
        margins.right: SurfaceRecovery.marginNudge(anchors.right)

        // Hyprland stacks a top layer that maps over a covering fullscreen window above it.
        property bool fullscreenMapReleased: false
        readonly property bool mapHeldByFullscreen: !fullscreenMapReleased && WlrLayershell.layer === WlrLayer.Top && CompositorService.fullscreenCoversTopLayer(dock.targetScreen)
        onMapHeldByFullscreenChanged: if (!mapHeldByFullscreen)
            fullscreenMapReleased = true
        visible: !mapHeldByFullscreen && !!resolvedConfig && (resolvedConfig.enabled || (resolvedConfig.openOnOverview && CompositorService.supportsNativeOverview))
        WlrLayershell.keyboardFocus: PopoutManager.screenshotActive ? WlrKeyboardFocus.None : (body.editMode || body.launcherOpen) ? WlrKeyboardFocus.Exclusive : body.interactionActive ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        implicitWidth: body.surfaceImplicitWidth
        implicitHeight: body.surfaceImplicitHeight
        readonly property bool manualPlacement: body.editMode || (body.isVertical && dock.config.mode === "taskbar")
        exclusiveZone: manualPlacement ? -1 : body.surfaceExclusiveZone

        Component.onCompleted: {
            fullscreenMapReleased = !mapHeldByFullscreen;
            SurfaceRecovery.track(dock);
            PopoutService.registerDockLauncherHost(body);
        }
        Component.onDestruction: {
            PopoutService.unregisterDockLauncherHost(body);
            SurfaceRecovery.untrack(dock);
        }

        WindowBlur {
            id: dockBlur
            targetWindow: dock
            blurEnabled: !body.usesConnectedFrameChrome
            surfaceColor: body.surfaceColor
            backdropAlpha: body.editMode ? Theme.scrimAlpha : 0
            blurX: body.blurX
            blurY: body.blurY
            blurWidth: body.blurWidth
            blurHeight: body.blurHeight
            blurRadius: body.blurRadius
            extraRegions: notchBlur.item ? [notchBlur.item, body.iconBlurRegion] : [body.iconBlurRegion]
        }

        LazyLoader {
            id: notchBlur
            active: body.notch && dockBlur.effectiveRegion !== null

            DockNotchRegion {
                edge: body.connectedBarSide
                bodyRect: Qt.rect(body.blurX, body.blurY, body.blurWidth, body.blurHeight)
                bodyRadius: body.blurRadius
                joinRadius: body.notchRadius
            }
        }

        mask: body.editMode || body.launcherOpen ? null : bodyMask

        Region {
            id: bodyMask
            item: body.inputMaskItem
        }

        DockBody {
            id: body
            anchors.fill: parent
            config: dock.config
            hostWindow: dock
            modelData: dock.targetScreen
            contextMenu: dockVariants.contextMenu
            trashContextMenu: dockVariants.trashContextMenu
        }

        EdgeExclusion {
            screen: dock.targetScreen
            edge: body.connectedBarSide
            exclusionSize: (dock.manualPlacement || body.frameDockExclusionActive) && body.shouldReserveDockSpace ? body.dockReserveZone : 0
            layerNamespace: "dms:dock-exclusion"
        }
    }
}
