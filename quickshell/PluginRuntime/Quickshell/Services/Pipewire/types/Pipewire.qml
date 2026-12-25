pragma Singleton

import QtQml
import qs.Runtime
import qs.Services

// The audio outputs, inputs and streams as the shell's AudioService has them.
QtObject {
    id: root

    readonly property var d: Bridge.shared.Pipewire ?? ({})
    readonly property bool ready: d.ready ?? false
    readonly property Rows nodes: Rows {
        type: "file:///Quickshell/Services/Pipewire/types/PwNode.qml"
        rows: root.d.nodes ?? []
    }
    readonly property PwNode defaultAudioSink: _node(d.defaultSink)
    readonly property PwNode defaultAudioSource: _node(d.defaultSource)
    property PwNode preferredDefaultAudioSink: null
    property PwNode preferredDefaultAudioSource: null
    property bool _taking: false

    onDefaultAudioSinkChanged: _take()
    onDefaultAudioSourceChanged: _take()
    onPreferredDefaultAudioSinkChanged: {
        if (!_taking && preferredDefaultAudioSink)
            AudioService.setDefaultSinkByName(preferredDefaultAudioSink.name);
    }
    onPreferredDefaultAudioSourceChanged: {
        if (!_taking && preferredDefaultAudioSource)
            AudioService.setDefaultSourceByName(preferredDefaultAudioSource.name);
    }

    function _node(id) {
        return nodes.values.find(node => node.id === id) ?? null;
    }

    function _take() {
        _taking = true;
        preferredDefaultAudioSink = defaultAudioSink;
        preferredDefaultAudioSource = defaultAudioSource;
        _taking = false;
    }
}
