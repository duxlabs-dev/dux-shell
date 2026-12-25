import QtQml
import qs.Services

QtObject {
    property var row: ({})
    readonly property string address: row.address ?? ""
    readonly property string title: row.title ?? ""
    readonly property bool activated: row.activated ?? false
    readonly property bool urgent: row.urgent ?? false
    readonly property var lastIpcObject: row.lastIpcObject ?? ({})
    readonly property QtObject handle: this
    // The same object as in CompositorService and ToplevelManager.
    readonly property QtObject wayland: CompositorService.windows.values.find(toplevel => toplevel.row.id === row.window) ?? null
    readonly property QtObject workspace: Hyprland.workspaces.values.find(workspace => workspace.id === row.workspace) ?? null
    readonly property QtObject monitor: Hyprland.monitors.values.find(monitor => monitor.name === row.monitor) ?? null
}
