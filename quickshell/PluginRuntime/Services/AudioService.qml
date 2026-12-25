pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's AudioService as a sandboxed plugin sees it, with the `audio` state grant: the
// default output and input, and the calls that change them.
Singleton {
    id: root

    readonly property var d: Bridge.shared.AudioService ?? ({})
    readonly property QtObject sink: d.sink ? sinkNode : null
    readonly property QtObject source: d.source ? sourceNode : null
    readonly property int sinkVolumePercent: d.sinkVolumePercent ?? 0
    readonly property int sourceVolumePercent: d.sourceVolumePercent ?? 0
    readonly property bool soundsAvailable: d.soundsAvailable ?? false
    readonly property int sinkMaxVolume: d.sinkMaxVolume ?? 100
    readonly property int wheelVolumeStep: d.wheelVolumeStep ?? 5

    // Objects that stay, so that a plugin can connect to their changes as it does in the shell.
    component Node: QtObject {
        id: entry

        required property bool output
        property var node: ({})
        readonly property int id: node.id ?? 0
        readonly property string name: node.name ?? ""
        readonly property string description: node.description ?? ""
        readonly property string nickname: node.nickname ?? ""
        readonly property string displayName: node.displayName ?? ""
        readonly property string icon: node.icon ?? ""
        readonly property int maxVolume: node.maxVolume ?? 100
        // What a plugin sets is asked of the shell, as for a node of Quickshell.Services.Pipewire.
        readonly property QtObject audio: QtObject {
            property real volume: 0
            property bool muted: false

            onVolumeChanged: entry._set("Volume", volume)
            onMutedChanged: entry._set("Muted", muted)
        }
        property bool _taking: false

        onNodeChanged: {
            _taking = true;
            audio.volume = node.audio?.volume ?? 0;
            audio.muted = node.audio?.muted ?? false;
            _taking = false;
        }

        function _set(what, value) {
            if (!_taking)
                Bridge.act("Pipewire", (output ? "setOutput" : "setInput") + what, [id, value]);
        }
    }

    Node {
        id: sinkNode
        output: true
        node: root.d.sink ?? ({})
    }

    Node {
        id: sourceNode
        output: false
        node: root.d.source ?? ({})
    }

    signal micMuteChanged
    signal micVolumeChanged

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "shared.signal" && data.service === "AudioService" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }

    // The nodes the shell sends to a plugin that asks for the lists of them.
    readonly property Rows _nodes: Rows {
        type: "file:///Quickshell/Services/Pipewire/types/PwNode.qml"
        rows: Bridge.shared.Pipewire?.nodes ?? []
    }
    readonly property var typedSinks: _nodes.values.filter(node => node.isSink && !node.isStream)
    readonly property var typedSources: _nodes.values.filter(node => !node.isSink && !node.isStream)

    readonly property var pipewireNodes: _nodes.values
    readonly property bool pipewireReady: Bridge.shared.Pipewire?.ready ?? false

    // A sound of the shell's.
    function isOwnStream(node) {
        return !!node?.isStream && node.name === "quickshell";
    }

    function getAvailableSinks() {
        return typedSinks;
    }

    function setSink(node) {
        return !!node && setDefaultSinkByName(node.name);
    }

    function setSource(node) {
        return !!node && setDefaultSourceByName(node.name);
    }

    function adjustDefaultSinkVolume(step, direction) {
        const volume = Math.max(0, Math.min(sinkMaxVolume, sinkVolumePercent + direction * Math.max(0, parseInt(step || "5") || 0)));
        setVolume(volume);
        return volume;
    }

    function getNodeVolume(node) {
        return node?.audio?.volume ?? 0;
    }

    // As the shell names the default output and input. It says nothing of the others.
    function displayName(node) {
        return node?.displayName || node?.nickname || node?.description || node?.name || "";
    }

    function sinkIcon(node) {
        return node?.icon || "speaker";
    }

    function getMaxVolumePercent(node) {
        return node?.maxVolume ?? 100;
    }

    function playVolumeChangeSoundIfEnabled() {
        Bridge.act("AudioService", "playVolumeChangeSoundIfEnabled", []);
    }

    function setDefaultSinkByName(name) {
        Bridge.act("AudioService", "setDefaultSinkByName", [String(name ?? "")]);
        return true;
    }

    function setDefaultSourceByName(name) {
        Bridge.act("AudioService", "setDefaultSourceByName", [String(name ?? "")]);
        return true;
    }

    // None to play: a worker has no sound.
    function getSoundPath(soundEvent) {
        return "";
    }

    function playNormalNotificationSound() {
        Bridge.act("AudioService", "playNormalNotificationSound", []);
    }

    function playCriticalNotificationSound() {
        Bridge.act("AudioService", "playCriticalNotificationSound", []);
    }

    function setVolume(percentage) {
        Bridge.act("AudioService", "setVolume", [Number(percentage)]);
    }

    function toggleMute() {
        Bridge.act("AudioService", "toggleMute", []);
    }

    function setMicVolume(percentage) {
        Bridge.act("AudioService", "setMicVolume", [Number(percentage)]);
    }

    function toggleMicMute() {
        Bridge.act("AudioService", "toggleMicMute", []);
    }
}
