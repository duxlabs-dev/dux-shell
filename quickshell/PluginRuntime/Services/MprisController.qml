pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's MprisController as a sandboxed plugin sees it, with the `media` state grant:
// what the media players are playing, and the calls that control them.
Singleton {
    id: root

    readonly property var d: Bridge.shared.MprisController ?? ({})
    // The players as MprisPlayer objects, which stay the same for as long as the player is there.
    readonly property Rows players: Rows {
        type: "file:///Quickshell/Services/Mpris/types/MprisPlayer.qml"
        key: "dbusName"
        rows: root.d.availablePlayers ?? []
    }
    readonly property var availablePlayers: players.values
    readonly property QtObject activePlayer: availablePlayers.find(player => player.dbusName === d.activePlayer?.dbusName) ?? null
    readonly property real activePlayerStableLength: d.activePlayerStableLength ?? 0
    readonly property string stableTitle: d.stableTitle ?? ""
    readonly property string stableArtist: d.stableArtist ?? ""
    readonly property string stableAlbum: d.stableAlbum ?? ""

    function play() {
        Bridge.act("MprisController", "play", []);
    }

    function pause() {
        Bridge.act("MprisController", "pause", []);
    }

    function playPause() {
        Bridge.act("MprisController", "playPause", []);
    }

    function stop() {
        Bridge.act("MprisController", "stop", []);
    }

    function next() {
        Bridge.act("MprisController", "next", []);
    }

    function previous() {
        Bridge.act("MprisController", "previous", []);
    }

    function previousOrRewind() {
        Bridge.act("MprisController", "previousOrRewind", []);
    }

    // The one the shell shows and its keys control.
    function setActivePlayer(player) {
        if (player?.dbusName)
            Bridge.act("MprisController", "player", [player.dbusName, "activate"]);
    }

    // While something shows the position, as the shell's own does it.
    property int _positionRefs: 0

    function addPositionRef() {
        _positionRefs++;
    }

    function removePositionRef() {
        _positionRefs = Math.max(0, _positionRefs - 1);
    }

    Timer {
        interval: 1000
        running: root._positionRefs > 0 && root.activePlayer?.isPlaying === true
        repeat: true
        onTriggered: root.refreshPosition(root.activePlayer)
    }

    signal positionJumped(string dbusName, real position)
    onPositionJumped: (dbusName, position) => availablePlayers.find(player => player.dbusName === dbusName)?.locate(position)

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "shared.signal" && data.service === "MprisController" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }

    function refreshPosition(player) {
        if (player?.positionSupported)
            player.positionChanged();
    }

    function isFirefoxYoutubeHoverPreview(player) {
        return (player?.identity ?? "").toLowerCase().includes("firefox") && /^https?:\/\/(www\.)?youtube\.com\/?($|\?|#)/i.test(player.metadata["xesam:url"] ?? "");
    }

    // MprisPlaybackState.Stopped
    function isIdle(player) {
        return !!player && player.playbackState === 0;
    }
}
