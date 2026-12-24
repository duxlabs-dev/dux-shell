pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Sandbox
import qs.Common
import qs.Services
import qs.Modules.Plugins
import "../../../Common/PluginShared.js" as PluginShared

// The shell's stand-in for a sandboxed plugin's widget. The pill, its popout frame, the dock's
// attached panel and the control center tile are the shell's; what goes inside comes from the
// plugin's worker, as state for the standard pill and tile or as a surface.
PluginComponent {
    id: root

    readonly property var session: PluginSandboxService.sessions[pluginId] ?? null
    readonly property string instanceId: _instanceId
    readonly property var remote: session ? (session.instanceStates[instanceId] ?? session.kindStates.widget ?? null) : null
    property string _instanceId: ""
    property var _registered: null

    // Set by the widget host for "pluginId:variantId".
    property var variantId: null
    property var variantData: null

    function _plain(source, limit) {
        const out = {};
        if (!source)
            return out;
        for (const key in source) {
            const value = source[key];
            if (typeof value === "number" || typeof value === "boolean" || (typeof value === "string" && value.length <= limit))
                out[key] = value;
        }
        return out;
    }

    // Where this instance is shown, as much of it as is plain data about the bar itself.
    readonly property var instanceProps: ({
            kind: "widget",
            surfaceContext: root.surfaceContext ? {
                kind: root.surfaceContext.kind,
                configId: root.surfaceContext.configId,
                isVertical: root.surfaceContext.isVertical,
                live: root.surfaceContext.live,
                editMode: root.surfaceContext.editMode,
                inlineExpansion: root.surfaceContext.inlineExpansion
            } : null,
            axis: root.axis ? {
                isVertical: root.axis.isVertical ?? false,
                edge: root.axis.edge ?? ""
            } : null,
            section: root.section,
            widgetThickness: root.widgetThickness,
            barThickness: root.barThickness,
            barSpacing: root.barSpacing,
            barConfig: root.barConfig ? root._plain(root.barConfig, 64) : null,
            parentScreen: root.parentScreen ? {
                name: root.parentScreen.name,
                width: root.parentScreen.width,
                height: root.parentScreen.height
            } : null,
            isFirst: root.isFirst,
            isLast: root.isLast,
            isLeftBarEdge: root.isLeftBarEdge,
            isRightBarEdge: root.isRightBarEdge,
            isTopBarEdge: root.isTopBarEdge,
            isBottomBarEdge: root.isBottomBarEdge,
            sectionSpacing: root.sectionSpacing,
            segmentRole: root.segmentRole,
            crossEdgeExtension: root.crossEdgeExtension,
            attachedActive: root.attachedActive,
            variantId: typeof root.variantId === "string" ? root.variantId : ""
        })

    layerNamespacePlugin: remote?.layerNamespace ?? "plugin"

    pillIcon: remote?.pillIcon ?? ""
    pillText: remote?.pillText ?? ""
    pillActive: remote?.pillActive ?? false
    pillSpinning: remote?.pillSpinning ?? false
    pillIconColor: remote?.pillIconColor || (pillActive ? Theme.widgetActiveIconColor : Theme.widgetIconColor)
    pillTextColor: remote?.pillTextColor || (pillActive ? Theme.widgetActiveTextColor : Theme.widgetTextColor)
    popoutWidth: remote?.popoutWidth ?? 400
    popoutHeight: remote?.popoutHeight ?? 0

    horizontalBarPill: remote?.customPill ? pillSurface : null
    verticalBarPill: remote?.customPill ? pillSurface : null
    popoutContent: remote?.hasPopout ? popoutSurface : null
    attachedContent: remote?.hasAttached ? attachedSurface : null

    // Written with the pill's place as arguments, so that the shell works it out and the
    // plugin's own action gets it, as it would inside the shell.
    pillClickAction: remote?.clickAction ? (x, y, width, section, screen) => root.forwardAction("click", x, y, width, section) : null
    pillRightClickAction: remote?.rightClickAction ? (x, y, width, section, screen) => root.forwardAction("rightClick", x, y, width, section) : null
    pillMiddleClickAction: remote?.middleClickAction ? (x, y, width, section, screen) => root.forwardAction("middleClick", x, y, width, section) : null
    pillWheelAction: remote?.wheelAction ? wheel => root.forward("wheel", {
            dx: wheel.angleDelta.x,
            dy: wheel.angleDelta.y,
            modifiers: wheel.modifiers
        }) : null
    // Only what was dropped as text or as links crosses over, on the user's own drop.
    pillDropAction: remote?.dropAction ? drop => root.forward("drop", {
            text: drop.hasText ? String(drop.text).slice(0, 65536) : "",
            urls: drop.hasUrls ? drop.urls.slice(0, 64).map(url => String(url)) : []
        }) : null

    ccWidgetIcon: remote?.ccIcon ?? ""
    ccWidgetPrimaryText: remote?.ccPrimaryText ?? ""
    ccWidgetSecondaryText: remote?.ccSecondaryText ?? ""
    ccWidgetIsActive: remote?.ccIsActive ?? false
    ccWidgetIsToggle: remote?.ccIsToggle ?? true
    ccExpandedContent: remote?.hasCcExpanded ? ccExpandedSurface : null
    ccExpandedMinimumHeight: remote?.ccExpandedMinimumHeight ?? Theme.listItemHeight
    ccDetailContent: remote?.hasCcDetail ? ccDetailSurface : null
    ccDetailHeight: remote?.ccDetailHeight ?? 250

    onCcWidgetToggled: forward("ccToggle")
    onCcWidgetExpanded: forward("ccExpanded")

    function forward(name, data) {
        session?.sendEvent(instanceId, name, data);
    }

    function forwardAction(name, x, y, width, section) {
        forward(name, {
            x: x,
            y: y,
            width: width,
            section: section
        });
    }

    function register() {
        if (!session || !pluginId)
            return;
        if (!_instanceId)
            _instanceId = pluginId + "-" + Math.random().toString(36).slice(2, 10);
        _registered = session;
        session.setInstance(_instanceId, instanceProps);
    }

    function unregister() {
        if (_registered && _instanceId)
            _registered.removeInstance(_instanceId);
        _registered = null;
    }

    onSessionChanged: {
        if (_registered && _registered !== session)
            _registered = null;
        register();
    }
    onInstancePropsChanged: register()
    Component.onCompleted: register()
    Component.onDestruction: unregister()

    readonly property bool remoteVisible: remote?.visible ?? true
    onRemoteVisibleChanged: remoteVisible ? clearVisibilityOverride() : setVisibilityOverride(false)

    Connections {
        target: root.session

        function onPopoutCloseRequested(id) {
            if (id === root.instanceId)
                root.closePopout();
        }

        function onInstanceMessage(id, name, data) {
            if (id !== root.instanceId)
                return;
            switch (name) {
            case "closePopout":
                if (data?.immediately === true)
                    root.closePopoutImmediately();
                else
                    root.closePopout();
                return;
            case "triggerPopout":
                if (data?.hover === true)
                    root.triggerHoverPopout();
                else
                    root.triggerPopout();
                return;
            case "ensureVisible":
                root.surfaceContext?.ensureVisible(root);
                return;
            case "requestExpansion":
                if (root.attachedContent)
                    root.surfaceContext?.requestExpansion(root);
                return;
            case "dismissExpansion":
                if (root.attachedActive)
                    root.surfaceContext.dismissExpansion();
                return;
            }
        }
    }

    Component {
        id: pillSurface

        // The shell's pill takes the clicks; the worker only draws.
        SandboxSurface {
            sandbox: root.session?.sandbox ?? null
            name: "pill:" + root.instanceId
            enabled: false
        }
    }

    Component {
        id: popoutSurface

        // The worker's window has room below the content for its menus, which is not shown.
        FocusScope {
            property var closePopout: null
            property var parentPopout: null

            implicitWidth: place.implicitWidth
            implicitHeight: Math.max(0, place.implicitHeight - PluginShared.MENU_ROOM)
            clip: true
            focus: true
            Component.onCompleted: place.forceActiveFocus()

            SandboxPlace {
                id: place

                width: parent.width
                session: root.session
                instanceId: root.instanceId
                place: "popout"
                followsWidth: true
                focus: true

                Keys.onEscapePressed: root.closePopout()
            }
        }
    }

    Component {
        id: attachedSurface

        SandboxPlace {
            session: root.session
            instanceId: root.instanceId
            place: "attached"
            fill: true
            focus: true
            Component.onCompleted: forceActiveFocus()
        }
    }

    Component {
        id: ccExpandedSurface

        SandboxPlace {
            // Set by the tile.
            property var tile: null

            session: root.session
            instanceId: root.instanceId
            place: "ccExpanded"
            fill: true
            details: tile ? {
                live: tile.live,
                columns: tile.columns,
                rows: tile.rows,
                contentColor: String(tile.contentColor),
                subtitleColor: String(tile.subtitleColor)
            } : null
        }
    }

    Component {
        id: ccDetailSurface

        SandboxPlace {
            session: root.session
            instanceId: root.instanceId
            place: "ccDetail"
            fill: true
            focus: true
        }
    }
}
