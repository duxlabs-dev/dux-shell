pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Modules.DBar.Widgets
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import "../../Common/LyricLayout.js" as LyricLayout

Item {
    id: root

    required property var mediaModel

    property bool dense: false
    property color foreground: Theme.surfaceText
    property var widgetData: null
    property bool artworkVisible: true
    property string artworkShape: SettingsData.widgetOption("music", widgetData, "mediaArtworkShape")
    property string visualizerMode: SettingsData.widgetOption("music", widgetData, "mediaVisualizerMode")
    property string titleMode: SettingsData.widgetOption("music", widgetData, "mediaTitleMode")
    property int titleDuration: SettingsData.widgetOption("music", widgetData, "mediaTitleDuration")
    property real titleMaxWidth: SettingsData.widgetOption("music", widgetData, "mediaTitleMaxWidth")
    readonly property bool visualizerShown: visualizerMode === "always" || (visualizerMode === "playing" && mediaModel.playing)
    readonly property bool titleShown: titleMode === "always" || (titleMode === "changes" && titleFlashing)
    property bool titleFlashing: false
    readonly property string trackTitle: mediaModel.title
    readonly property bool trackAvailable: mediaModel.available
    property real contentScale: 1
    // Room held open between the artwork and the rest, for a camera notch.
    property real notchGap: 0
    readonly property real artworkGap: root.notchGap > 0 ? root.notchGap : Theme.spacingXS
    readonly property real notchGapCentre: Theme.spacingS + root.artworkSize + root.notchGap / 2
    property bool isVertical: false
    property real artworkSize: Theme.iconSizeLarge
    readonly property real textGutter: Theme.spacingXS
    readonly property real cavaWidth: 20
    readonly property real minTextWidth: 48
    readonly property real clockLeadPad: Theme.spacingXS / 2
    readonly property real clockTrailPad: Theme.spacingS
    readonly property real clockPillHeight: root.dense ? Math.max(22, root.artworkSize - Theme.spacingXS) : 32
    // A fully rounded side strip crowds square content, so the vertical face insets on both axes.
    readonly property real verticalPad: Theme.spacingS
    readonly property real verticalArtworkSize: Math.max(12, Math.min(root.artworkSize, root.width - root.verticalPad * 2))
    readonly property string timeText: systemClock.date.toLocaleTimeString(I18n.locale(), SettingsData.getEffectiveTimeFormat(systemClock.date))
    readonly property string hourText: {
        const hours = systemClock.date.getHours();
        if (SettingsData.use24HourClock)
            return String(hours).padStart(2, "0");
        return String(hours === 0 ? 12 : (hours > 12 ? hours - 12 : hours)).padStart(2, "0");
    }
    readonly property string minuteText: String(systemClock.date.getMinutes()).padStart(2, "0")
    property bool clockVisible: false
    property bool controlsVisible: false
    readonly property var controlPlayer: root.mediaModel.player ?? null
    readonly property bool controlsShown: root.controlsVisible && !!root.controlPlayer
    readonly property real controlSize: Math.max(Theme.iconSizeMedium, Math.min(root.artworkSize, Theme.iconSize * root.contentScale))
    readonly property real controlsLength: root.controlSize * 3 + Theme.spacingXS * 2
    property bool lyricsEnabled: false
    property bool scrollLyrics: SettingsData.widgetOption("music", widgetData, "mediaScrollLyrics")
    readonly property bool lyricsWanted: lyricsEnabled && LyricsService.allowed && !isVertical
    readonly property bool lyricsLive: lyricsWanted && enabled && titleShown
    readonly property bool lyricActive: {
        if (!lyricsLive)
            return false;
        const controller = LyricsService.controller;
        if (!controller.enabled || !controller.synced)
            return false;
        const parts = controller.lines[controller.activeIndex]?.parts ?? [];
        return parts.some(part => LyricLayout.hasWords(part.x));
    }
    property real maxLength: Infinity
    property var lyricWidths: []
    property real lyricWordWidth: 0
    readonly property real titleFontSize: Theme.fontSizeSmall * root.contentScale
    readonly property real chromeWidth: {
        let width = Theme.spacingS + Theme.spacingXS;
        if (root.artworkVisible)
            width += root.artworkSize + root.artworkGap;
        if (wave.retained)
            width += root.cavaWidth + (titleSlot.retained ? Theme.spacingXS : 0);
        if (titleSlot.retained)
            width += root.textGutter * 2;
        if (root.controlsShown)
            width += root.controlsLength + Theme.spacingXS;
        if (root.clockVisible)
            width += clockText.width + Theme.spacingXS * 2 + Theme.spacingS;
        return width;
    }
    readonly property real lyricWidth: LyricsService.controller.synced ? LyricLayout.pageWidth(root.lyricWidths, root.maxLength - root.chromeWidth, root.minTextWidth, root.lyricWordWidth / 2) : 0
    readonly property real titleWidth: {
        const natural = Math.max(root.minTextWidth, titleMetrics.width, root.dense ? 0 : artistMetrics.width);
        return root.titleMaxWidth > 0 ? Math.min(natural, Math.max(root.minTextWidth, root.titleMaxWidth * root.contentScale)) : natural;
    }
    readonly property real naturalTextWidth: root.lyricWidth > 0 ? root.lyricWidth : root.titleWidth
    readonly property real measuredWidth: root.chromeWidth + (titleSlot.retained ? root.naturalTextWidth : 0)

    onLyricsWantedChanged: measureLyrics()
    onTrackTitleChanged: flashTitle()
    onTrackAvailableChanged: flashTitle()
    onTitleModeChanged: titleFlashing = false
    Component.onCompleted: flashTitle()

    function flashTitle() {
        if (root.titleMode !== "changes" || !root.trackAvailable)
            return;
        root.titleFlashing = true;
        if (titleTimer.running)
            titleTimer.restart();
    }

    function measureLyrics() {
        if (!root.lyricsWanted && root.lyricWidths.length === 0)
            return;
        const widths = [];
        let words = 0;
        for (const line of root.lyricsWanted ? LyricsService.controller.lines : []) {
            for (const part of line.parts) {
                if (part.background || !LyricLayout.hasWords(part.x))
                    continue;
                lyricMetrics.text = part.x.replace(/\s+/g, " ").trim();
                widths.push(lyricMetrics.width);
                words += lyricMetrics.text.split(" ").length;
            }
        }
        lyricMetrics.text = "";
        root.lyricWordWidth = words > 0 ? widths.reduce((sum, width) => sum + width, 0) / words : 0;
        root.lyricWidths = widths;
    }

    implicitWidth: isVertical ? artworkSize + verticalPad * 2 : measuredWidth
    implicitHeight: isVertical ? verticalFace.implicitHeight + verticalPad * 2 : artworkSize
    readonly property bool clockHovered: enabled && visible && ((clockArea.visible && clockArea.containsMouse) || (verticalClockArea.visible && verticalClockArea.containsMouse))
    readonly property bool controlsHovered: enabled && visible && (controlsHover.hovered || verticalControlsHover.hovered)
    signal clockClicked

    component MediaControlButton: MediaTransportButton {
        id: control

        readonly property bool isPlay: control.mediaAction === "play"

        width: root.controlSize
        height: root.controlSize
        buttonSize: root.controlSize
        iconSize: Math.min(Theme.iconSizeSmall * root.contentScale, root.controlSize - Theme.spacingS)
        round: !control.isPlay
        variant: control.isPlay ? "filled" : "standard"
        iconColor: control.filled ? control.contentColor : root.foreground
        playing: root.mediaModel.playing
    }

    StyledTextMetrics {
        id: titleMetrics

        font.pixelSize: root.titleFontSize
        font.weight: Theme.fontWeightMedium
        text: root.mediaModel.title
    }

    StyledTextMetrics {
        id: lyricMetrics

        font.pixelSize: root.titleFontSize
        font.weight: Theme.fontWeightMedium
        onFontChanged: root.measureLyrics()
    }

    Connections {
        target: LyricsService.controller

        function onLinesChanged() {
            root.measureLyrics();
        }
    }

    StyledTextMetrics {
        id: artistMetrics

        font.pixelSize: Theme.fontSizeXSmall * root.contentScale
        text: root.dense ? "" : root.mediaModel.artist
    }

    LyricsSubscription {
        active: root.lyricsLive && root.mediaModel.available
    }

    SystemClock {
        id: systemClock

        enabled: root.enabled && root.visible && root.clockVisible && !TimeDateService.clockResetting
        precision: SettingsData.showSeconds ? SystemClock.Seconds : SystemClock.Minutes
    }

    Timer {
        id: titleTimer

        interval: Math.max(500, Math.min(15000, root.titleDuration))
        running: root.titleFlashing && root.enabled
        onTriggered: root.titleFlashing = false
    }

    MediaArtwork {
        id: artwork

        anchors {
            left: parent.left
            leftMargin: Theme.spacingS
            verticalCenter: parent.verticalCenter
        }
        visible: !root.isVertical && root.artworkVisible
        width: root.artworkVisible ? root.artworkSize : 0
        height: width
        artUrl: root.mediaModel.artUrl

        Binding on cornerRadius {
            when: root.artworkShape !== "rounded"
            value: root.artworkShape === "circle" ? artwork.width / 2 : 0
        }
    }

    Row {
        visible: !root.isVertical
        anchors {
            left: artwork.right
            leftMargin: root.artworkVisible ? root.artworkGap : 0
            right: root.clockVisible ? rightActivity.left : parent.right
            rightMargin: Theme.spacingXS
            verticalCenter: parent.verticalCenter
        }
        height: root.artworkSize
        spacing: Theme.spacingXS

        FadePresence {
            id: wave

            anchors.verticalCenter: parent.verticalCenter
            ready: true
            shown: root.visualizerShown
            width: root.cavaWidth
            height: parent.height

            AudioVisualization {
                anchors.fill: parent
                maxBarHeight: Math.max(3, height - 2)
                idleIconName: "graphic_eq"
            }
        }

        FadePresence {
            id: titleSlot

            anchors.verticalCenter: parent.verticalCenter
            ready: true
            shown: root.titleShown
            width: parent.width - (wave.retained ? root.cavaWidth + parent.spacing : 0) - (controlsLoader.active ? controlsLoader.width + parent.spacing : 0)
            height: trackText.implicitHeight

            Column {
                id: trackText

                width: parent.width
                spacing: 0

                ScrollingText {
                    id: titleText

                    x: root.textGutter
                    width: parent.width - root.textGutter * 2
                    visible: !root.lyricActive
                    text: root.mediaModel.title
                    color: root.foreground
                    font.pixelSize: Theme.fontSizeSmall * root.contentScale
                    font.weight: Theme.fontWeightMedium
                    active: root.enabled && root.mediaModel.playing && root.titleShown
                    holdStartMs: 1600
                    holdEndMs: 1200
                    pxPerMs: 1 / 62.5
                    overscroll: root.textGutter
                }

                MediaLyricLine {
                    x: root.textGutter
                    width: parent.width - root.textGutter * 2
                    height: titleText.height
                    visible: root.lyricActive
                    controller: LyricsService.controller
                    color: root.foreground
                    font.pixelSize: titleText.font.pixelSize
                    font.weight: titleText.font.weight
                    live: root.enabled
                    playing: root.enabled && root.mediaModel.playing
                    scroll: root.scrollLyrics
                }

                StyledText {
                    x: root.textGutter
                    width: parent.width - root.textGutter * 2
                    visible: !root.dense
                    text: root.mediaModel.artist
                    color: Theme.withAlpha(root.foreground, Theme.surfaceTextSecondary.a)
                    font.pixelSize: Theme.fontSizeXSmall * root.contentScale
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }
        }

        Loader {
            id: controlsLoader

            anchors.verticalCenter: parent.verticalCenter
            active: root.controlsShown && !root.isVertical
            visible: active

            HoverHandler {
                id: controlsHover
            }

            sourceComponent: Row {
                spacing: Theme.spacingXS

                MediaControlButton {
                    anchors.verticalCenter: parent.verticalCenter
                    mediaAction: "previous"
                }

                MediaControlButton {
                    anchors.verticalCenter: parent.verticalCenter
                    mediaAction: "play"
                }

                MediaControlButton {
                    anchors.verticalCenter: parent.verticalCenter
                    mediaAction: "next"
                }
            }
        }
    }

    Item {
        id: rightActivity

        anchors {
            right: parent.right
            rightMargin: Theme.spacingS
            verticalCenter: parent.verticalCenter
        }
        width: root.clockVisible ? (clockText.width + Theme.spacingXS * 2) : 0
        height: root.clockPillHeight
        visible: root.clockVisible && !root.isVertical

        Rectangle {
            anchors.fill: parent
            radius: Math.min(Theme.cornerRadiusFull, height / 2)
            color: clockArea.containsMouse ? Theme.withAlpha(root.foreground, Theme.surfaceTextHover.a) : "transparent"

            NumericText {
                id: clockText

                anchors.centerIn: parent
                text: root.timeText
                color: root.foreground
                font.pixelSize: Theme.fontSizeSmall * root.contentScale
                font.weight: Theme.fontWeightMedium
            }

            MouseArea {
                id: clockArea

                anchors.verticalCenter: parent.verticalCenter
                x: -root.clockLeadPad
                width: parent.width + root.clockLeadPad + root.clockTrailPad
                height: root.height
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.clockClicked()
            }
        }
    }

    // A side strip has no room for track text, so the vertical face is artwork over the meter.
    Column {
        id: verticalFace

        anchors.centerIn: parent
        visible: root.isVertical
        spacing: Theme.spacingXS

        MediaArtwork {
            id: verticalArtwork

            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.artworkVisible
            width: root.verticalArtworkSize
            height: width
            artUrl: root.mediaModel.artUrl

            Binding on cornerRadius {
                when: root.artworkShape !== "rounded"
                value: root.artworkShape === "circle" ? verticalArtwork.width / 2 : 0
            }
        }

        AudioVisualization {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.visualizerShown
            width: root.verticalArtworkSize
            height: root.cavaWidth
            maxBarHeight: Math.max(3, height - 2)
            idleIconName: "graphic_eq"
        }

        Loader {
            id: verticalControlsLoader

            anchors.horizontalCenter: parent.horizontalCenter
            active: root.controlsShown && root.isVertical
            visible: active

            HoverHandler {
                id: verticalControlsHover
            }

            sourceComponent: Column {
                spacing: Theme.spacingXS

                MediaControlButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    mediaAction: "previous"
                }

                MediaControlButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    mediaAction: "play"
                }

                MediaControlButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    mediaAction: "next"
                }
            }
        }

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.clockVisible
            width: verticalClock.width
            height: verticalClock.height

            // A side strip cannot fit "10:42 PM" on one line, so the hour sits over the minute.
            Column {
                id: verticalClock

                spacing: 0

                NumericText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.hourText
                    reserveText: "00"
                    color: root.foreground
                    font.pixelSize: Theme.fontSizeSmall * root.contentScale
                    font.weight: Theme.fontWeightMedium
                }

                NumericText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: root.minuteText
                    reserveText: "00"
                    color: Theme.withAlpha(root.foreground, Theme.surfaceTextMedium.a)
                    font.pixelSize: Theme.fontSizeSmall * root.contentScale
                    font.weight: Theme.fontWeightMedium
                }
            }

            MouseArea {
                id: verticalClockArea
                anchors.centerIn: parent
                width: root.width
                height: parent.height + Theme.spacingXS
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.clockClicked()
            }
        }
    }
}
