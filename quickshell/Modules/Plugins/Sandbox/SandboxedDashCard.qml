pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Sandbox
import qs.Services
import qs.Modules.DDash
import "../../../PluginRuntime/Runtime/DashTokens.js" as DashTokens

// The shell's stand-in for a sandboxed plugin's card on the dash overview. The grid, the
// card's cell and its edit chrome are the shell's; the worker draws the card.
Item {
    id: root

    // Set by the card's slot, as for a card that runs inside the shell.
    property string pluginId: ""
    property var pluginService: null
    property var popoutService: null
    property var transientSurfaceTracker: null
    property string entryId: ""
    property string instanceId: ""
    property bool live: false
    property bool interactive: true

    readonly property bool clickable: instance.remote?.clickable ?? false
    readonly property bool opensTab: instance.remote?.opensTab ?? true
    readonly property Item focusTarget: clickable ? surface : null

    signal clicked
    signal navFocusRequested

    SandboxInstance {
        id: instance

        readonly property var stored: DashRegistry.storedOptions(root.entryId, root.instanceId)

        pluginId: root.pluginId
        kind: "dashCard"
        props: ({
                entryId: root.entryId,
                cardInstanceId: root.instanceId,
                live: root.live,
                interactive: root.interactive,
                options: DashRegistry.resolvedOptions(root.entryId, stored),
                optionSpecs: DashRegistry.optionSpecs(root.entryId),
                storedOptions: stored,
                metrics: PluginSandboxService.plainSnapshot(DashMetrics, DashTokens.NAMES)
            })

        onMessage: (name, data) => {
            if (name === "clicked" && root.interactive)
                root.clicked();
            else if (name === "navFocusRequested")
                root.navFocusRequested();
        }
    }

    SandboxSurface {
        id: surface

        anchors.fill: parent
        sandbox: instance.sandbox
        name: "dashCard:" + instance.surfaceId
        fill: true
        enabled: root.interactive
    }
}
