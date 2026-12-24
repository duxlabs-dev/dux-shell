pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Sandbox
import qs.Common
import qs.Services
import qs.Modules.DDash
import "../../../PluginRuntime/Runtime/DashTokens.js" as DashTokens

// The shell's stand-in for a sandboxed plugin's dash tab. The dash, its tab bar and its menu
// are the shell's; the worker draws the tab's content into the room the dash gives it.
Item {
    id: root

    // Set by the dash, as for a tab that runs inside the shell.
    property string pluginId: ""
    property var pluginService: null
    property var popoutService: null
    property var dashHost: null
    property var transientSurfaceTracker: null
    property string entryId: ""
    property bool editMode: false
    property var editSession: null
    property bool live: Window.window?.visible ?? false

    readonly property Item focusTarget: surface
    readonly property bool loading: !surface.mapped
    readonly property bool editable: false
    readonly property var addable: []
    readonly property bool sheetShown: false
    readonly property bool blocksTabNavigation: instance.remote?.blocksTabNavigation ?? false
    readonly property var menuActions: (instance.remote?.menuActions ?? []).map((action, index) => ({
                label: action.label,
                iconName: action.iconName,
                enabled: action.enabled,
                action: () => instance.forward("menuAction", {
                        index: index
                    })
            }))

    signal tabRequested(string id)
    signal navFocusRequested

    implicitWidth: DashMetrics.contentWidthFor(SettingsData.showWeekNumber)
    implicitHeight: Math.max(DashMetrics.tabMinHeight, instance.remote?.implicitHeight ?? 0)

    function handleKeyEvent(event) {
        return false;
    }

    function cycleFocus(backwards) {
        return false;
    }

    function restoreFocus() {
        surface.forceActiveFocus(Qt.OtherFocusReason);
        instance.forward("focus");
    }

    SandboxInstance {
        id: instance

        pluginId: root.pluginId
        kind: "dash"
        props: ({
                entryId: root.entryId,
                live: root.live,
                editMode: root.editMode,
                options: DashRegistry.resolvedOptions(root.entryId),
                optionSpecs: DashRegistry.optionSpecs(root.entryId),
                storedOptions: DashRegistry.storedOptions(root.entryId),
                widgetLayout: DashRegistry.widgetLayout(root.entryId),
                entryText: DashRegistry.entry(root.entryId)?.text ?? "",
                entryIcon: DashRegistry.entry(root.entryId)?.icon ?? "",
                metrics: PluginSandboxService.plainSnapshot(DashMetrics, DashTokens.NAMES)
            })

        onMessage: (name, data) => {
            switch (name) {
            case "tabRequested":
                if (typeof data?.id === "string" && data.id.length <= 128)
                    root.tabRequested(data.id);
                return;
            case "navFocusRequested":
                root.navFocusRequested();
                return;
            }
        }
    }

    SandboxSurface {
        id: surface

        anchors.fill: parent
        sandbox: instance.sandbox
        name: "dash:" + instance.surfaceId
        fill: true
        focus: true

        // The dash closes on Escape whatever the tab would do with it.
        Keys.onEscapePressed: root.dashHost?.close()
    }
}
