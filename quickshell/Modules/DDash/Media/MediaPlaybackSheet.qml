pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Mpris
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.DDash
import qs.Modules.Settings.Widgets
import "../../../DCommon/Common/FocusNavigation.js" as FocusNavigation

// Qt moves a focused control along the whole window's tab chain before its parents see Tab, so every
// control in here hands Tab to cycleFocus itself.
FocusScope {
    id: root

    required property var player
    property Item returnFocusItem: null
    property string shownPanel: ""
    property bool closedByKey: false

    readonly property var panels: ["players", "devices", "volume", "lyrics"]
    readonly property string requestedPanel: root.player.panel
    readonly property bool opened: root.player.live && panels.includes(requestedPanel)
    readonly property bool shown: opened || progress > 0
    readonly property bool animationsEnabled: !Theme.reduceMotion
    // Material's shared axis: the controls slide out and fade first, then the sheet slides in from the
    // other side and fades in, so the two never show at once. Closing plays it backwards.
    readonly property real progress: motion.value
    readonly property real slideDistance: DashMetrics.mediaSheetSlideDistance * (I18n.isRtl ? -1 : 1)
    readonly property real controlsOpacity: Math.max(0, 1 - progress / DashMetrics.mediaSheetFadeThreshold)
    readonly property real controlsShift: -slideDistance * progress
    readonly property real pageOpacity: Math.max(0, Math.min(1, (progress - DashMetrics.mediaSheetFadeThreshold) / (1 - DashMetrics.mediaSheetFadeThreshold)))
    readonly property real pageShift: slideDistance * (1 - progress)
    readonly property var spring: Theme.springPreset("defaultSpatial")
    readonly property var sinks: shown && shownPanel === "devices" ? AudioService.getAvailableSinks() : []
    readonly property var mprisSources: shown && shownPanel === "players" ? (root.player.mediaSources || []).filter(s => s.kind === "mpris" && s.player) : []
    readonly property var audioStreams: shown && shownPanel === "players" ? (root.player.mediaSources || []).filter(s => s.kind === "stream") : []
    readonly property var lyrics: LyricsService.controller
    readonly property bool listsLyrics: opened && shownPanel === "lyrics"
    // The closing spring can pass zero and come back, so the list loads on open only and
    // stays until the sheet is hidden.
    readonly property bool keepsLyrics: shown && shownPanel === "lyrics"
    readonly property var lyricsChoices: keepsLyrics && lyrics.choices?.length > 0 ? [
        {
            "source": ""
        }
    ].concat(lyrics.choices) : []
    readonly property string lyricsChosen: lyricsChoices.some(choice => choice.source === lyrics.chosen) ? lyrics.chosen : ""
    readonly property string emptyText: {
        switch (shownPanel) {
        case "devices":
            return sinks.length === 0 ? I18n.tr("No output devices found") : "";
        case "players":
            return mprisSources.length === 0 && audioStreams.length === 0 ? I18n.tr("No Active Players") : "";
        case "lyrics":
            if (!lyrics.choices)
                return I18n.tr("Loading...");
            return lyrics.choices.length === 0 ? I18n.tr("No results") : "";
        }
        return "";
    }
    readonly property var focusTargets: {
        const targets = [backButton];
        if (shownPanel === "players" && pauseOthersButton.visible)
            targets.push(pauseOthersButton);
        if (shownPanel === "volume")
            return targets.concat(volumeSlider);
        const repeater = {
            "devices": deviceRows,
            "lyrics": lyricsRows
        }[shownPanel] ?? playerRows;
        for (let i = 0; i < repeater.count; i++)
            targets.push(...(repeater.itemAt(i)?.focusTargets ?? []));
        if (shownPanel === "players") {
            const rows = streamRows;
            for (let i = 0; i < rows.count; i++) {
                const row = rows.itemAt(i) as ListRow;
                targets.push(...(row?.focusTargets ?? []));
            }
        }
        return targets;
    }
    readonly property Item focusTarget: focusTargets[0] ?? null
    // The list's edge fade reads this to blend into the sheet instead of a darker ancestor.
    readonly property color surfaceColor: Theme.cardSurface

    visible: shown
    enabled: opened
    opacity: pageOpacity
    transform: Translate {
        x: root.pageShift
    }

    onRequestedPanelChanged: {
        if (!panels.includes(requestedPanel))
            return;
        shownPanel = requestedPanel;
        flickable.contentY = 0;
    }

    onListsLyricsChanged: {
        if (listsLyrics)
            lyrics.listChoices();
    }
    onKeepsLyricsChanged: {
        if (!keepsLyrics)
            lyrics.dropChoices();
    }
    Component.onDestruction: lyrics.dropChoices()

    onOpenedChanged: {
        motion.retarget(opened ? 1 : 0);
        if (opened) {
            closedByKey = false;
            root.forceActiveFocus(Qt.OtherFocusReason);
            return;
        }
        if (!FocusNavigation.containsFocus(root))
            return;
        // Only a sheet left by keyboard hands back a focus ring, and the controls it returns to turn
        // usable only once this change has gone through.
        const keyboard = closedByKey || (Window.activeFocusItem?.visualFocus ?? false);
        Qt.callLater(() => {
            if (keyboard)
                FocusNavigation.focusItem(returnFocusItem, false);
            else
                returnFocusItem?.forceActiveFocus(Qt.OtherFocusReason);
        });
    }

    function close() {
        root.player.panel = "";
    }

    function handoffFocus(showRing, resolveTargets) {
        Qt.callLater(() => {
            if (!root.opened)
                return;
            const list = typeof resolveTargets === "function" ? resolveTargets() : (resolveTargets || []);
            const target = list.find(item => item?.visible && item.enabled) ?? backButton;
            if (!target)
                return;
            if (showRing)
                FocusNavigation.focusItem(target, false);
            else
                target.forceActiveFocus(Qt.OtherFocusReason);
        });
    }

    function handoffRowFocus(row, keyboard, resolveTargets) {
        const showRing = keyboard || (row?.visualFocus ?? false);
        if (!showRing && !FocusNavigation.containsFocus(row))
            return;
        handoffFocus(showRing, resolveTargets);
    }

    function lyricsTitle(choice) {
        switch (choice.source) {
        case "":
            return I18n.tr("Auto");
        case "sidecar":
            return I18n.tr("Local");
        }
        return MediaOptions.lyricsProviderCatalog.find(provider => provider.id === choice.source)?.text ?? choice.attribution?.name ?? choice.source;
    }

    function lyricsPrecision(choice) {
        if (choice.instrumental)
            return I18n.tr("Instrumental", "Track has no lyrics because it is instrumental");
        switch (choice.sync) {
        case "word":
            return I18n.tr("Word synced", "Lyrics are timed per word");
        case "line":
            return I18n.tr("Line synced", "Lyrics are timed per line");
        }
        return I18n.tr("Unsynced", "Lyrics have no timestamps");
    }

    // Why Auto ranks a source below the others.
    function lyricsProblem(choice) {
        switch (choice.problem) {
        case "length":
            return I18n.tr("Different length", "Lyrics were timed for a recording of another length than the playing track");
        case "overrun":
            return I18n.tr("Runs past the end", "Lyrics have lines timed after the playing track ends");
        }
        return "";
    }

    function lyricsSubtitle(choice) {
        if (choice.source !== "")
            return lyricsPrecision(choice);
        if (lyricsChosen !== "")
            return "";
        const shown = (lyrics.choices ?? []).find(listed => listed.source === lyrics.source);
        return shown ? lyricsTitle(shown) + " · " + lyricsPrecision(shown) : lyrics.attributionName;
    }

    function lyricsIcon(choice) {
        switch (choice.source) {
        case "":
            return "auto_awesome";
        case "sidecar":
            return "description";
        }
        return "lyrics";
    }

    function cycleFocus(backwards) {
        if (FocusNavigation.moveFocus(focusTargets, backwards))
            return;
        const targets = focusTargets.filter(item => item?.visible && item.enabled);
        FocusNavigation.focusItem(backwards ? targets[targets.length - 1] : targets[0], backwards);
    }

    Keys.onPressed: event => {
        const volume = shownPanel === "volume" && root.player.volumeAvailable;
        switch (event.key) {
        case Qt.Key_K:
            if (!volume)
                return;
            root.player.adjustVolume(AudioService.wheelVolumeStep);
            break;
        case Qt.Key_J:
            if (!volume)
                return;
            root.player.adjustVolume(-AudioService.wheelVolumeStep);
            break;
        case Qt.Key_M:
            if (!volume)
                return;
            root.player.toggleMute();
            break;
        case Qt.Key_Escape:
            closedByKey = true;
            close();
            break;
        case Qt.Key_Tab:
        case Qt.Key_Backtab:
            cycleFocus(event.key === Qt.Key_Backtab);
            break;
        default:
            return;
        }
        event.accepted = true;
    }

    SpringMotion {
        id: motion
        reducedMotion: !root.animationsEnabled
        stiffness: root.spring.stiffness
        damping: root.spring.damping
        positionEpsilon: DashMetrics.mediaSheetSettleProgress
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.cornerRadiusXL
        color: root.surfaceColor
    }

    Item {
        id: header

        x: Theme.spacingL
        y: Theme.spacingL
        width: parent.width - Theme.spacingL * 2
        height: backButton.height

        DIconButton {
            id: backButton
            focusRingColor: root.player.focusRing
            width: buttonSize
            variant: "tonal"
            round: false
            iconName: I18n.isRtl ? "arrow_forward" : "arrow_back"
            containerColor: Theme.chipSurfaceNested
            contentColor: Theme.onSurfaceVariant
            tooltipText: I18n.tr("Back")
            Keys.onTabPressed: root.cycleFocus(false)
            Keys.onBacktabPressed: root.cycleFocus(true)
            onClicked: root.close()
        }

        StyledText {
            anchors.left: backButton.right
            anchors.leftMargin: Theme.spacingM
            anchors.right: pauseOthersButton.visible ? pauseOthersButton.left : parent.right
            anchors.rightMargin: pauseOthersButton.visible ? Theme.spacingS : 0
            anchors.verticalCenter: parent.verticalCenter
            text: {
                switch (root.shownPanel) {
                case "devices":
                    return I18n.tr("Play on", "Audio output selection sheet title");
                case "volume":
                    return (root.player.streamFocused || root.player.usePlayerVolume) ? I18n.tr("Media volume") : I18n.tr("Volume");
                case "lyrics":
                    return I18n.tr("Lyrics providers", "Lyrics source priority settings");
                }
                return I18n.tr("Players", "Media player selection");
            }
            color: Theme.onSurface
            font.pixelSize: Theme.fontSizeXLarge
            font.weight: Theme.fontWeightMedium
            elide: Text.ElideRight
        }

        DButton {
            id: pauseOthersButton

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.shownPanel === "players" && root.player.liveSourceCount >= 2
            buttonHeight: backButton.height
            variant: "tonal"
            backgroundColor: Theme.chipSurfaceNested
            textColor: Theme.onSurface
            focusRingColor: root.player.focusRing
            iconName: "pause"
            text: I18n.tr("Pause others", "Pause other playing media sources")
            Keys.onTabPressed: root.cycleFocus(false)
            Keys.onBacktabPressed: root.cycleFocus(true)
            onClicked: root.player.pauseOtherSources()
            onVisibleChanged: {
                if (visible || !root.opened || !FocusNavigation.containsFocus(pauseOthersButton))
                    return;
                root.handoffFocus(pauseOthersButton.visualFocus, [backButton]);
            }
        }
    }

    DFlickable {
        id: flickable

        anchors.fill: parent
        anchors.margins: Theme.spacingL
        anchors.topMargin: header.y + header.height + Theme.spacingM
        contentHeight: content.implicitHeight
        clip: true

        Column {
            id: content

            width: flickable.width
            spacing: Theme.spacingM

            SettingsGroup {
                width: parent.width
                visible: root.shownPanel === "players" && root.mprisSources.length > 0
                slotColor: Theme.chipSurface
                customPaddingH: Theme.spacingL
                customPaddingV: Theme.spacingM

                Repeater {
                    id: playerRows

                    model: root.mprisSources.length

                    ListRow {
                        id: playerRow

                        required property int index
                        readonly property var entry: root.mprisSources[index] ?? null
                        readonly property var playerObj: entry?.player ?? null
                        readonly property bool isPlaying: playerObj?.playbackState === MprisPlaybackState.Playing
                        readonly property bool isPinned: !!playerObj?.identity && MprisController.pinnedIdentity === playerObj.identity
                        readonly property string dbusAppId: playerObj?.dbusName ? String(playerObj.dbusName).replace(/^org\.mpris\.MediaPlayer2\./, "").replace(/\.instance.*$/, "") : ""
                        readonly property string appId: entry?.appId || playerObj?.desktopEntry || dbusAppId || playerObj?.identity || ""

                        title: entry?.chipLabel || playerObj?.identity || ""
                        subtitle: [playerObj?.trackTitle, playerObj?.trackArtist].filter(Boolean).join(" · ")
                        active: !root.player.streamFocused && playerObj === root.player.activePlayer
                        onClicked: keyboard => {
                            if (!entry)
                                return;
                            root.player.activateSource(entry);
                            root.handoffRowFocus(playerRow, keyboard, [toggleButton, pinButton]);
                        }
                        Keys.onTabPressed: root.cycleFocus(false)
                        Keys.onBacktabPressed: root.cycleFocus(true)

                        leading: AppIcon {
                            appId: playerRow.appId
                            iconSize: Theme.iconSize
                            fallbackIconName: "music_note"
                            fallbackIconColor: playerRow.iconColor
                        }

                        focusTargets: (clickable ? [playerRow] : []).concat([toggleButton, pinButton])

                        DActionButton {
                            id: toggleButton

                            iconName: playerRow.isPlaying ? "pause" : "play_arrow"
                            iconColor: playerRow.active ? playerRow.iconColor : Theme.onSurfaceVariant
                            focusRingColor: root.player.focusRing
                            tooltipText: playerRow.isPlaying ? I18n.tr("Pause") : I18n.tr("Play")
                            Accessible.name: tooltipText + ": " + playerRow.title
                            Keys.onTabPressed: root.cycleFocus(false)
                            Keys.onBacktabPressed: root.cycleFocus(true)
                            onClicked: if (playerRow.entry) root.player.toggleSourcePlayback(playerRow.entry)
                        }

                        DActionButton {
                            id: pinButton

                            iconName: "push_pin"
                            iconFilled: playerRow.isPinned
                            iconColor: playerRow.isPinned ? playerRow.iconColor : playerRow.supportingContentColor
                            focusRingColor: root.player.focusRing
                            tooltipText: playerRow.isPinned ? I18n.tr("Unpin") : I18n.tr("Pin", "verb, keep an item pinned in place")
                            Accessible.name: tooltipText
                            Keys.onTabPressed: root.cycleFocus(false)
                            Keys.onBacktabPressed: root.cycleFocus(true)
                            onClicked: {
                                if (playerRow.playerObj?.identity)
                                    MprisController.setPinned(playerRow.isPinned ? "" : playerRow.playerObj.identity);
                            }
                        }
                    }
                }
            }

            SettingsGroup {
                width: parent.width
                visible: root.shownPanel === "players" && root.audioStreams.length > 0
                slotColor: Theme.chipSurface
                customPaddingH: Theme.spacingL
                customPaddingV: Theme.spacingM

                Repeater {
                    id: streamRows

                    model: root.audioStreams.length

                    ListRow {
                        id: streamRow

                        required property int index
                        readonly property var entry: root.audioStreams[index] ?? null
                        readonly property bool hasStream: !!entry?.stream?.audio
                        readonly property bool isMuted: !hasStream || AudioService.isSilent(entry.stream)

                        title: (entry?.title ? entry.baseLabel : entry?.chipLabel) || entry?.chipLabel || entry?.baseLabel || ""
                        subtitle: (entry?.title && entry.title !== title) ? entry.title : ""
                        active: root.player.activeSourceKey === entry?.key
                        clickable: !active && hasStream
                        onClicked: keyboard => {
                            if (!entry || !hasStream)
                                return;
                            root.player.activateSource(entry);
                            root.handoffRowFocus(streamRow, keyboard, [muteButton]);
                        }
                        Keys.onTabPressed: root.cycleFocus(false)
                        Keys.onBacktabPressed: root.cycleFocus(true)

                        leading: AppIcon {
                            appId: streamRow.entry?.appId ?? ""
                            iconSize: Theme.iconSize
                            fallbackIconName: streamRow.isMuted ? "volume_off" : "volume_up"
                            fallbackIconColor: streamRow.iconColor
                        }

                        focusTargets: (clickable ? [streamRow] : []).concat(muteButton.enabled ? [muteButton] : [])

                        DActionButton {
                            id: muteButton

                            enabled: streamRow.hasStream
                            iconName: streamRow.isMuted ? "volume_off" : "volume_up"
                            iconColor: streamRow.active ? streamRow.iconColor : Theme.onSurfaceVariant
                            focusRingColor: root.player.focusRing
                            tooltipText: streamRow.isMuted ? I18n.tr("Unmute", "Unmute media volume") : I18n.tr("Mute", "Mute media volume")
                            Accessible.name: tooltipText + ": " + streamRow.title
                            Keys.onTabPressed: root.cycleFocus(false)
                            Keys.onBacktabPressed: root.cycleFocus(true)
                            onClicked: if (streamRow.entry) root.player.toggleSourcePlayback(streamRow.entry)
                        }
                    }
                }
            }

            SettingsGroup {
                width: parent.width
                visible: root.shownPanel === "devices" && root.sinks.length > 0
                slotColor: Theme.chipSurface
                customPaddingH: Theme.spacingL
                customPaddingV: Theme.spacingM

                Repeater {
                    id: deviceRows

                    model: root.sinks

                    ListRow {
                        id: deviceRow

                        required property var modelData

                        iconName: AudioService.sinkIcon(modelData)
                        title: AudioService.displayName(modelData)
                        subtitle: root.player.outputStatus(modelData)
                        active: modelData === AudioService.sink
                        onClicked: keyboard => {
                            AudioService.setSink(modelData);
                            root.handoffRowFocus(deviceRow, keyboard, () => volumeLoader.item?.focusTargets ?? []);
                        }
                        Keys.onTabPressed: root.cycleFocus(false)
                        Keys.onBacktabPressed: root.cycleFocus(true)

                        focusTargets: clickable ? [deviceRow] : volumeLoader.item?.focusTargets ?? []

                        body: Loader {
                            id: volumeLoader
                            width: parent.width
                            active: deviceRow.active && !!deviceRow.modelData?.audio
                            visible: active

                            sourceComponent: MediaSinkVolume {
                                node: deviceRow.modelData
                                hostCyclesFocus: true
                                onCycleFocusRequested: backwards => root.cycleFocus(backwards)
                                label: deviceRow.title
                                contentColor: deviceRow.titleColor
                                rowColor: deviceRow.rowColor
                                insetColor: Theme.chipSurfaceNested
                            }
                        }
                    }
                }
            }

            SettingsGroup {
                width: parent.width
                visible: root.lyricsChoices.length > 0
                slotColor: Theme.chipSurface
                customPaddingH: Theme.spacingL
                customPaddingV: Theme.spacingM

                Repeater {
                    id: lyricsRows

                    model: root.lyricsChoices

                    ListRow {
                        id: lyricsRow

                        required property var modelData

                        iconName: root.lyricsIcon(modelData)
                        title: root.lyricsTitle(modelData)
                        subtitle: root.lyricsSubtitle(modelData)
                        trailingBadge: root.lyricsProblem(modelData)
                        trailingBadgeColor: active ? supportingContentColor : Theme.warning
                        active: modelData.source === root.lyricsChosen
                        onClicked: keyboard => {
                            root.lyrics.choose(modelData.source);
                            root.handoffRowFocus(lyricsRow, keyboard, []);
                        }
                        Keys.onTabPressed: root.cycleFocus(false)
                        Keys.onBacktabPressed: root.cycleFocus(true)
                    }
                }
            }

            Column {
                width: parent.width
                visible: root.shownPanel === "volume"
                spacing: Theme.spacingM

                StyledText {
                    width: parent.width
                    text: root.player.streamFocused ? (root.player.presentation?.identity ?? "") : (root.player.usePlayerVolume ? root.player.activePlayer?.identity ?? "" : AudioService.displayName(AudioService.sink))
                    color: Theme.onSurfaceVariant
                    font.pixelSize: Theme.fontSizeMedium
                    elide: Text.ElideRight
                }

                MediaVolumeSlider {
                    id: volumeSlider
                    width: parent.width
                    volume: root.player.currentVolume
                    muted: root.player.volumeMuted
                    maximumVolume: root.player.maxVolumePercent
                    enabled: root.player.volumeAvailable
                    accent: root.player.accent
                    accentText: root.player.onAccent
                    trackColor: root.player.accentTrack
                    focusRingColor: root.player.focusRing
                    Keys.onTabPressed: root.cycleFocus(false)
                    Keys.onBacktabPressed: root.cycleFocus(true)
                    onVolumeChangedByUser: volume => root.player.setVolume(volume)
                    onMuteRequested: root.player.toggleMute()
                }
            }

            StyledText {
                width: parent.width
                visible: text !== ""
                text: root.emptyText
                color: Theme.onSurfaceVariant
                wrapMode: Text.Wrap
            }
        }
    }

    // The active row has nothing to do on click, so the selected output is reached through its volume controls.
    component ListRow: SettingsRow {
        id: listRow

        property var focusTargets: clickable ? [listRow] : []

        paddingH: Theme.spacingL
        paddingV: Theme.spacingM
        rowColor: Theme.chipSurface
        selectedRowColor: root.player.useArtAccent ? root.player.accentContainer : Theme.selectedContainer
        selectedContentColor: root.player.useArtAccent ? root.player.onAccentContainer : Theme.onSelectedContainer
        iconColor: active ? (root.player.useArtAccent ? root.player.onAccentContainer : Theme.accentOnSelectedContainer) : root.player.accent
        clickable: !active
        Accessible.selected: active
    }
}
