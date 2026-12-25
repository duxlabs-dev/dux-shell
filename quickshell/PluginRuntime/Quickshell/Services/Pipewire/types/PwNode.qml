import QtQml

// An audio node as the shell reports it.
QtObject {
    id: root

    property var row: ({})
    readonly property int id: row.id ?? 0
    readonly property string name: row.name ?? ""
    readonly property string description: row.description ?? ""
    readonly property string nickname: row.nickname ?? ""
    readonly property bool isSink: row.isSink ?? false
    readonly property bool isStream: row.isStream ?? false
    readonly property int type: row.type ?? 0
    readonly property var properties: row.properties ?? ({})
    readonly property bool ready: true
    readonly property PwNodeAudio audio: PwNodeAudio {
        node: root
    }
}
