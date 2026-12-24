pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Sandbox
import qs.Common
import qs.Runtime

// One card of the plugin's on the dash overview, in the cell the shell gave it.
Scope {
    id: root

    required property string instanceId
    required property string pluginId
    readonly property var props: Bridge.instanceProps[instanceId] ?? ({})
    property Item card: null

    readonly property var report: card ? ({
            clickable: card.clickable ?? false,
            opensTab: card.opensTab ?? true
        }) : null

    onReportChanged: {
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

    function applyProps() {
        if (!card)
            return;
        for (const name of ["entryId", "live", "interactive"]) {
            if (props[name] !== undefined && name in card)
                card[name] = props[name];
        }
        if ("instanceId" in card)
            card.instanceId = props.cardInstanceId ?? "";
    }

    onPropsChanged: applyProps()

    Connections {
        target: root.card
        ignoreUnknownSignals: true

        function onClicked() {
            root.tell("clicked");
        }

        function onNavFocusRequested() {
            root.tell("navFocusRequested");
        }
    }

    SandboxWindow {
        name: "dashCard:" + root.instanceId
        visible: root.card !== null

        Item {
            id: holder
            anchors.fill: parent
        }
    }

    Component.onCompleted: {
        const item = Surfaces.create(root.pluginId, "dashCard", holder, {});
        if (!item)
            return;
        item.anchors.fill = holder;
        card = item;
        applyProps();
    }
}
