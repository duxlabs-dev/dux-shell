pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets

Item {
    id: root

    required property var watcher
    property bool vertical: false
    // The OSD floats a button-height pill inside a taller surface; the island fills its whole face instead.
    property real innerHeight: Theme.buttonHeightS
    property real sideInset: Theme.spacingS
    property real edge: Theme.spacingS
    property real trailingEdge: Theme.spacingS
    property real controlPadding: 0
    property bool inlineText: false
    property real backgroundRadius: -1

    readonly property var player: root.watcher.player
    readonly property real naturalWidth: contentLoader.item?.naturalWidth ?? 0
    readonly property real naturalHeight: contentLoader.item?.naturalHeight ?? 0
    readonly property real gap: Theme.spacingS
    readonly property real inlineTitleShare: 0.6
    readonly property real playSize: Math.min(Theme.buttonHeightS, root.innerHeight - root.controlPadding * 2)
    readonly property real sideSize: Math.min(Theme.buttonHeightXS, root.playSize)

    signal interacted

    component ArtBackdrop: Item {
        visible: TrackArtService.resolvedArtUrl !== ""

        Image {
            id: bgImage

            sourceSize: Qt.size(root.watcher.artDecodeSize, root.watcher.artDecodeSize)
            anchors.centerIn: parent
            width: Math.max(parent.width, parent.height)
            height: width
            source: TrackArtService.resolvedArtUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            retainWhileLoading: true
            cache: true
            visible: false
        }

        ClippingRectangle {
            anchors.fill: parent
            radius: root.backgroundRadius >= 0 ? root.backgroundRadius : Theme.fullRadius(width, height)
            color: "transparent"
            opacity: 0.7

            MultiEffect {
                anchors.centerIn: parent
                width: bgImage.width
                height: bgImage.height
                source: bgImage
                blurEnabled: true
                blurMax: 64
                blur: 0.3
                saturation: -0.2
                brightness: -0.25
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: root.backgroundRadius >= 0 ? root.backgroundRadius : Theme.fullRadius(width, height)
            color: Theme.hostSurface
            opacity: 0.3
        }
    }

    Loader {
        id: contentLoader

        anchors.fill: parent
        sourceComponent: root.vertical ? verticalContent : horizontalContent
    }

    Component {
        id: horizontalContent

        Item {
            readonly property real naturalWidth: root.edge + root.gap + root.trailingEdge + transportControls.width + (root.inlineText ? titleText.implicitWidth + subtitleText.implicitWidth + textGrid.columnSpacing : Math.max(titleText.implicitWidth, subtitleText.implicitWidth))

            Item {
                anchors.centerIn: parent
                width: parent.width - root.sideInset * 2
                height: root.innerHeight

                ArtBackdrop {
                    anchors.fill: parent
                }

                Row {
                    id: transportControls

                    x: root.edge
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacingXXS

                    DActionButton {
                        buttonSize: root.sideSize
                        anchors.verticalCenter: parent.verticalCenter
                        objectName: "previousTrack"
                        iconName: "skip_previous"
                        iconSize: Theme.iconSizeSmall
                        iconColor: Theme.onSurface
                        Accessible.name: I18n.tr("Previous")
                        enabled: root.player?.canGoPrevious ?? false
                        onClicked: {
                            MprisController.previousOrRewind();
                            root.interacted();
                        }
                    }

                    DIconButton {
                        width: root.playSize
                        buttonSize: root.playSize
                        variant: "filled"
                        round: false
                        checkable: true
                        checked: root.watcher.playing
                        iconFilled: false
                        iconName: root.watcher.displayIcon
                        containerColor: MediaAccentService.accentContainer
                        contentColor: MediaAccentService.onAccentContainer
                        enabled: root.player?.canTogglePlaying ?? false
                        Accessible.name: root.watcher.playing ? I18n.tr("Pause") : I18n.tr("Play")
                        onClicked: {
                            root.watcher.togglePlaying();
                            root.interacted();
                        }
                    }

                    DActionButton {
                        buttonSize: root.sideSize
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "skip_next"
                        iconSize: Theme.iconSizeSmall
                        iconColor: Theme.onSurface
                        Accessible.name: I18n.tr("Next")
                        enabled: root.player?.canGoNext ?? false
                        onClicked: {
                            MprisController.next();
                            root.interacted();
                        }
                    }
                }

                GridLayout {
                    id: textGrid

                    x: root.edge + root.gap + transportControls.width
                    width: parent.width - transportControls.width - root.edge - root.gap - root.trailingEdge
                    anchors.verticalCenter: parent.verticalCenter
                    columns: root.inlineText ? 2 : 1
                    columnSpacing: Theme.spacingS
                    rowSpacing: Theme.spacingXXS

                    StyledText {
                        id: titleText

                        Layout.fillWidth: !root.inlineText
                        Layout.maximumWidth: root.inlineText ? textGrid.width * root.inlineTitleShare : Number.POSITIVE_INFINITY
                        text: root.player ? (root.watcher.displayTitle || I18n.tr("Unknown Title")) : ""
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Theme.fontWeightMedium
                        color: Theme.surfaceText
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }

                    StyledText {
                        id: subtitleText

                        Layout.fillWidth: true
                        text: root.player ? ((root.watcher.displayArtist || I18n.tr("Unknown Artist")) + (root.watcher.displayAlbum ? ` • ${root.watcher.displayAlbum}` : "")) : ""
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Theme.fontWeight
                        color: root.inlineText ? Theme.surfaceTextSecondary : Theme.surfaceText
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    Component {
        id: verticalContent

        Item {
            id: face

            readonly property real pillWidth: width - root.sideInset * 2
            readonly property real playDiameter: Math.min(Theme.buttonHeightS, pillWidth - root.controlPadding * 2)
            readonly property real sideDiameter: Math.min(Theme.buttonHeightXS, playDiameter)
            readonly property real artSize: playDiameter
            readonly property real naturalHeight: stack.height + root.edge * 2

            Item {
                anchors.centerIn: parent
                width: parent.pillWidth
                height: parent.height - root.sideInset * 2

                ArtBackdrop {
                    anchors.fill: parent
                }

                Column {
                    id: stack

                    anchors.centerIn: parent
                    spacing: root.gap / 2

                    ClippingRectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: face.artSize
                        height: width
                        radius: Theme.cornerRadiusS
                        color: Theme.surfaceContainerHigh
                        visible: TrackArtService.resolvedArtUrl !== ""

                        Image {
                            anchors.fill: parent
                            sourceSize: Qt.size(root.watcher.artDecodeSize, root.watcher.artDecodeSize)
                            source: TrackArtService.resolvedArtUrl
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            retainWhileLoading: true
                            cache: true
                        }
                    }

                    DActionButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        buttonSize: face.sideDiameter
                        iconName: "skip_previous"
                        iconSize: Theme.iconSizeSmall
                        iconColor: Theme.onSurface
                        Accessible.name: I18n.tr("Previous")
                        enabled: root.player?.canGoPrevious ?? false
                        onClicked: {
                            MprisController.previousOrRewind();
                            root.interacted();
                        }
                    }

                    DIconButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: face.playDiameter
                        buttonSize: face.playDiameter
                        variant: "filled"
                        round: false
                        checkable: true
                        checked: root.watcher.playing
                        iconFilled: false
                        iconName: root.watcher.displayIcon
                        containerColor: MediaAccentService.accentContainer
                        contentColor: MediaAccentService.onAccentContainer
                        enabled: root.player?.canTogglePlaying ?? false
                        Accessible.name: root.watcher.playing ? I18n.tr("Pause") : I18n.tr("Play")
                        onClicked: {
                            root.watcher.togglePlaying();
                            root.interacted();
                        }
                    }

                    DActionButton {
                        anchors.horizontalCenter: parent.horizontalCenter
                        buttonSize: face.sideDiameter
                        iconName: "skip_next"
                        iconSize: Theme.iconSizeSmall
                        iconColor: Theme.onSurface
                        Accessible.name: I18n.tr("Next")
                        enabled: root.player?.canGoNext ?? false
                        onClicked: {
                            MprisController.next();
                            root.interacted();
                        }
                    }
                }
            }
        }
    }
}
