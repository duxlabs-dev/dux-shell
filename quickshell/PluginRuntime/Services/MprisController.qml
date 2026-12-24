pragma Singleton
pragma ComponentBehavior: Bound

import QtQml
import QtQuick
import Quickshell
import qs.Runtime

// The shell's MprisController as a sandboxed plugin sees it, with the `media` state grant:
// what the media players are playing, and the calls that control them.
Singleton {
    id: root

    readonly property var d: Bridge.shared.MprisController ?? ({})
    readonly property QtObject activePlayer: d.activePlayer ? active : null
    readonly property real activePlayerStableLength: d.activePlayerStableLength ?? 0
    readonly property string stableTitle: d.stableTitle ?? ""
    readonly property string stableArtist: d.stableArtist ?? ""
    readonly property string stableAlbum: d.stableAlbum ?? ""
    readonly property var availablePlayers: {
        const out = [];
        for (let i = 0; i < players.count; i++)
            out.push(players.objectAt(i));
        return out;
    }

    // A media player as the shell reports it. The position is not followed: it is where the
    // track was when something else about the player last changed.
    component Player: QtObject {
        property var player: ({})
        readonly property string identity: player.identity ?? ""
        readonly property string dbusName: player.dbusName ?? ""
        readonly property string desktopEntry: player.desktopEntry ?? ""
        readonly property string trackTitle: player.trackTitle ?? ""
        readonly property string trackArtist: player.trackArtist ?? ""
        readonly property string trackAlbum: player.trackAlbum ?? ""
        readonly property string trackArtUrl: player.trackArtUrl ?? ""
        readonly property int playbackState: player.playbackState ?? 0
        readonly property bool isPlaying: player.isPlaying ?? false
        readonly property real length: player.length ?? 0
        readonly property real volume: player.volume ?? 0
        readonly property bool canPlay: player.canPlay ?? false
        readonly property bool canPause: player.canPause ?? false
        readonly property bool canTogglePlaying: player.canTogglePlaying ?? false
        readonly property bool canGoNext: player.canGoNext ?? false
        readonly property bool canGoPrevious: player.canGoPrevious ?? false
        readonly property bool canSeek: player.canSeek ?? false
        property real position: 0

        function act(action, seconds) {
            Bridge.act("MprisController", "player", seconds === undefined ? [dbusName, action] : [dbusName, action, seconds]);
        }

        function play() {
            act("play");
        }

        function pause() {
            act("pause");
        }

        function togglePlaying() {
            act("togglePlaying");
        }

        function stop() {
            act("stop");
        }

        function next() {
            act("next");
        }

        function previous() {
            act("previous");
        }

        function seek(seconds) {
            act("seek", Number(seconds) || 0);
        }
    }

    // Stays the same object while there is an active player, so that a plugin can connect to it.
    Player {
        id: active
        player: root.d.activePlayer ?? ({})
    }

    Instantiator {
        id: players
        model: root.d.availablePlayers ?? []

        delegate: Player {
            required property var modelData
            player: modelData
        }
    }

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

    // MprisPlaybackState.Stopped, which a worker has no module to name.
    function isIdle(player) {
        return !!player && player.playbackState === 0;
    }
}
