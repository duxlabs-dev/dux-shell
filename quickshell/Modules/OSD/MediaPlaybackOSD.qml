import QtQuick
import qs.Common
import qs.Services
import qs.Widgets

DOSD {
    id: root

    osdKind: "mediaPlayback"

    readonly property int artDecodeSize: Math.max(1, Math.ceil(Math.max(alignedWidth, alignedHeight) * (screen?.devicePixelRatio ?? 1)))
    readonly property bool useVertical: isVerticalLayout

    osdWidth: useVertical ? Theme.osdHeight : Math.min(Theme.osdMediaWidth, screenWidth - Theme.spacingM * 2)
    osdHeight: useVertical ? Math.max(Theme.osdHeight, (contentLoader.item?.naturalHeight ?? 0) + Theme.spacingS * 2) : Theme.osdHeight
    autoHideInterval: Timing.mediaPlaybackHold
    enableMouseInteraction: true

    MediaPlaybackWatcher {
        id: playbackWatcher

        vertical: root.useVertical
        artDecodeSize: root.artDecodeSize
        onPulse: root.show()
        onPlayerLost: root.hide()
    }

    content: MediaPlaybackContent {
        watcher: playbackWatcher
        vertical: root.useVertical
        onInteracted: root.resetHideTimer()

        MouseArea {
            anchors.fill: parent
            z: -1
            onClicked: root.hide()
        }
    }
}
