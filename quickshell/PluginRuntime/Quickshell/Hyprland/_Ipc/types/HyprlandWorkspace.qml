import QtQml
import Quickshell

QtObject {
    id: root

    property var row: ({})
    readonly property int id: row.id ?? 0
    readonly property string address: row.address ?? ""
    readonly property string name: row.name ?? ""
    readonly property int type: row.type ?? 0
    readonly property bool active: row.active ?? false
    readonly property bool focused: row.focused ?? false
    readonly property bool urgent: row.urgent ?? false
    readonly property bool hasFullscreen: row.hasFullscreen ?? false
    readonly property var lastIpcObject: row.lastIpcObject ?? ({})
    readonly property QtObject monitor: Hyprland.monitors.values.find(monitor => monitor.name === row.monitor) ?? null
    readonly property ScriptModel toplevels: ScriptModel {
        values: Hyprland.toplevels.values.filter(toplevel => toplevel.row.workspace === root.id)
    }

    function activate() {
        Hyprland.dispatch(Hyprland.usingLua ? "hl.dsp.focus({ workspace = " + JSON.stringify(name) + " })" : "workspace " + name);
    }
}
