pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Sandbox
import qs.Common
import qs.Runtime

// The plugin's dash tab, as the dash shows it. The dash's own frame, its tabs and its edit
// mode are the shell's; this is the tab's content, at the size the dash gives it.
Scope {
    id: root

    required property string instanceId
    required property string pluginId
    readonly property var props: Bridge.instanceProps[instanceId] ?? ({})
    property Item tab: null

    readonly property var report: tab ? ({
            implicitHeight: tab.implicitHeight,
            blocksTabNavigation: tab.blocksTabNavigation ?? false,
            menuActions: (tab.menuActions ?? []).map(action => ({
                        label: String(action?.label ?? ""),
                        iconName: String(action?.iconName ?? ""),
                        enabled: action?.enabled !== false
                    }))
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
        if (!tab)
            return;
        for (const name of ["entryId", "live", "editMode"]) {
            if (props[name] !== undefined && name in tab)
                tab[name] = props[name];
        }
    }

    onPropsChanged: applyProps()

    Connections {
        target: Bridge

        function onInstanceEvent(id, name, data) {
            if (id !== root.instanceId || !root.tab)
                return;
            if (name === "menuAction") {
                const action = (root.tab.menuActions ?? [])[data?.index];
                if (typeof action?.action === "function")
                    action.action();
            } else if (name === "focus") {
                (root.tab.focusTarget ?? holder).forceActiveFocus();
            }
        }
    }

    Connections {
        target: root.tab
        ignoreUnknownSignals: true

        function onTabRequested(id) {
            root.tell("tabRequested", {
                id: String(id)
            });
        }

        function onNavFocusRequested() {
            root.tell("navFocusRequested");
        }
    }

    SandboxWindow {
        name: "dash:" + root.instanceId
        visible: root.tab !== null
        implicitWidth: root.tab?.implicitWidth ?? 1
        implicitHeight: root.tab?.implicitHeight ?? 1

        Item {
            id: holder
            anchors.fill: parent
            focus: true

            // What the tab's own controls leave, as the dash hands a tab its keys.
            Keys.onPressed: event => {
                if (typeof root.tab?.handleKeyEvent === "function" && root.tab.handleKeyEvent(event))
                    event.accepted = true;
            }
        }
    }

    Component.onCompleted: {
        const item = Surfaces.create(root.pluginId, "dash", holder, {});
        if (!item)
            return;
        item.anchors.fill = holder;
        tab = item;
        applyProps();
        (item.focusTarget ?? holder).forceActiveFocus();
    }
}
