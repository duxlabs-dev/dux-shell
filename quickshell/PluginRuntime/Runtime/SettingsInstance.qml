pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Sandbox
import qs.Runtime

// The plugin's own settings page, drawn here and shown in the shell's settings window. The
// shell says how wide it is; the page says how tall.
Scope {
    id: root

    required property string instanceId
    required property string pluginId
    readonly property var props: Bridge.instanceProps[instanceId] ?? ({})
    property Item page: null

    Component.onCompleted: {
        page = Surfaces.create(root.pluginId, "settings", holder, {});
        if (page)
            page.width = Qt.binding(() => holder.width);
    }

    SandboxWindow {
        name: "settings:" + root.instanceId
        visible: root.page !== null && (root.props.width ?? 0) > 0
        color: "transparent"
        implicitWidth: Math.max(1, root.props.width ?? 1)
        // With room below the page for its menus, which the shell leaves out of what it shows.
        implicitHeight: Math.max(1, Math.ceil(root.page?.implicitHeight ?? 1)) + (Bridge.shell.menuRoom ?? 0)

        Item {
            id: holder
            width: parent.width
            height: parent.height - (Bridge.shell.menuRoom ?? 0)
        }
    }
}
