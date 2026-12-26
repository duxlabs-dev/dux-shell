pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.DDash

Item {
    id: root

    required property var player
    property bool showLyrics: true

    readonly property bool lyricsOpen: root.showLyrics && root.player.lyricsOpen
    readonly property bool lyricsReady: !LyricsService.controller.pending
    // The art stays up while lyrics first load, with the overlay's indicator on top. Once they have
    // shown, a reload on a track change keeps their place rather than flashing the art back in.
    property bool lyricsHeld: false
    readonly property bool lyricsShown: root.lyricsOpen && (lyricsReady || lyricsHeld)

    onLyricsOpenChanged: lyricsHeld = lyricsOpen && lyricsReady
    onLyricsReadyChanged: {
        if (lyricsReady && lyricsOpen)
            lyricsHeld = true;
    }
    readonly property bool animationsEnabled: !Theme.reduceMotion
    readonly property bool swapAnimated: animationsEnabled && !root.player.lyricsRestoring

    MediaArtSurface {
        id: surface

        readonly property real maxExtent: Math.min(parent.width, parent.height)
        readonly property real fitRatio: artStyle === "fit" ? artworkItem.aspectRatio : 1

        anchors.centerIn: parent
        width: fitRatio < 1 ? maxExtent * fitRatio : maxExtent
        height: fitRatio > 1 ? maxExtent / fitRatio : maxExtent
        artStyle: root.player.options?.artStyle ?? MediaOptions.defaultArtStyle
        playing: !!root.player.presentation?.playing
        live: root.player.live
        suspended: root.lyricsShown
        visible: opacity > 0
        opacity: root.lyricsShown ? 0 : 1
        scale: root.lyricsShown ? DashMetrics.mediaArtLyricsScale : 1

        Behavior on opacity {
            enabled: root.swapAnimated
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }

        Behavior on scale {
            enabled: root.swapAnimated
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveDefaultSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
            }
        }

        MediaArtwork {
            id: artworkItem

            anchors.fill: parent
            cornerRadius: 0
            fillMode: surface.artStyle === "fit" ? Image.PreserveAspectFit : Image.PreserveAspectCrop
            keepLoaded: Window.window?.visible ?? false
            freezePixelSize: root.lyricsShown
            placeholderIconSize: DashMetrics.mediaArtPlaceholderIcon
            animated: root.swapAnimated && root.player.live
            artUrl: root.player.presentation?.artUrl ?? ""
        }

        Loader {
            readonly property bool wantsAnimatedArt: surface.visible && surface.playing && root.player.live && !root.player.presentation?.isStream && (root.player.presentation?.artUrl ?? "") !== "" && AppleMusicArtService.animatedArtUrl !== ""

            anchors.fill: parent
            active: wantsAnimatedArt && MultimediaService.available
            source: "../../../Widgets/DAnimatedAlbumArt.qml"

            onWantsAnimatedArtChanged: {
                if (wantsAnimatedArt)
                    MultimediaService.ensureProbed();
            }
        }
    }

    Loader {
        anchors.fill: parent
        active: root.lyricsOpen
        opacity: root.lyricsOpen ? 1 : 0
        onLoaded: {
            if (root.player.ownsFocus())
                item.forceActiveFocus(Qt.PopupFocusReason);
        }

        sourceComponent: LyricsOverlay {
            player: root.player
            radius: 0
            backgroundColor: "transparent"
        }

        Behavior on opacity {
            enabled: root.swapAnimated
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }
    }

    // Outside the overlay: focus navigation counts a focused child of that scope as the overlay itself.
    DIconButton {
        id: sourceButton

        readonly property string panelId: "lyrics"

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Theme.spacingM
        visible: root.lyricsOpen && LyricsService.controller.found
        // Faded rather than hidden, so keyboard focus can still reach it.
        opacity: viewHover.hovered || visualFocus ? 1 : 0
        buttonSize: Theme.buttonHeightXS
        iconSize: Theme.iconSizeSmall
        variant: "tonal"
        iconName: "swap_horiz"
        containerColor: MediaAccentService.accentContainer
        contentColor: MediaAccentService.onAccentContainer
        focusRingColor: MediaAccentService.focusRing
        tooltipText: I18n.tr("Lyrics providers", "Lyrics source priority settings")
        onClicked: root.player.togglePanel(panelId, sourceButton)

        Behavior on opacity {
            enabled: root.animationsEnabled
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }
    }

    HoverHandler {
        id: viewHover
    }

    Binding {
        target: root.player
        when: root.showLyrics
        property: "lyricsSourceButton"
        value: sourceButton
        restoreMode: Binding.RestoreBindingOrValue
    }
}
