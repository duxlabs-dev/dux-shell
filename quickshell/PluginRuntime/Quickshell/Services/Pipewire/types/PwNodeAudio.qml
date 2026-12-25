import QtQml
import qs.Runtime

// The volume of a node. What a plugin sets is asked of the shell: of a microphone or of a
// program that records, only with the microphone permission.
QtObject {
    id: root

    required property QtObject node
    readonly property var _row: node.row
    property real volume: 0
    property bool muted: false
    property var volumes: []
    readonly property var channels: []
    property bool _taking: false

    on_RowChanged: {
        _taking = true;
        volume = _row.volume ?? 0;
        muted = _row.muted ?? false;
        volumes = [volume];
        _taking = false;
    }
    onVolumeChanged: _set("Volume", volume)
    onMutedChanged: _set("Muted", muted)
    onVolumesChanged: {
        if (volumes.length > 0)
            _set("Volume", Math.max(...volumes));
    }

    function _set(what, value) {
        if (!_taking)
            Bridge.act("Pipewire", (node.isSink ? "setOutput" : "setInput") + what, [node.id, value]);
    }
}
