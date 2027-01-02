pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Services
import "LayoutResolver.js" as Resolver
import "CornerClearance.js" as CornerClearance
import "NotchMenubar.js" as NotchMenubar

Singleton {
    id: root

    property var realScreens: []
    readonly property var screens: {
        WlrOutputService.outputs;
        CacheData.screenModels;
        return realScreens.map(screen => root.screenIdentity(screen));
    }

    function screenModel(screen) {
        if (!screen)
            return "";
        const cached = (CacheData.screenModels || {})[screen.name] || "";
        return Resolver.screenModel(screen, WlrOutputService.getOutput(screen.name), cached);
    }

    function screenIdentity(screen) {
        if (!screen)
            return null;
        const legacyModel = typeof screen.legacyModel === "string" ? screen.legacyModel : (typeof screen.model === "string" ? screen.model : "");
        return {
            name: screen.name,
            model: root.screenModel(screen),
            legacyModel: legacyModel,
            x: screen.x,
            y: screen.y,
            width: screen.width,
            height: screen.height,
            scale: CompositorService.getScreenScale(screen)
        };
    }
    readonly property var primaryBar: SettingsData.getPrimaryBarConfig()
    property string maximizedScreens: ""
    readonly property var layouts: screens.map(screen => {
        const maximized = !!screen.name && root.maximizedScreens.split("\n").includes(screen.name);
        const screenCutout = DMSService.notchCutout(screen, screen.scale);
        const notchHeight = screenCutout?.height ?? 0;
        return Resolver.resolveScreen(SettingsData.barConfigs.map(config => {
            const flattened = maximized && (config.maximizeDetection ?? true);
            const notchBlackout = NotchMenubar.isActive(config, screenCutout);
            const gothRadius = config.gothCornersEnabled && !flattened ? Math.max(0, config.gothCornerRadiusOverride ? config.gothCornerRadiusValue ?? 12 : Theme.windowRadius) : 0;
            const notchCornerWing = notchBlackout ? NotchMenubar.topCornerRadius(config, screenCutout, screen.scale) : 0;
            const islandNotch = SettingsData.islandMeetsNotch(config) ? notchHeight : 0;
            return {
                config,
                flattened,
                notchBlackout,
                barThickness: Theme.barThickness(config.innerPadding ?? SettingsData.barInnerPaddingDefault, screen.scale),
                notchBlackoutThickness: notchBlackout ? NotchMenubar.thickness(config, screenCutout, screen.scale) : 0,
                wingSize: root.barSpansEdge(config) ? gothRadius : 0,
                notchBlackoutWingSize: notchBlackout ? (notchCornerWing > 0 ? notchCornerWing : gothRadius) : 0,
                popupThickness: Theme.barThickness(Resolver.option(config, "innerPadding", root.primaryBar, SettingsData.barInnerPaddingDefault), screen.scale),
                islandThickness: Resolver.islandThickness(SettingsData.islandSettings(config), SettingsData.islandDefaultsFor(config), islandNotch),
                islandReserve: Resolver.islandReserve(SettingsData.islandSettings(config), SettingsData.islandDefaultsFor(config), islandNotch),
                islandFloating: SettingsData.islandSetting(config, "islandFloating"),
                islandPlacement: SettingsData.islandFreePlacement(config) ? "free" : "edge",
                islandSatellites: SettingsData.islandSetting(config, "islandSatellitesEnabled")
            };
        }), screen, {
            screens: root.screens,
            displayNameMode: SettingsData.displayNameMode,
            framePreferences: SettingsData.frameScreenPreferences,
            effectiveFrameEnabled: FrameTransitionState.effectiveFrameEnabled,
            effectiveConnected: FrameTransitionState.effectiveConnectedFrameModeActive,
            frameThickness: SettingsData.frameThickness,
            frameBarSize: SettingsData.frameBarSize,
            notchHeight
        });
    })
    // The camera notch a docked top island must clear on this screen, in logical px.
    function islandNotchHeight(screen, scale, config) {
        return SettingsData.islandMeetsNotch(config) ? DMSService.notchCutout(screen, scale)?.height ?? 0 : 0;
    }
    // Largest screen-corner radius that clears window corners and floating bars on every screen.
    readonly property real screenCornerLimit: CornerClearance.screenLimit(layouts, Theme.windowCornerLimit, Theme.windowRadius, config => root.barSpansEdge(config))
    readonly property var islandKeys: layouts.reduce((keys, layout) => keys.concat(layout.instances.filter(instance => instance.hostsIsland && !instance.free).map(instance => instance.key)), [])
    readonly property var freeIslandKeys: layouts.reduce((keys, layout) => keys.concat(layout.instances.filter(instance => instance.free).map(instance => instance.key)), [])
    readonly property bool hasNotchScreenCorners: realScreens.some(screen => notchCornersForScreen(screen) !== null)

    function notchCornersForScreen(screen) {
        const layout = forScreen(screen);
        if (!layout)
            return null;
        if (FrameTransitionState.effectiveFrameEnabled && SettingsData.isScreenInPreferences(screen, SettingsData.frameScreenPreferences))
            return null;
        const scale = layout.screen.scale || 1;
        const screenCutout = DMSService.notchCutout(layout.screen, scale);
        if (!screenCutout)
            return null;
        for (const instance of layout.instances) {
            if (!instance.notchBlackout || instance.kind !== "bar")
                continue;
            const config = layout.bars.find(input => input.config.id === instance.barId)?.config;
            if (!NotchMenubar.cornersActive(config, screenCutout))
                continue;
            return {
                barConfig: config,
                radius: NotchMenubar.cornerRadius(config, scale)
            };
        }
        return null;
    }

    onScreensChanged: updateMaximizedScreens()
    Component.onCompleted: {
        updateRealScreens();
        updateMaximizedScreens();
    }

    Connections {
        target: Quickshell
        function onScreensChanged() {
            root.updateRealScreens();
        }
    }

    Connections {
        target: CompositorService
        function onIsHyprlandChanged() {
            root.updateRealScreens();
        }
        function onToplevelsChanged() {
            root.updateMaximizedScreens();
        }
        function onWorkspaceStateChanged() {
            root.updateMaximizedScreens();
        }
    }

    function updateMaximizedScreens() {
        maximizedScreens = Quickshell.screens.filter(screen => CompositorService.maximizedWindowOnScreen(screen.name)).map(screen => screen.name).join("\n");
    }

    // Qt's placeholder screen has no name; Hyprland adds a FALLBACK head once the last output is gone.
    function isRealScreen(screen) {
        if (!screen?.name)
            return false;
        return !(CompositorService.isHyprland && screen.name === "FALLBACK");
    }

    // Emit only on real changes: removed-screen delegates outlive the event until deleteLater and rebind on a dangling screen.
    function updateRealScreens() {
        const next = Quickshell.screens.filter(screen => isRealScreen(screen));
        if (next.length === realScreens.length && next.every((screen, i) => screen === realScreens[i]))
            return;
        realScreens = next;
    }

    function barSpansEdge(config) {
        return (config?.barLengthMode ?? "full") === "full" && (config?.barLengthPadding ?? 0) <= 0;
    }

    function forScreen(screen) {
        const name = typeof screen === "string" ? screen : screen?.name;
        return layouts.find(layout => layout.screen.name === name) ?? null;
    }

    function screenForName(name) {
        return Quickshell.screens.find(screen => screen.name === name) ?? null;
    }

    function instance(key) {
        const [screenName, barId] = JSON.parse(key);
        return forScreen(screenName)?.instances.find(instance => instance.barId === barId) ?? null;
    }

    function forConfig(screen, barId) {
        return forScreen(screen)?.instances.find(instance => instance.barId === barId) ?? null;
    }

    function edge(screen, side) {
        return forScreen(screen)?.edges[side] ?? null;
    }

    function assignedScreens(config) {
        return realScreens.filter(screen => coversScreen(config, screen));
    }

    function coversScreen(config, screen) {
        return Resolver.coversScreen(config, root.screenIdentity(screen), screens, SettingsData.displayNameMode);
    }

    function standaloneScreens(barId) {
        return realScreens.filter(screen => forScreen(screen)?.instances.some(instance => instance.barId === barId && instance.kind === "bar"));
    }

    function hostedScreens(barId) {
        return realScreens.filter(screen => forScreen(screen)?.instances.some(instance => instance.barId === barId && Resolver.hostsBarWindow(instance)));
    }

    function frameKeys(screen) {
        const instances = forScreen(screen)?.instances ?? [];
        const order = ["left", "right", "top", "bottom"];
        return instances.filter(instance => instance.kind === "frame").sort((a, b) => order.indexOf(a.edge) - order.indexOf(b.edge)).map(instance => instance.key);
    }

    function barEdges(screen, overlayOnly) {
        return Resolver.edges.filter(side => edge(screen, side)?.bars.some(config => !overlayOnly || config.useOverlayLayer));
    }

    function islandConfigs(screen) {
        return forScreen(screen)?.islands.map(input => input.config) ?? [];
    }

    function frameReservation(screen, side) {
        const band = edge(screen, side);
        if (SettingsData.frameShowOnOverview && CompositorService.overviewActiveOnScreen(screen))
            return band?.overviewFrameReservation ?? 0;
        return band?.frameReservation ?? 0;
    }

    function frameContentInset(screen, barId, side) {
        const layout = forScreen(screen);
        const band = layout?.edges[side];
        if (!band?.occupancy)
            return null;
        const instance = forConfig(screen, barId);
        return Math.max(0, band.occupancy - (instance?.kind === "frame" ? 0 : instance?.margins[side] ?? 0));
    }

    function adjacentBar(screen, side, config) {
        return Resolver.adjacentBar(forScreen(screen), side, config);
    }

    function dockAdjacentThickness(screen, side) {
        const layout = forScreen(screen);
        return (layout?.instances ?? []).filter(instance => instance.edge === side).reduce((sum, instance) => sum + instance.reservation, 0);
    }

    // non-manual layouts let the compositor stack exclusive zones, so the bar that was mapped later is the tucked one
    function adjacentCover(screen, side, config, length) {
        const layout = forScreen(screen);
        const neighbour = adjacentBar(screen, side, config);
        if (!layout || !neighbour)
            return null;
        const opposite = {
            top: "bottom",
            bottom: "top",
            left: "right",
            right: "left"
        }[side];
        const near = layout.edges[side].reservation;
        const far = adjacentBar(screen, opposite, config) ? layout.edges[opposite].reservation : 0;
        const deficit = (side === "top" || side === "bottom" ? layout.screen.height : layout.screen.width) - length;
        const order = id => layout.instances.find(instance => instance.barId === id)?.configOrder ?? 0;
        let tucked;
        if (deficit >= near + far - 1)
            tucked = true;
        else if (deficit < near - 1)
            tucked = false;
        else if (Math.abs(near - far) > 1)
            tucked = Math.abs(deficit - near) <= 1;
        else
            tucked = order(neighbour.config.id) < order(config?.id);
        return {
            reach: dockAdjacentThickness(screen, side),
            wing: layout.instances.find(instance => instance.barId === neighbour.config.id)?.wingSize ?? neighbour.wingSize ?? 0,
            tucked
        };
    }

    function adjacentInfo(screen, config, includeAutoHide) {
        return Resolver.adjacentInfo(forScreen(screen), config, primaryBar, includeAutoHide);
    }

    function barBounds(screen, thickness, position, config) {
        const appearance = config ?? primaryBar;
        const layout = forScreen(screen);
        const instance = layout?.instances.find(entry => entry.barId === appearance?.id) ?? null;
        const blackout = instance?.notchBlackout ?? false;
        const scale = layout?.screen?.scale || 1;
        const screenCutout = layout ? DMSService.notchCutout(layout.screen, scale) : null;
        const notchCornerWing = blackout && !SettingsData.connectedFrameModeActive ? NotchMenubar.topCornerRadius(appearance, screenCutout, scale) : 0;
        const radius = (appearance?.gothCornerRadiusOverride ?? false) ? (appearance?.gothCornerRadiusValue ?? 12) : Theme.windowRadius;
        const wing = notchCornerWing > 0 ? notchCornerWing : ((appearance?.gothCornersEnabled ?? false) && (blackout || barSpansEdge(appearance)) ? Math.max(0, radius) : 0);
        const edge = position === undefined ? (primaryBar?.position ?? 0) : position;
        return Resolver.barBounds(layout, thickness, edge, config, primaryBar, SettingsData.connectedFrameModeActive, wing);
    }

    function surfaceOrigin(screen, width, height, anchors, margins) {
        return Resolver.surfaceOrigin(forScreen(screen) ?? {
            screen
        }, width, height, anchors, margins);
    }

    function popupTrigger(pos, screen, thickness, width, spacing, position, config) {
        config = Resolver.popupConfig(forScreen(screen), config);
        const edge = position === undefined ? (primaryBar?.position ?? 0) : position;
        const gap = spacing === undefined ? (primaryBar?.spacing ?? 4) : spacing;
        const trigger = Resolver.popupTrigger(pos, screen, thickness, width, gap, edge, config, primaryBar, CompositorService.usesConnectedFrameChromeForScreen(screen));
        const offset = forScreen(screen)?.instances.find(instance => instance.barId === config?.id)?.rowOffset ?? 0;
        switch (edge) {
        case 0:
            trigger.y += offset;
            break;
        case 1:
            trigger.y -= offset;
            break;
        case 2:
            trigger.x += offset;
            break;
        case 3:
            trigger.x -= offset;
            break;
        }
        return trigger;
    }

    function positionChoices(config) {
        return Resolver.availablePositions(layouts.filter(layout => coversScreen(config, layout.screen)), config);
    }
}
