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
        property var node: ({})
        readonly property int id: node.id ?? 0
        readonly property string name: node.name ?? ""
        readonly property string description: node.description ?? ""
        readonly property string nickname: node.nickname ?? ""
        readonly property string displayName: node.displayName ?? ""
        readonly property string icon: node.icon ?? ""
        readonly property int maxVolume: node.maxVolume ?? 100
        readonly property QtObject audio: QtObject {
            readonly property real volume: node.audio?.volume ?? 0
            readonly property bool muted: node.audio?.muted ?? false
        }
    }

    Node {
        id: sinkNode
        node: root.d.sink ?? ({})
    }

    Node {
        id: sourceNode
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

    function getNodeVolume(node) {
        return node?.audio?.volume ?? 0;
    }

    // Of the default output and input, which are the nodes a plugin has here.
    function displayName(node) {
        return node?.displayName ?? "";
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
