pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Sandbox
import qs.Common
import qs.Runtime
import qs.Services

// One place the shell shows the plugin's widget: a bar, a dock or the control center.
// Holds the plugin's component for it and the windows the shell draws from.
Scope {
    id: root

    readonly property var log: Log.scoped("Widget")

    required property string instanceId
    required property string pluginId
    readonly property var props: Bridge.instanceProps[instanceId] ?? ({})
    property Item widget: null
    // The shell's places for this instance's content that are on screen now, by name, with
    // what the shell said when it opened each: popout, attached, ccExpanded, ccDetail.
    property var open: ({})

    readonly property Component pillContent: widget ? (widget.isVertical ? widget.verticalBarPill : widget.horizontalBarPill) : null

    // What the shell needs to draw its side: the default pill, the control center tile and
    // which of the pill's actions and content exist.
    readonly property var report: widget ? ({
            pillIcon: widget.pillIcon,
            pillText: widget.pillText,
            pillActive: widget.pillActive,
            pillSpinning: widget.pillSpinning,
            pillIconColor: String(widget.pillIconColor),
            pillTextColor: String(widget.pillTextColor),
            customPill: pillContent !== null,
            hasPopout: widget.popoutContent !== null,
            popoutWidth: widget.popoutWidth,
            popoutHeight: widget.popoutHeight,
            hasAttached: widget.attachedContent !== null,
            clickAction: widget.pillClickAction !== null,
            rightClickAction: widget.pillRightClickAction !== null,
            middleClickAction: widget.pillMiddleClickAction !== null,
            wheelAction: widget.pillWheelAction !== null,
            dropAction: widget.pillDropAction !== null,
            visible: widget.effectiveVisible,
            layerNamespace: widget.layerNamespacePlugin,
            ccIcon: widget.ccWidgetIcon,
            ccPrimaryText: widget.ccWidgetPrimaryText,
            ccSecondaryText: widget.ccWidgetSecondaryText,
            ccIsActive: widget.ccWidgetIsActive,
            ccIsToggle: widget.ccWidgetIsToggle,
            hasCcExpanded: widget.ccExpandedContent !== null,
            ccExpandedMinimumHeight: widget.ccExpandedMinimumHeight,
            hasCcDetail: widget.ccDetailContent !== null,
            ccDetailHeight: widget.ccDetailHeight
        }) : null

    property bool reportQueued: false

    onReportChanged: {
        if (reportQueued)
            return;
        reportQueued = true;
        Qt.callLater(sendReport);
    }

    function sendReport() {
        reportQueued = false;
        if (report)
            Bridge.send("instance.state", {
                id: instanceId,
                state: report
            });
    }

    function tell(name, data) {
        Bridge.send("instance.message", {
            id: instanceId,
            name: name,
            data: data ?? null
        });
    }

    readonly property var forwarded: ["section", "widgetThickness", "barThickness", "barSpacing", "axis", "barConfig", "parentScreen", "isFirst", "isLast", "isLeftBarEdge", "isRightBarEdge", "isTopBarEdge", "isBottomBarEdge", "sectionSpacing", "segmentRole", "crossEdgeExtension", "attachedActive"]

    // The worker's own screen of that name, for a plugin that may put windows on the screens:
    // it can then show one on the screen its widget is on. Any other has the screen as data.
    function screenFor(data) {
        return Quickshell.screens.find(screen => screen.name === data?.name) ?? data;
    }

    function applyProps() {
        if (!widget)
            return;
        widget.surfaceContext = props.surfaceContext ? context : null;
        for (const name of forwarded) {
            if (props[name] !== undefined && name in widget)
                widget[name] = name === "parentScreen" ? screenFor(props[name]) : props[name];
        }
        // A plugin with variants declares these itself, as the shell's widget host expects.
        if ("variantId" in widget)
            widget.variantId = typeof widget.variantId === "string" ? (props.variantId ?? "") : (props.variantId || null);
        if ("variantData" in widget && props.variantId)
            widget.variantData = PluginService.getPluginVariantData(root.pluginId, props.variantId);
    }

    onPropsChanged: applyProps()

    function setOpen(name, data) {
        const next = Object.assign({}, open);
        if (data === null)
            delete next[name];
        else
            next[name] = data;
        open = next;
        if (name === "popout" && widget)
            widget.popoutOpen = data !== null;
    }

    // A pill action takes where the pill is, as the shell's own pills pass it, or nothing.
    function runAction(action, data) {
        if (typeof action !== "function")
            return;
        if (Number.isFinite(data?.x) && Number.isFinite(data.y))
            Bridge.pill = Object.assign({
                screen: props.parentScreen?.name ?? ""
            }, data);
        try {
            if (action.length === 0)
                action();
            else
                action(data?.x ?? 0, data?.y ?? 0, data?.width ?? 0, data?.section ?? widget.section, widget.parentScreen);
        } catch (e) {
            log.warn("plugin action failed:", e);
        }
    }

    function call(action, argument) {
        if (typeof action !== "function")
            return;
        try {
            action(argument);
        } catch (e) {
            log.warn("plugin action failed:", e);
        }
    }

    // What a plugin reads and calls as surfaceContext: where it is shown, as data.
    QtObject {
        id: context

        readonly property var data: root.props.surfaceContext ?? ({})
        readonly property string kind: data.kind ?? "bar"
        readonly property string configId: data.configId ?? ""
        readonly property bool isVertical: data.isVertical ?? false
        readonly property bool revealed: data.live ?? true
        readonly property bool live: data.live ?? true
        readonly property bool editMode: data.editMode ?? false
        readonly property bool inlineExpansion: data.inlineExpansion ?? false
        readonly property real thickness: root.props.barThickness ?? 48
        readonly property real widgetThickness: root.props.widgetThickness ?? thickness
        readonly property var axis: root.props.axis ?? null
        readonly property var screen: root.props.parentScreen ?? null
        readonly property var config: root.props.barConfig ?? null

        function ensureVisible(item) {
            root.tell("ensureVisible");
        }

        function requestExpansion(item) {
            if (kind !== "dock")
                return false;
            root.tell("requestExpansion");
            return true;
        }

        function dismissExpansion() {
            root.tell("dismissExpansion");
        }

        function screenPoint(item, x, y) {
            return null;
        }

        function popupAnchor(item, section) {
            return null;
        }

        function positionPopout(popout, item, section) {
            return false;
        }
    }

    // What popout content gets as parentPopout.
    QtObject {
        id: popoutHandle

        readonly property bool shouldBeVisible: "popout" in root.open

        function close() {
            root.widget?.closePopout();
        }
    }

    Connections {
        target: Bridge

        function onInstanceEvent(id, name, data) {
            if (id !== root.instanceId || !root.widget)
                return;
            switch (name) {
            case "click":
                root.runAction(root.widget.pillClickAction, data);
                return;
            case "rightClick":
                root.runAction(root.widget.pillRightClickAction, data);
                return;
            case "middleClick":
                root.runAction(root.widget.pillMiddleClickAction, data);
                return;
            case "wheel":
                root.call(root.widget.pillWheelAction, {
                    angleDelta: Qt.point(data?.dx ?? 0, data?.dy ?? 0),
                    modifiers: data?.modifiers ?? 0,
                    accepted: true
                });
                return;
            case "drop":
                root.call(root.widget.pillDropAction, {
                    text: data?.text ?? "",
                    urls: data?.urls ?? [],
                    hasText: !!data?.text,
                    hasUrls: (data?.urls?.length ?? 0) > 0
                });
                return;
            case "ccToggle":
                root.widget.ccWidgetToggled();
                return;
            case "ccExpanded":
                root.widget.ccWidgetExpanded();
                return;
            case "open":
                root.setOpen(data.name, data);
                return;
            case "close":
                root.setOpen(data.name, null);
                return;
            }
        }
    }

    Connections {
        target: root.widget

        function onClosePopoutRequested(immediately) {
            root.tell("closePopout", {
                immediately: immediately
            });
        }

        function onTriggerPopoutRequested(hover) {
            root.tell("triggerPopout", {
                hover: hover
            });
        }
    }

    Component.onCompleted: {
        widget = Surfaces.create(root.pluginId, "widget", holder, {
            widgetInstanceId: instanceId
        });
        applyProps();
    }

    Item {
        id: holder
    }

    SandboxWindow {
        name: "pill:" + root.instanceId
        visible: root.pillContent !== null
        implicitWidth: pillLoader.item ? Math.ceil(pillLoader.item.implicitWidth) : 1
        implicitHeight: pillLoader.item ? Math.ceil(pillLoader.item.implicitHeight) : 1

        Loader {
            id: pillLoader
            anchors.centerIn: parent
            sourceComponent: root.pillContent
        }
    }

    SandboxWindow {
        name: "popout:" + root.instanceId
        visible: "popout" in root.open && !!root.widget?.popoutContent
        implicitWidth: Math.max(1, root.open.popout?.width ?? 1)
        // With room below the content for its menus, which the shell leaves out of what it shows.
        implicitHeight: (popoutLoader.item ? Math.max(1, Math.ceil(popoutLoader.item.implicitHeight)) : 1) + (Bridge.shell.menuRoom ?? 0)

        Loader {
            id: popoutLoader

            property string pluginId: root.pluginId

            width: parent.width
            active: "popout" in root.open
            sourceComponent: root.widget?.popoutContent ?? null

            onLoaded: {
                if (!item)
                    return;
                if ("closePopout" in item)
                    item.closePopout = () => root.widget.closePopout();
                if ("parentPopout" in item)
                    item.parentPopout = popoutHandle;
                item.forceActiveFocus();
            }
        }
    }

    // The three below are sized by the shell: the dock's panel and the control center's tile
    // and detail area decide how much room the content gets.
    SandboxWindow {
        name: "attached:" + root.instanceId
        visible: "attached" in root.open && !!root.widget?.attachedContent

        Loader {
            anchors.fill: parent
            active: "attached" in root.open
            sourceComponent: root.widget?.attachedContent ?? null
            onLoaded: item?.forceActiveFocus()
        }
    }

    SandboxWindow {
        name: "ccExpanded:" + root.instanceId
        visible: "ccExpanded" in root.open && !!root.widget?.ccExpandedContent

        Loader {
            anchors.fill: parent
            active: "ccExpanded" in root.open
            sourceComponent: root.widget?.ccExpandedContent ?? null
            onLoaded: {
                if (item && "tile" in item)
                    item.tile = Qt.binding(() => root.open.ccExpanded?.details ?? null);
            }
        }
    }

    SandboxWindow {
        name: "ccDetail:" + root.instanceId
        visible: "ccDetail" in root.open && !!root.widget?.ccDetailContent

        Loader {
            anchors.fill: parent
            active: "ccDetail" in root.open
            sourceComponent: root.widget?.ccDetailContent ?? null
        }
    }
}
