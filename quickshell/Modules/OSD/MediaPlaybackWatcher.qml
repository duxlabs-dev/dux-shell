pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Mpris
import qs.Common
import qs.Services

QtObject {
    id: root

    property bool active: true
    property bool vertical: false
    // The content and the preloader must decode at the same size to share one cached pixmap.
    property int artDecodeSize: 1

    readonly property var player: MprisController.activePlayer
    readonly property bool playing: root.player?.isPlaying ?? false

    signal pulse
    signal playerLost

    property string displayIcon: "music_note"
    property string displayTitle: ""
    property string displayArtist: ""
    property string displayAlbum: ""
    property bool pendingShow: false

    function togglePlaying() {
        if (root.player?.canTogglePlaying)
            root.player.togglePlaying();
    }

    function firePulse() {
        root.pendingShow = false;
        pendingShowFallback.stop();
        if (!root.active)
            return;
        root.pulse();
    }

    onActiveChanged: {
        if (root.active)
            return;
        root.pendingShow = false;
        pendingShowFallback.stop();
        iconDebounce.stop();
    }

    function updatePlaybackIcon() {
        if (!root.player) {
            root.displayIcon = "music_note";
            iconDebounce.stop();
            return false;
        }
        let icon = "music_note";
        switch (root.player.playbackState) {
        case MprisPlaybackState.Playing:
            icon = "pause";
            break;
        case MprisPlaybackState.Paused:
        case MprisPlaybackState.Stopped:
            icon = "play_arrow";
            break;
        }
        if (icon === root.displayIcon) {
            iconDebounce.stop();
            return false;
        }
        iconDebounce.pendingIcon = icon;
        iconDebounce.restart();
        return true;
    }

    function evaluateShow() {
        // art url can land in a later metadata update than the title
        if (TrackArtService.getArtworkUrl(root.player) === "") {
            root.pendingShow = true;
            pendingShowFallback.interval = Timing.settleLong;
            pendingShowFallback.restart();
            return;
        }
        if (TrackArtService.artReadyFor(root.player) && artPreloader.status === Image.Ready) {
            root.firePulse();
            return;
        }
        root.pendingShow = true;
        pendingShowFallback.interval = Timing.holdShort;
        pendingShowFallback.restart();
    }

    function handleUpdate() {
        if (!root.player?.trackTitle)
            return;
        if (MprisController.isFirefoxYoutubeHoverPreview(root.player))
            return;

        const metaPlayer = MprisController.bestMetadataPlayer(root.player);
        const newTitle = MprisController.displayTrackTitle(metaPlayer);
        const newArtist = metaPlayer.trackArtist || "";
        const newAlbum = metaPlayer.trackAlbum || "";
        const trackChanged = newTitle !== root.displayTitle || newArtist !== root.displayArtist || newAlbum !== root.displayAlbum;

        root.displayTitle = newTitle;
        root.displayArtist = newArtist;
        root.displayAlbum = newAlbum;

        const iconChanged = root.updatePlaybackIcon();

        // live streams re-emit metadata as mpris:length grows - ignore churn
        if (!trackChanged && !iconChanged)
            return;

        // vertical layout has no art background
        if (root.vertical) {
            root.firePulse();
            return;
        }
        if (trackChanged) {
            root.evaluateShow();
            return;
        }
        if (!root.pendingShow)
            root.firePulse();
    }

    onPlayerChanged: {
        if (root.player)
            return;
        root.pendingShow = false;
        pendingShowFallback.stop();
        root.playerLost();
    }

    readonly property bool trackArtLoading: TrackArtService.loading

    onTrackArtLoadingChanged: {
        if (!root.pendingShow)
            return;
        if (root.trackArtLoading) {
            pendingShowFallback.interval = Timing.holdShort;
            pendingShowFallback.restart();
            return;
        }
        if (!TrackArtService.resolvedArtUrl) {
            root.firePulse();
            return;
        }
        if (TrackArtService.artReadyFor(root.player) && artPreloader.status === Image.Ready)
            root.firePulse();
    }

    property Timer iconDebounce: Timer {
        property string pendingIcon: "music_note"
        interval: Timing.debounce
        onTriggered: root.displayIcon = pendingIcon
    }

    property Timer pendingShowFallback: Timer {
        interval: Timing.holdShort
        onTriggered: {
            if (!root.pendingShow)
                return;
            root.firePulse();
        }
    }

    property Image artPreloader: Image {
        sourceSize: Qt.size(root.artDecodeSize, root.artDecodeSize)
        source: root.active ? TrackArtService.resolvedArtUrl : ""
        asynchronous: true
        cache: true

        onStatusChanged: {
            if (!root.pendingShow || TrackArtService.loading || !TrackArtService.artReadyFor(root.player))
                return;
            switch (status) {
            case Image.Ready:
            case Image.Error:
                root.firePulse();
                break;
            }
        }
    }

    property Connections playerConnection: Connections {
        target: root.player
        enabled: root.active

        function onTrackArtUrlChanged() {
            root.handleUpdate();
        }
        function onMetadataChanged() {
            root.handleUpdate();
        }
        // metadataChanged fires before the track* properties update; when the art url
        // stays the same (same album) nothing else follows, so listen to them directly.
        function onTrackTitleChanged() {
            root.handleUpdate();
        }
        function onTrackArtistChanged() {
            root.handleUpdate();
        }
        function onTrackAlbumChanged() {
            root.handleUpdate();
        }
        function onIsPlayingChanged() {
            root.handleUpdate();
        }
        function onTrackChanged() {
            if (!root.vertical)
                root.handleUpdate();
        }
    }
}
