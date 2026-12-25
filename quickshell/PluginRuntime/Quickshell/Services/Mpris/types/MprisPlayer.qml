import QtQuick
import qs.Runtime

// A media player as the shell reports it. What a plugin sets is asked of the shell, and shown
// as set until the shell says what came of it.
QtObject {
    id: root

    property var row: ({})
    readonly property string identity: row.identity ?? ""
    readonly property string dbusName: row.dbusName ?? ""
    readonly property string desktopEntry: row.desktopEntry ?? ""
    readonly property int uniqueId: row.uniqueId ?? 0
    readonly property string trackTitle: row.trackTitle ?? ""
    readonly property string trackArtist: row.trackArtist ?? ""
    readonly property string trackArtists: trackArtist
    readonly property string trackAlbum: row.trackAlbum ?? ""
    readonly property string trackAlbumArtist: row.trackAlbumArtist ?? ""
    readonly property string trackArtUrl: row.trackArtUrl ?? ""
    readonly property var metadata: row.metadata ?? ({})
    readonly property int playbackState: row.playbackState ?? 0
    readonly property bool isPlaying: row.isPlaying ?? false
    readonly property real length: row.length ?? 0
    readonly property bool lengthSupported: row.lengthSupported ?? false
    readonly property bool positionSupported: row.positionSupported ?? false
    readonly property bool volumeSupported: row.volumeSupported ?? false
    readonly property bool loopSupported: row.loopSupported ?? false
    readonly property bool shuffleSupported: row.shuffleSupported ?? false
    readonly property bool canControl: row.canControl ?? false
    readonly property bool canPlay: row.canPlay ?? false
    readonly property bool canPause: row.canPause ?? false
    readonly property bool canTogglePlaying: row.canTogglePlaying ?? false
    readonly property bool canGoNext: row.canGoNext ?? false
    readonly property bool canGoPrevious: row.canGoPrevious ?? false
    readonly property bool canSeek: row.canSeek ?? false
    readonly property bool canRaise: false
    readonly property bool canQuit: false
    readonly property bool canSetFullscreen: false
    readonly property bool fullscreen: false
    readonly property real rate: row.rate || 1
    readonly property real minRate: rate
    readonly property real maxRate: rate
    property real volume: 0
    property bool shuffle: false
    property int loopState: 0
    property real position: 0

    // True while a value is the shell's and not one the plugin sets.
    property bool _taking: false
    // Where the track was at `_since`, and what `position` was last made of it.
    property real _known: 0
    property real _since: 0
    property real _shown: 0
    property real _asked: 0
    readonly property string _track: [trackTitle, trackArtist, metadata["mpris:trackid"] ?? "", length].join("\n")

    onRowChanged: {
        _taking = true;
        volume = row.volume ?? 0;
        shuffle = row.shuffle ?? false;
        loopState = row.loopState ?? 0;
        _taking = false;
    }
    onVolumeChanged: _set("volume", volume)
    onShuffleChanged: _set("shuffle", shuffle ? 1 : 0)
    onLoopStateChanged: _set("loop", loopState)
    on_TrackChanged: _locate()
    onIsPlayingChanged: _locate()
    Component.onCompleted: _locate()

    // Emitted by the plugin as well, which is how it has the position read again.
    onPositionChanged: {
        if (_taking)
            return;
        if (position === _shown) {
            _show();
            return;
        }
        _known = position;
        _since = Date.now();
        _shown = position;
        // What the shell still says of where it was is no longer true.
        _asked = _since;
        act("position", position);
    }

    function act(action, value) {
        Bridge.act("MprisController", "player", value === undefined ? [dbusName, action] : [dbusName, action, value]);
    }

    function _set(action, value) {
        if (!_taking)
            act(action, value);
    }

    // The shell does not send the position, which moves all the time: it is asked for when it
    // jumps, and counted from there.
    function _locate() {
        if (!positionSupported || !dbusName)
            return;
        _asked = Date.now();
        const asked = _asked;
        Bridge.act("MprisController", "playerPosition", [dbusName], result => {
            if (asked !== root._asked || typeof result !== "number")
                return;
            root._known = result;
            root._since = Date.now();
            root._show();
        });
    }

    function _show() {
        const at = _known + (isPlaying ? (Date.now() - _since) / 1000 * rate : 0);
        _taking = true;
        _shown = length > 0 ? Math.min(length, at) : at;
        position = _shown;
        _taking = false;
    }

    // Often enough for lyrics that read the position by themselves.
    readonly property Timer _clock: Timer {
        interval: 250
        repeat: true
        running: root.isPlaying && root.positionSupported
        onTriggered: {
            root._show();
            // Another program may have moved it.
            if (Date.now() - root._asked > 10000)
                root._locate();
        }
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

    function seek(offset) {
        position = Math.max(0, position + (Number(offset) || 0));
    }
}
