import QtQuick
import Quickshell.Services.Mpris
import Quickshell.Widgets
import qs.Common
import qs.Modules.DBar
import qs.Modules.Plugins
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import "../../../Common/LyricLayout.js" as LyricLayout
import "../../../DCommon/Common/WheelInput.js" as WheelInput
import "../BarScroll.js" as BarScroll

BasePill {
    id: root
    property var surfaceContext: null
    readonly property real contentScale: surfaceContext?.kind === "dock" ? widgetThickness / 40 : 1

    readonly property MprisPlayer activePlayer: MprisController.activePlayer
    readonly property bool playerAvailable: activePlayer !== null
    property bool editingBar: false
    readonly property bool editingPlaceholder: editingBar && !playerAvailable
    readonly property bool shown: playerAvailable || editingPlaceholder
    readonly property bool _hoverPreview: MprisController.isFirefoxYoutubeHoverPreview(activePlayer)
    readonly property bool _isPlaying: !!activePlayer && activePlayer.playbackState === 1 && !_hoverPreview

    readonly property bool __isChromeBrowser: {
        if (!activePlayer?.identity)
            return false;
        const id = activePlayer.identity.toLowerCase();
        return id.includes("chrome") || id.includes("chromium");
    }
    readonly property bool usePlayerVolume: activePlayer && activePlayer.volumeSupported && !__isChromeBrowser
    property bool compactMode: false
    property var widgetData: null
    readonly property bool adaptiveWidthEnabled: SettingsData.widgetOption("music", widgetData, "mediaAdaptiveWidthEnabled")
    readonly property bool adaptiveLyricsWidth: adaptiveWidthEnabled && SettingsData.widgetOption("music", widgetData, "mediaAdaptiveLyricsWidth")
    property real allottedPrimarySize: 0
    property bool layoutShrunk: false
    readonly property real naturalPrimarySize: isVerticalOrientation ? height : !shown ? 0 : Theme.pxCeil((editingPlaceholder ? (contentItem?.implicitWidth ?? 0) : (contentItem?.naturalContentWidth ?? 0)) + horizontalPadding * 2, dpr)
    readonly property real minimumPrimarySize: isVerticalOrientation ? height : !shown ? 0 : Theme.snap((editingPlaceholder ? (contentItem?.implicitWidth ?? 0) : (contentItem?.fixedContentWidth ?? 0)) + horizontalPadding * 2, dpr)
    onAllottedPrimarySizeChanged: layoutShrunk = allottedPrimarySize > 0 && allottedPrimarySize < naturalPrimarySize
    onNaturalPrimarySizeChanged: {
        if (allottedPrimarySize <= 0 || naturalPrimarySize <= allottedPrimarySize)
            layoutShrunk = false;
    }
    readonly property bool lyricsEnabled: SettingsData.widgetOption("music", widgetData, "mediaShowLyrics") && LyricsService.allowed
    readonly property bool coverArtEnabled: SettingsData.widgetOption("music", widgetData, "mediaShowCoverArt")
    readonly property string coverArtUrl: coverArtEnabled && activePlayer && TrackArtService.artReadyFor(activePlayer) ? TrackArtService.resolvedArtUrl : ""
    readonly property bool hasCoverArt: coverArtUrl !== ""
    readonly property bool visualizerEnabled: CavaService.cavaAvailable && SettingsData.audioVisualizerEnabled
    // With the visualizer the cover slot stays reserved while art loads, so skipping tracks never resizes the pill.
    readonly property bool showCoverSlot: hasCoverArt || (coverArtEnabled && visualizerEnabled && playerAvailable)
    readonly property bool showIconSlot: visualizerEnabled || !hasCoverArt
    readonly property real badgeSize: BarMetrics.mediaControlSize * contentScale
    readonly property real badgeExtent: (showCoverSlot ? badgeSize + Theme.spacingXS : 0) + (showIconSlot ? badgeSize + Theme.spacingXS : 0)
    readonly property string trackSummary: [MprisController.stableTitle, MprisController.stableArtist, MprisController.stableAlbum].filter(part => part).join(" • ")
    readonly property bool lyricActive: {
        if (!lyricsEnabled)
            return false;
        const controller = LyricsService.controller;
        if (!controller.enabled || !controller.synced)
            return false;
        const parts = controller.lines[controller.activeIndex]?.parts ?? [];
        return parts.some(part => LyricLayout.hasWords(part.x));
    }
    readonly property bool lyricFitted: lyricActive && adaptiveLyricsWidth
    readonly property int maxTextWidth: {
        const size = SettingsData.widgetOption("music", widgetData, "mediaSize");
        switch (size) {
        case 0:
            return 0;
        case 2:
            return 180 * root.contentScale;
        case 3:
            return 240 * root.contentScale;
        default:
            return 120 * root.contentScale;
        }
    }
    readonly property int currentContentWidth: {
        if (isVerticalOrientation) {
            return contentThickness;
        }
        return 0;
    }
    readonly property int currentContentHeight: {
        if (!isVerticalOrientation) {
            return contentThickness;
        }
        const playButtonHeight = 24 * root.contentScale;
        return badgeExtent + playButtonHeight;
    }

    property real scrollAccumulatorY: 0
    property real touchpadThreshold: 100

    LyricsSubscription {
        active: root.lyricsEnabled && root.playerAvailable
    }

    PillTooltip {
        id: tooltip
        pill: root
        blocked: root.barConfig?.hoverPopouts ?? false
        text: root.lyricActive ? root.trackSummary : ""
    }

    onWheel: function (wheelEvent) {
        const scrollMode = SettingsData.widgetOption("music", widgetData, "audioScrollMode");
        if (scrollMode === "nothing" || WheelInput.isHorizontal(wheelEvent))
            return;
        const deltaY = wheelEvent.angleDelta.y;
        if (deltaY === 0) {
            if (wheelEvent.phase === Qt.ScrollEnd)
                scrollAccumulatorY = 0;
            return;
        }

        const isTouchpad = WheelInput.isTouchpad(wheelEvent);
        if (isTouchpad && wheelEvent.phase === Qt.ScrollBegin)
            scrollAccumulatorY = 0;
        const threshold = isTouchpad ? touchpadThreshold : 120;

        if (scrollMode === "volume") {
            if (!usePlayerVolume)
                return;

            wheelEvent.accepted = true;
            const res = BarScroll.stepAccumulator(scrollAccumulatorY, deltaY, threshold);
            scrollAccumulatorY = res.remainder;
            if (res.units <= 0)
                return;

            const currentVolume = activePlayer.volume * 100;
            const step = (isTouchpad ? 1 : SettingsData.audioWheelScrollAmount) * res.units;
            const newVolume = res.sign > 0 ? Math.min(100, currentVolume + step) : Math.max(0, currentVolume - step);
            activePlayer.volume = newVolume / 100;
        } else if (scrollMode === "song") {
            if (!activePlayer)
                return;

            wheelEvent.accepted = true;
            const res = BarScroll.stepAccumulator(scrollAccumulatorY, deltaY, threshold);
            if (res.units <= 0) {
                scrollAccumulatorY = res.remainder;
                return;
            }

            if (res.sign > 0) {
                MprisController.previousOrRewind();
            } else {
                MprisController.next();
            }
            scrollAccumulatorY = 0;
        }
    }

    component CoverArt: ClippingRectangle {
        width: root.badgeSize
        height: root.badgeSize
        radius: Theme.cornerRadiusXS
        color: root.hasCoverArt ? "transparent" : Theme.chipSurfaceNested
        visible: root.showCoverSlot

        Image {
            anchors.fill: parent
            visible: root.hasCoverArt
            source: root.coverArtUrl
            sourceSize: Qt.size(Math.round(width * root.dpr), Math.round(height * root.dpr))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
    }

    component MediaIcon: Item {
        width: root.badgeSize
        height: root.badgeSize
        visible: root.showIconSlot

        AudioVisualization {
            enabled: root.surfaceLive
            anchors.fill: parent
            visible: root.visualizerEnabled
        }

        DIcon {
            anchors.fill: parent
            name: "music_note"
            size: parent.width
            color: Theme.primary
            visible: !root.visualizerEnabled
        }
    }

    component PlayButton: Item {
        width: Theme.iconSize * root.contentScale
        height: width
        visible: root.playerAvailable

        MediaTransportButton {
            anchors.centerIn: parent
            width: parent.width
            height: parent.height
            buttonSize: parent.width
            iconSize: 14 * root.contentScale
            mediaAction: "play"
            // A browser hover preview autoplays without the user asking, so the pill keeps showing play.
            playing: root._isPlaying
            radius: {
                if (!Theme.shapeMorph)
                    return Theme.cornerRadiusS;
                if (pressed)
                    return Theme.cornerRadiusXS;
                return checked ? Theme.cornerRadiusFull : Theme.cornerRadiusS;
            }
            variant: "filled"
            round: false
        }
    }

    component NavButton: MediaTransportButton {
        width: BarMetrics.mediaControlSize * root.contentScale
        height: width
        buttonSize: width
        iconSize: 12 * root.contentScale
        visible: root.playerAvailable
        iconColor: root.contentColor
    }

    component PlaceholderBadge: Item {
        width: root.badgeSize
        height: root.badgeSize

        DIcon {
            anchors.fill: parent
            name: "music_note"
            size: parent.width
            color: Theme.primary
        }
    }

    component PlaceholderPlayButton: Rectangle {
        width: Theme.iconSize * root.contentScale
        height: width
        radius: Theme.cornerRadiusS
        color: Theme.primary

        DIcon {
            anchors.centerIn: parent
            name: "play_arrow"
            size: 14 * root.contentScale
            color: Theme.onPrimary
        }
    }

    component PlaceholderNavIcon: Item {
        required property string iconName
        width: BarMetrics.mediaControlSize * root.contentScale
        height: width

        DIcon {
            anchors.centerIn: parent
            name: parent.iconName
            size: 12 * root.contentScale
            color: Theme.widgetIconColor
        }
    }

    content: Component {
        Item {
            id: contentRoot
            // Reads layoutShrunk directly: through another binding it can be stale here and loop with textBudget.
            readonly property real measuredNaturalTextWidth: {
                if (!root.playerAvailable || root.maxTextWidth <= 0)
                    return 0;
                if (!root.adaptiveWidthEnabled)
                    return root.maxTextWidth;
                if (root.lyricActive && (!root.adaptiveLyricsWidth || root.layoutShrunk))
                    return root.maxTextWidth;
                const rawWidth = root.lyricActive ? lyricLine.lineWidth : (textContainer.displayText.length > 0 ? mediaText.implicitTextWidth : 0);
                if (!isFinite(rawWidth) || rawWidth <= 0)
                    return 0;
                return Math.min(root.maxTextWidth, Math.ceil(rawWidth));
            }
            // Metadata is briefly empty between tracks; keep the last width so the pill does not collapse and regrow.
            property real heldTextWidth: 0
            onMeasuredNaturalTextWidthChanged: {
                if (measuredNaturalTextWidth > 0)
                    heldTextWidth = measuredNaturalTextWidth;
            }
            readonly property real naturalTextWidth: {
                if (!root.playerAvailable || root.maxTextWidth <= 0)
                    return 0;
                return measuredNaturalTextWidth > 0 ? measuredNaturalTextWidth : Math.min(root.maxTextWidth, heldTextWidth);
            }
            readonly property real fixedContentWidth: root.badgeExtent + 64 * root.contentScale + Theme.spacingXS * 2
            readonly property real textBudget: root.layoutShrunk ? Math.max(0, root.allottedPrimarySize - root.horizontalPadding * 2 - fixedContentWidth - Theme.spacingXS) : Infinity
            readonly property real measuredTextWidth: Math.min(naturalTextWidth, textBudget)
            readonly property real naturalContentWidth: fixedContentWidth + (naturalTextWidth > 0 ? naturalTextWidth + Theme.spacingXS : 0)
            readonly property int horizontalContentWidth: fixedContentWidth + (measuredTextWidth > 0 ? measuredTextWidth + Theme.spacingXS : 0)

            property real animatedWidth: root.editingPlaceholder ? (root.isVerticalOrientation ? verticalPlaceholder.implicitWidth : horizontalPlaceholder.implicitWidth) : (root.playerAvailable ? (root.isVerticalOrientation ? root.currentContentWidth : horizontalContentWidth) : 0)
            // A fractional width flips the centred content a pixel back and forth while the pill resizes.
            implicitWidth: Theme.snap(animatedWidth, root.dpr)
            implicitHeight: root.editingPlaceholder ? (root.isVerticalOrientation ? verticalPlaceholder.implicitHeight : horizontalPlaceholder.implicitHeight) : (root.playerAvailable ? root.currentContentHeight : 0)
            opacity: root.shown ? 1 : 0

            Behavior on opacity {
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveFastEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                }
            }

            Behavior on animatedWidth {
                NumberAnimation {
                    // A spatial curve overshoots, which reads as a bounce when every lyric line resizes the pill.
                    duration: root.lyricFitted ? Theme.expressiveDurations.expressiveSlowEffects : Theme.expressiveDurations.expressiveDefaultSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.lyricFitted ? Theme.expressiveCurves.expressiveSlowEffects : Theme.expressiveCurves.expressiveDefaultSpatial
                }
            }

            Behavior on implicitHeight {
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveDefaultSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                }
            }

            Column {
                id: verticalPlaceholder
                anchors.centerIn: parent
                visible: root.editingPlaceholder && root.isVerticalOrientation
                spacing: Theme.spacingXS

                PlaceholderBadge {
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                PlaceholderPlayButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }

            Row {
                id: horizontalPlaceholder
                anchors.centerIn: parent
                visible: root.editingPlaceholder && !root.isVerticalOrientation
                spacing: Theme.spacingXS

                Row {
                    spacing: Theme.spacingXS
                    anchors.verticalCenter: parent.verticalCenter

                    PlaceholderBadge {
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(placeholderText.implicitWidth, root.maxTextWidth)
                        height: root.widgetThickness
                        visible: root.maxTextWidth > 0
                        clip: true

                        StyledText {
                            id: placeholderText
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            text: I18n.tr("Media player", "Placeholder label for the media player bar widget while editing the bar")
                            color: root.contentColor
                            font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                    }
                }

                Row {
                    spacing: Theme.spacingXS
                    anchors.verticalCenter: parent.verticalCenter

                    PlaceholderNavIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "skip_previous"
                    }

                    PlaceholderPlayButton {
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    PlaceholderNavIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        iconName: "skip_next"
                    }
                }
            }

            Column {
                id: verticalLayout
                visible: root.isVerticalOrientation && !root.editingPlaceholder
                anchors.centerIn: parent
                spacing: Theme.spacingXS

                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: root.badgeSize
                    height: badges.height

                    Column {
                        id: badges
                        spacing: Theme.spacingXS

                        CoverArt {}

                        MediaIcon {}
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: mouse => {
                            root.triggerRipple(this, mouse.x, mouse.y);
                        }
                        onClicked: root.clicked()
                    }
                }

                PlayButton {
                    anchors.horizontalCenter: parent.horizontalCenter

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: mouse => {
                            if (mouse.button === Qt.MiddleButton) {
                                MprisController.previousOrRewind();
                                return;
                            }
                            MprisController.next();
                        }
                    }
                }
            }

            Row {
                id: mediaRow
                visible: !root.isVerticalOrientation && !root.editingPlaceholder
                anchors.centerIn: parent
                spacing: Theme.spacingXS

                Row {
                    id: mediaInfo
                    spacing: Theme.spacingXS
                    anchors.verticalCenter: parent.verticalCenter

                    CoverArt {
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    MediaIcon {
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Rectangle {
                        id: textContainer
                        readonly property string cachedIdentity: activePlayer ? (activePlayer.identity || "") : ""
                        readonly property string lowerIdentity: cachedIdentity.toLowerCase()
                        readonly property bool isWebMedia: lowerIdentity.includes("firefox") || lowerIdentity.includes("chrome") || lowerIdentity.includes("chromium") || lowerIdentity.includes("edge") || lowerIdentity.includes("safari")

                        property string displayText: {
                            if (!activePlayer || !MprisController.stableTitle)
                                return "";
                            const title = MprisController.stableTitle;
                            const subtitle = isWebMedia ? (MprisController.stableArtist || cachedIdentity) : MprisController.stableArtist;
                            return subtitle.length > 0 ? title + " • " + subtitle : title;
                        }

                        anchors.verticalCenter: parent.verticalCenter
                        // Follows the one animated pill width; a second animation here drifts out of step with it.
                        width: Math.max(0, contentRoot.width - contentRoot.fixedContentWidth - Theme.spacingXS)
                        height: root.widgetThickness
                        visible: root.maxTextWidth > 0
                        clip: true
                        color: "transparent"

                        ScrollingText {
                            id: mediaText
                            width: contentRoot.measuredTextWidth
                            height: parent.height
                            visible: !root.lyricActive
                            text: textContainer.displayText
                            color: root.contentColor
                            font.pixelSize: Theme.barTextSize(root.barThickness, root.barConfig?.fontScale, root.barConfig?.maximizeWidgetText)
                            active: root.surfaceLive && root._isPlaying
                            animateTextChange: true
                        }

                        MediaLyricLine {
                            id: lyricLine
                            width: parent.width
                            maxWidth: Math.min(root.maxTextWidth, contentRoot.textBudget)
                            height: parent.height
                            visible: root.lyricActive
                            controller: LyricsService.controller
                            color: root.contentColor
                            font.pixelSize: mediaText.font.pixelSize
                            live: root.surfaceLive
                            playing: root.surfaceLive && root._isPlaying
                            scroll: SettingsData.widgetOption("music", root.widgetData, "mediaScrollLyrics")
                            sweep: SettingsData.widgetOption("music", root.widgetData, "mediaSmoothLyrics")
                        }

                        MouseArea {
                            anchors.fill: parent
                            enabled: root.playerAvailable
                            cursorShape: Qt.PointingHandCursor
                            onPressed: mouse => {
                                root.triggerRipple(this, mouse.x, mouse.y);
                                root.clicked();
                            }
                        }
                    }
                }

                Row {
                    spacing: Theme.spacingXS
                    anchors.verticalCenter: parent.verticalCenter

                    NavButton {
                        mediaAction: "previous"
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    PlayButton {
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    NavButton {
                        mediaAction: "next"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
    }
}
