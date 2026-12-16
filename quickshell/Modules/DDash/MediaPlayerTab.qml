import QtQuick
import Quickshell.Services.Mpris
import qs.Common
import qs.Services
import qs.Modules.DDash.Media
import "Media/MediaSources.js" as MediaSources

Item {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    property MprisPlayer activePlayer: MprisController.activePlayer
    readonly property real stableLength: MprisController.activePlayerStableLength
    property var allPlayers: MprisController.availablePlayers
    property bool live: Window.window?.visible ?? false
    property bool audioRefHeld: false
    property bool selectionHoldHeld: false
    property string entryId: "media"
    readonly property var options: DashRegistry.resolvedOptions(entryId)
    readonly property string playerStyle: options?.playerStyle ?? MediaOptions.defaultPlayerStyle
    readonly property bool lyricsEnabled: (options?.lyrics ?? MediaOptions.defaults.lyrics) && DMSService.capabilities.includes("lyrics")
    readonly property bool smoothLyrics: options?.smoothLyrics ?? MediaOptions.defaults.smoothLyrics
    property bool lyricsOpen: false
    // Up while the tab brings its lyrics back, so the art view takes them without the toggle transition.
    property bool lyricsRestoring: false
    property Item lyricsFocusTarget: null
    property Item lyricsOpener: null
    property Item lyricsSourceButton: null
    readonly property var presentation: mediaPresentation.current
    readonly property bool idle: !presentation
    property bool wallpaperEnabled: MediaOptions.albumArtBackdrop
    property string panel: ""
    property Item panelOpener: null
    property Item contentViewport: null
    property string focusedStreamKey: ""
    property string focusedStreamSig: ""
    readonly property bool blocksTabNavigation: panel !== ""
    property bool isSeeking: false
    property bool seekSettling: false
    property real previousVolume: 0.0

    readonly property Item focusTarget: mediaChrome.item?.focusTarget ?? null
    readonly property Item previousFocusTarget: mediaChrome.item?.previousFocusTarget ?? null

    readonly property bool __isChromeBrowser: {
        if (!activePlayer?.identity)
            return false;
        const id = activePlayer.identity.toLowerCase();
        return id.includes("chrome") || id.includes("chromium");
    }
    readonly property var rawPlaybackStreams: live ? (AudioService.pipewireNodes || []).filter(node => node && node.audio && node.isSink && node.isStream && !AudioService.isOwnStream(node)) : []
    readonly property var rawStreamInputs: rawPlaybackStreams.map(n => ({
        key: String(n.id ?? n.name ?? ""),
        appName: n.properties?.["application.name"] || AudioService.displayName(n),
        appId: MediaSources.sanitizeStreamAppId(n.properties?.["application.id"], n.properties?.["application.icon-name"]),
        binary: n.properties?.["application.process.binary"] || "",
        mediaName: n.properties?.["media.name"] || "",
        ref: n
    }))
    readonly property var validHeldStreams: (railCache.heldStreams || []).filter(h => !!h && !!h.key)
    readonly property var effectiveStreamInputs: live && validHeldStreams.length > 0 ? rawStreamInputs.concat(validHeldStreams) : rawStreamInputs
    readonly property string desiredActiveSourceKey: focusedStreamKey !== "" ? focusedStreamKey : MediaSources.mprisKey(activePlayer)
    readonly property var builtSources: {
        if (!live)
            return [];
        const players = selectablePlayers().map(p => ({
            key: p.dbusName || p.identity || "",
            identity: p.identity || "",
            desktopEntry: ("desktopEntry" in p && p.desktopEntry) ? String(p.desktopEntry) : "",
            title: MprisController.displayTrackTitle(p),
            url: (p.metadata?.["xesam:url"] || "").toString(),
            ref: p
        }));
        return MediaSources.buildSources(players, effectiveStreamInputs, desiredActiveSourceKey);
    }
    property var mediaSources: []
    readonly property var focusedStreamEntry: {
        if (focusedStreamKey !== "")
            return mediaSources.find(s => s.kind === "stream" && s.key === focusedStreamKey) ?? null;
        if (!activePlayer)
            return mediaSources.find(s => s.kind === "stream" && s.isActive && !!s.stream)
                ?? mediaSources.find(s => s.kind === "stream" && !!s.stream)
                ?? null;
        return null;
    }
    readonly property var effectiveStream: focusedStreamEntry?.stream ?? null
    readonly property bool streamFocused: !!focusedStreamEntry
    readonly property string activeSourceKey: focusedStreamEntry ? focusedStreamEntry.key : MediaSources.mprisKey(activePlayer)
    readonly property int liveSourceCount: (mediaSources || []).filter(s => s.kind === "mpris" ? s.player?.playbackState === MprisPlaybackState.Playing : (!!s.stream && !AudioService.isSilent(s.stream))).length

    readonly property bool useArtAccent: !streamFocused && MediaAccentService.artAccent
    readonly property color accent: useArtAccent ? MediaAccentService.accent : Theme.primary
    // on<Role> next to a <role> property parses as a signal handler; Binding assigns them cleanly.
    property color onAccent
    readonly property color accentContainer: useArtAccent ? MediaAccentService.accentContainer : Theme.primaryContainer
    property color onAccentContainer
    readonly property color accentSecondaryContainer: useArtAccent ? MediaAccentService.accentSecondaryContainer : Theme.secondaryContainer
    property color onAccentSecondaryContainer
    readonly property color accentTrack: useArtAccent ? MediaAccentService.accentTrack : Theme.withAlpha(Theme.primary, 0.28)
    readonly property color accentRail: useArtAccent ? MediaAccentService.accentRail : Theme.blend(Theme.outline, Theme.primary, 0.3)
    readonly property color accentSubtle: useArtAccent ? MediaAccentService.accentSubtle : Theme.withAlpha(Theme.primary, 0.55)
    readonly property color readableHighlight: useArtAccent
        ? MediaAccentService.readableHighlight
        : MediaAccentService.contrastTo(Theme.tertiary, Theme.onSurface, Theme.withAlpha(Theme.cardSurface, 1), 4.5)
    readonly property color focusRing: useArtAccent ? MediaAccentService.focusRing : Theme.focusRingColor

    readonly property bool volumeAvailable: streamFocused ? !!effectiveStream?.audio : !!((activePlayer && activePlayer.volumeSupported && !__isChromeBrowser) || (AudioService.sink && AudioService.sink.audio))
    readonly property bool usePlayerVolume: !streamFocused && !!(activePlayer && activePlayer.volumeSupported && !__isChromeBrowser)
    readonly property real reportedVolume: streamFocused ? AudioService.getNodeVolume(effectiveStream) : (usePlayerVolume ? activePlayer.volume : AudioService.getNodeVolume(AudioService.sink))
    readonly property real currentVolume: pendingVolume >= 0 ? pendingVolume : reportedVolume
    readonly property real maxVolumePercent: streamFocused ? AudioService.getMaxVolumePercent(effectiveStream) : (usePlayerVolume ? 100 : AudioService.sinkMaxVolume)
    readonly property bool volumeMuted: streamFocused ? (!effectiveStream || AudioService.isSilent(effectiveStream)) : (usePlayerVolume ? currentVolume === 0 : AudioService.sinkSilent)

    // MPRIS volume round-trips through the player, so successive steps would each read a stale
    // activePlayer.volume and collapse into one. Drive them from the value we last asked for.
    property real pendingVolume: -1

    onReportedVolumeChanged: {
        if (pendingVolume >= 0 && Math.abs(reportedVolume - pendingVolume) < 0.005)
            clearPendingVolume();
    }

    onUsePlayerVolumeChanged: clearPendingVolume()
    onActivePlayerChanged: {
        clearPendingVolume();
        if (activePlayer && !streamFocused)
            restoreLyrics();
    }
    onStreamFocusedChanged: {
        clearPendingVolume();
        if (streamFocused) {
            lyricsOpen = false;
            return;
        }
        if (activePlayer)
            restoreLyrics();
    }
    onActiveSourceKeyChanged: {
        previousVolume = 0;
        clearPendingVolume();
    }

    implicitWidth: DashMetrics.contentWidthFor(SettingsData.showWeekNumber, DashMetrics.panelColumnsFor(entryId))
    implicitHeight: mediaChrome.item?.implicitHeight ?? DashMetrics.tabMinHeight

    onPlayerStyleChanged: {
        panel = "";
        focusedStreamKey = "";
        focusedStreamSig = "";
        lyricsOpen = false;
        isSeeking = false;
        seekSettling = false;
        seekGraceTimer.stop();
        restoreLyrics();
    }

    onIsSeekingChanged: {
        if (isSeeking) {
            seekSettling = true;
            seekGraceTimer.stop();
            return;
        }
        seekGraceTimer.restart();
    }

    onBuiltSourcesChanged: syncMediaSources()

    onRawStreamInputsChanged: {
        const current = rawStreamInputs || [];
        if (!live) {
            railCache.heldStreams = [];
            railCache.lastStreams = [];
            streamHoldTimer.stop();
            return;
        }
        const snapshots = current.map(s => _streamSnapshot(s));
        const currentKeys = {};
        const currentSigs = {};
        for (let i = 0; i < current.length; i++) {
            const s = current[i];
            currentKeys[s.key] = true;
            const sig = MediaSources.contentSignature(s.appId, s.mediaName, s.appName, s.binary);
            if (sig)
                currentSigs[sig] = true;
        }
        const candidates = (railCache.lastStreams || []).concat(railCache.heldStreams || []);
        const missing = [];
        const seenMissing = {};
        for (let i = 0; i < candidates.length; i++) {
            const c = candidates[i];
            if (!c || !c.key || seenMissing[c.key] || currentKeys[c.key])
                continue;
            const sig = MediaSources.contentSignature(c.appId, c.mediaName, c.appName, c.binary);
            if (sig && currentSigs[sig])
                continue;
            seenMissing[c.key] = true;
            missing.push(_streamSnapshot(c));
        }
        if (missing.length > 0 && (isSeeking || seekSettling)) {
            railCache.heldStreams = missing;
            streamHoldTimer.restart();
        } else if (missing.length === 0 && railCache.heldStreams.length > 0) {
            railCache.heldStreams = [];
            streamHoldTimer.stop();
        }
        railCache.lastStreams = snapshots;
    }

    onLyricsEnabledChanged: {
        if (lyricsEnabled) {
            restoreLyrics();
            return;
        }
        lyricsOpen = false;
    }

    onIdleChanged: {
        if (!idle)
            return;
        panel = "";
        isSeeking = false;
        seekSettling = false;
        seekGraceTimer.stop();
    }

    onLyricsOpenChanged: {
        if (lyricsOpen) {
            lyricsFocusTimer.stop();
            return;
        }
        lyricsFocusTimer.restart();
        if (panel === "lyrics")
            panel = "";
    }

    Timer {
        id: lyricsFocusTimer
        interval: 0
        onTriggered: {
            if (!root.live || !root.lyricsOpener?.visible || !root.lyricsOpener.enabled)
                return;
            if (typeof root.lyricsOpener.requestFocus === "function") {
                root.lyricsOpener.requestFocus(false, Qt.OtherFocusReason);
                return;
            }
            root.lyricsOpener.forceActiveFocus(Qt.OtherFocusReason);
        }
    }

    Timer {
        id: pendingVolumeTimer
        interval: DashMetrics.mediaVolumeEchoTimeout
        onTriggered: root.pendingVolume = -1
    }

    Timer {
        id: seekGraceTimer
        interval: DashMetrics.mediaPlayerLossGraceInterval
        onTriggered: root.seekSettling = false
    }

    Timer {
        id: streamHoldTimer
        interval: DashMetrics.mediaPlayerLossGraceInterval
        onTriggered: railCache.heldStreams = []
    }

    QtObject {
        id: railCache
        property var orderRecords: []
        property var lastStreams: []
        property var heldStreams: []
    }

    MediaPresentation {
        id: mediaPresentation
        player: root
    }

    Binding {
        target: root
        property: "onAccent"
        value: root.useArtAccent ? MediaAccentService.onAccent : Theme.onPrimary
    }

    Binding {
        target: root
        property: "onAccentContainer"
        value: root.useArtAccent ? MediaAccentService.onAccentContainer : Theme.onPrimaryContainer
    }

    Binding {
        target: root
        property: "onAccentSecondaryContainer"
        value: root.useArtAccent ? MediaAccentService.onAccentSecondaryContainer : Theme.onSecondaryContainer
    }

    function _streamSnapshot(streamInput) {
        return {
            key: streamInput.key,
            appName: streamInput.appName,
            appId: streamInput.appId,
            binary: streamInput.binary,
            mediaName: streamInput.mediaName,
            ref: null,
            held: true
        };
    }

    function syncMediaSources() {
        if (!live) {
            mediaSources = [];
            return;
        }
        const prevEffectiveStream = effectiveStream;
        const ordered = MediaSources.stabilizeSourceOrder(builtSources, railCache.orderRecords);
        railCache.orderRecords = ordered.map(entry => MediaSources.orderRecord(entry));
        let promotedPlayer = null;
        if (focusedStreamKey !== "" && !ordered.some(s => s.kind === "stream" && s.key === focusedStreamKey)) {
            const remapped = focusedStreamSig !== ""
                ? ordered.find(s => s.kind === "stream" && !!s.stream && MediaSources.sourceSignature(s) === focusedStreamSig)
                : null;
            if (remapped) {
                focusedStreamKey = remapped.key;
            } else {
                const promoted = ordered.find(s => s.kind === "mpris" && s.player && (
                    (prevEffectiveStream !== null && s.stream === prevEffectiveStream)
                    || (focusedStreamSig !== "" && MediaSources.sourceSignature(s) === focusedStreamSig)
                ));
                focusedStreamKey = "";
                focusedStreamSig = "";
                if (promoted)
                    promotedPlayer = promoted.player;
            }
        }
        mediaSources = ordered;
        if (promotedPlayer) {
            MprisController.setActivePlayer(promotedPlayer);
            restoreLyrics();
        }
    }

    function noteSeek() {
        seekSettling = true;
        seekGraceTimer.restart();
    }

    function syncAudioRef(wanted) {
        if (wanted === audioRefHeld)
            return;
        audioRefHeld = wanted;
        if (wanted) {
            AudioService.addRef();
            return;
        }
        AudioService.removeRef();
    }

    function syncSelectionHold(wanted) {
        if (wanted === selectionHoldHeld)
            return;
        selectionHoldHeld = wanted;
        if (wanted) {
            MprisController.addSelectionHold();
            return;
        }
        MprisController.removeSelectionHold();
    }

    Component.onCompleted: {
        syncAudioRef(live);
        syncSelectionHold(live);
        syncMediaSources();
    }
    Component.onDestruction: {
        syncAudioRef(false);
        syncSelectionHold(false);
    }

    onLiveChanged: {
        syncAudioRef(live);
        syncSelectionHold(live);
        if (live) {
            syncMediaSources();
            restoreLyrics();
            return;
        }
        panel = "";
        focusedStreamKey = "";
        focusedStreamSig = "";
        previousVolume = 0;
        seekSettling = false;
        seekGraceTimer.stop();
        railCache.heldStreams = [];
        railCache.lastStreams = [];
        streamHoldTimer.stop();
        if (!(Window.window?.visible ?? false))
            lyricsOpen = false;
    }

    function cycleFocus(backwards) {
        return mediaChrome.item?.cycleFocus(backwards) ?? false;
    }

    function selectablePlayers() {
        return (allPlayers || []).filter(p => p && (p === activePlayer || !MprisController.isIdle(p)));
    }

    function activateSource(source) {
        if (!source)
            return;
        if (source.kind === "mpris" && source.player) {
            focusedStreamKey = "";
            focusedStreamSig = "";
            MprisController.setActivePlayer(source.player);
            restoreLyrics();
            return;
        }
        if (source.kind === "stream" && source.stream) {
            focusedStreamKey = source.key;
            focusedStreamSig = MediaSources.sourceSignature(source);
        }
    }

    function toggleSourcePlayback(source) {
        if (!source)
            return;
        if (source.kind === "mpris" && source.player) {
            const p = source.player;
            SessionData.suppressOSDTemporarily();
            if (p.canTogglePlaying) {
                p.togglePlaying();
                return;
            }
            if (p.playbackState === MprisPlaybackState.Playing && p.canPause)
                p.pause();
            else if (p.canPlay)
                p.play();
            return;
        }
        if (source.kind === "stream" && source.stream?.audio) {
            SessionData.suppressOSDTemporarily();
            if (!source.stream.audio.muted && AudioService.getNodeVolume(source.stream) === 0) {
                const restore = source.key === activeSourceKey && root.previousVolume > 0 ? root.previousVolume : 0.5;
                AudioService.setNodeVolume(source.stream, restore);
                return;
            }
            source.stream.audio.muted = !source.stream.audio.muted;
        }
    }

    function pauseOtherSources() {
        const list = mediaSources || [];
        let suppressed = false;
        for (let i = 0; i < list.length; i++) {
            const entry = list[i];
            if (!entry || entry.key === activeSourceKey)
                continue;
            if (entry.kind === "mpris" && entry.player?.playbackState === MprisPlaybackState.Playing && (entry.player.canPause || entry.player.canTogglePlaying)) {
                if (!suppressed) {
                    SessionData.suppressOSDTemporarily();
                    suppressed = true;
                }
                if (entry.player.canPause)
                    entry.player.pause();
                else
                    entry.player.togglePlaying();
                continue;
            }
            if (entry.kind === "stream" && entry.stream?.audio && !AudioService.isSilent(entry.stream)) {
                if (!suppressed) {
                    SessionData.suppressOSDTemporarily();
                    suppressed = true;
                }
                entry.stream.audio.muted = true;
            }
        }
    }

    function outputStatus(node) {
        if (node !== AudioService.sink)
            return I18n.tr("Available");
        if (AudioService.isSilent(node))
            return I18n.tr("Muted");
        return presentation?.playing ? I18n.tr("Playing", "Audio output currently playing media") : I18n.tr("Active");
    }

    function togglePanel(panelId, opener) {
        panelOpener = opener ?? null;
        panel = panel === panelId ? "" : panelId;
    }

    function showPanel(panelId) {
        panel = panelId;
    }

    function revealVolume() {
        if (mediaChrome.item?.inlineVolume)
            return;
        showPanel("volume");
    }

    function restoreLyrics() {
        if (!live || !lyricsEnabled || streamFocused || !CacheData.mediaLyricsOpen)
            return;
        if (lyricsOpen)
            return;
        lyricsRestoring = true;
        lyricsOpen = true;
        lyricsRestoring = false;
    }

    // A plain Item's activeFocus stays false while a child holds focus.
    function ownsFocus() {
        for (let item = Window.activeFocusItem; item; item = item.parent) {
            if (item === root)
                return true;
        }
        return false;
    }

    function toggleLyrics(opener) {
        if (!lyricsEnabled || streamFocused)
            return;
        lyricsOpener = opener ?? null;
        lyricsOpen = !lyricsOpen;
        CacheData.set("mediaLyricsOpen", lyricsOpen);
        lyricsFocusTimer.stop();
    }

    function getVolumeIcon() {
        if (!volumeAvailable)
            return "volume_off";
        if (streamFocused)
            return AudioService.volumeIconName(effectiveStream);
        if (usePlayerVolume)
            return currentVolume === 0 ? "music_off" : "music_note";
        return AudioService.sinkVolumeIconName;
    }

    function clearPendingVolume() {
        pendingVolume = -1;
        pendingVolumeTimer.stop();
    }

    function setVolume(ratio) {
        if (!volumeAvailable)
            return;
        const clamped = Math.min(maxVolumePercent / 100, Math.max(0, ratio));
        SessionData.suppressOSDTemporarily();
        if (streamFocused) {
            AudioService.setNodeVolume(effectiveStream, clamped);
            if (clamped > 0 && effectiveStream.audio)
                effectiveStream.audio.muted = false;
            return;
        }
        if (usePlayerVolume) {
            pendingVolume = clamped;
            pendingVolumeTimer.restart();
            activePlayer.volume = clamped;
            return;
        }
        const audio = AudioService.sink?.audio;
        if (!audio)
            return;
        AudioService.setNodeVolume(AudioService.sink, clamped);
        if (clamped > 0)
            audio.muted = false;
    }

    function adjustVolume(step) {
        setVolume((Math.round(currentVolume * 100) + step) / 100);
    }

    function toggleMute() {
        if (!volumeAvailable)
            return;
        if (streamFocused) {
            if (!effectiveStream?.audio)
                return;
            SessionData.suppressOSDTemporarily();
            if (!effectiveStream.audio.muted && currentVolume === 0) {
                setVolume(root.previousVolume > 0 ? root.previousVolume : 0.5);
                return;
            }
            if (!effectiveStream.audio.muted && currentVolume > 0)
                root.previousVolume = currentVolume;
            effectiveStream.audio.muted = !effectiveStream.audio.muted;
            return;
        }
        if (!usePlayerVolume) {
            SessionData.suppressOSDTemporarily();
            AudioService.sink.audio.muted = !AudioService.sink.audio.muted;
            return;
        }
        if (currentVolume > 0) {
            root.previousVolume = currentVolume;
            setVolume(0);
            return;
        }
        setVolume(root.previousVolume > 0 ? root.previousVolume : 0.5);
    }

    function handleKeyEvent(event) {
        if (event.key === Qt.Key_F6)
            return cycleFocus(!!(event.modifiers & Qt.ShiftModifier));
        if (event.key === Qt.Key_Escape) {
            if (panel === "")
                return false;
            const panelId = panel;
            panel = "";
            mediaChrome.item?.focusPanelButton(panelId);
            return true;
        }
        if (panel !== "") {
            if (panel === "volume" && volumeAvailable) {
                if (event.key === Qt.Key_Up || event.key === Qt.Key_K)
                    adjustVolume(AudioService.wheelVolumeStep);
                else if (event.key === Qt.Key_Down || event.key === Qt.Key_J)
                    adjustVolume(-AudioService.wheelVolumeStep);
            }
            return true;
        }
        if (!activePlayer && !streamFocused)
            return false;

        if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            if (streamFocused || !activePlayer?.canSeek || stableLength <= 0)
                return false;
            noteSeek();
            const targetPosition = (event.key - Qt.Key_0) * 0.1 * stableLength;
            activePlayer.position = Math.max(0.1, Math.min(targetPosition, stableLength * 0.99));
            return true;
        }

        switch (event.key) {
        case Qt.Key_Left:
        case Qt.Key_H:
            if (streamFocused || !activePlayer?.canSeek)
                return false;
            noteSeek();
            activePlayer.position = Math.max(0.1, activePlayer.position - 5);
            return true;
        case Qt.Key_Right:
        case Qt.Key_L:
            if (streamFocused || !activePlayer?.canSeek || stableLength <= 0)
                return false;
            noteSeek();
            activePlayer.position = Math.max(0.1, Math.min(stableLength - 1, activePlayer.position + 5));
            return true;
        case Qt.Key_Up:
        case Qt.Key_K:
            if (!volumeAvailable)
                return false;
            adjustVolume(AudioService.wheelVolumeStep);
            revealVolume();
            return true;
        case Qt.Key_Down:
        case Qt.Key_J:
            if (!volumeAvailable)
                return false;
            adjustVolume(-AudioService.wheelVolumeStep);
            revealVolume();
            return true;
        case Qt.Key_Space:
            if (streamFocused) {
                if (!volumeAvailable)
                    return false;
                toggleMute();
                return true;
            }
            if (!activePlayer?.canTogglePlaying)
                return false;
            SessionData.suppressOSDTemporarily();
            activePlayer.togglePlaying();
            return true;
        case Qt.Key_M:
            if (!volumeAvailable)
                return false;
            toggleMute();
            revealVolume();
            return true;
        }
        return false;
    }

    Loader {
        id: mediaChrome
        anchors.fill: parent
        active: !root.idle
        sourceComponent: root.playerStyle === "material" ? materialChrome : bentoChrome
    }

    Loader {
        anchors.fill: parent
        active: root.idle
        sourceComponent: MediaEmptyState {}
    }

    Component {
        id: bentoChrome
        BentoChrome {
            player: root
        }
    }

    Component {
        id: materialChrome
        MaterialChrome {
            player: root
        }
    }
}
