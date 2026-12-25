import QtQml

QtObject {
    property var row: ({})
    readonly property int id: row.id ?? 0
    readonly property string name: row.name ?? ""
    readonly property string description: row.description ?? ""
    readonly property int x: row.x ?? 0
    readonly property int y: row.y ?? 0
    readonly property int width: row.width ?? 0
    readonly property int height: row.height ?? 0
    readonly property real scale: row.scale ?? 1
    readonly property bool focused: row.focused ?? false
    readonly property var lastIpcObject: row.lastIpcObject ?? ({})
    readonly property QtObject activeWorkspace: Hyprland.workspaces.values.find(workspace => workspace.id === row.activeWorkspace) ?? null
    readonly property QtObject specialWorkspace: Hyprland.workspaces.values.find(workspace => workspace.id === row.specialWorkspace) ?? null
}
