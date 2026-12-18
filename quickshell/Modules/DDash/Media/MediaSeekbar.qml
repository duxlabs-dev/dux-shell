import QtQuick
import qs.Widgets
import qs.Modules.DDash

DSeekbar {
    id: root

    required property var player

    height: DashMetrics.mediaSeekbarHeight
    activePlayer: root.player.activePlayer
    stableLength: root.player.presentation?.length ?? 0
    enabled: stableLength > 0
    accentColor: root.player.accent
    accentTrackColor: root.player.accentTrack
    accentSubtleColor: root.player.accentSubtle
    focusRingColor: root.player.focusRing
    onIsSeekingChanged: root.player.isSeeking = isSeeking
    onSeekRequested: root.player.noteSeek()

    Binding {
        target: root
        property: "isSeeking"
        value: root.player.isSeeking
        when: !root.isSeeking
        restoreMode: Binding.RestoreNone
    }
}
