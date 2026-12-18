pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Mpris
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.DDash
import qs.Modules.DBar.Widgets
import "MediaSources.js" as MediaSources
import "../../../DCommon/Common/FocusNavigation.js" as FocusNavigation
import "../../../DCommon/Common/WheelInput.js" as WheelInput

Item {
    id: root

    required property var player
    property bool showListeningPrefix: true

    readonly property var sources: root.player.mediaSources ?? []
    readonly property bool multiSource: sources.length >= 2
    readonly property int activeIndex: MediaSources.activeSourceIndex(sources, root.player.activeSourceKey ?? "")
    readonly property string activeKey: (activeIndex >= 0 && activeIndex < sources.length) ? (sources[activeIndex]?.key ?? "") : ""
    readonly property bool playerLive: !!root.player.live
    property int segmentRevision: 0
    property bool animationsReady: false
    readonly property bool animationsActive: root.animationsReady && root.playerLive && !Theme.reduceMotion
    readonly property var spatialSpring: Theme.springPreset("defaultSpatial")
    property SourceSegment hoveredSegment: null
    property string suppressedTooltipKey: ""
    property SourceSegment activeTooltipSegment: null

    readonly property Item primaryButton: {
        if (segmentRevision < 0)
            return null;
        if (multiSource)
            return segRepeater.itemAt(activeIndex) ?? segRepeater.itemAt(0) ?? null;
        return showListeningPrefix ? singlePlayerButton : null;
    }
    readonly property var focusTargets: {
        if (segmentRevision < 0)
            return [];
        if (!multiSource)
            return primaryButton ? [primaryButton] : [];
        const items = [];
        for (let i = 0; i < segRepeater.count; i++) {
            const item = segRepeater.itemAt(i);
            if (item && item.visible)
                items.push(item);
        }
        return items;
    }

    implicitHeight: multiSource
        ? (showListeningPrefix ? listeningCaption.implicitHeight + Theme.spacingS + Theme.buttonHeightXS : Theme.buttonHeightXS)
        : Theme.buttonHeightXS

    onPlayerLiveChanged: {
        if (!playerLive)
            clearHoverState();
    }

    onMultiSourceChanged: {
        if (!multiSource) {
            animationsReady = false;
            clearHoverState();
            return;
        }
        Qt.callLater(() => {
            if (root.multiSource)
                root.animationsReady = true;
        });
    }

    onActiveIndexChanged: {
        if (multiSource)
            Qt.callLater(railFlick.scrollToActive);
    }

    Component.onCompleted: {
        if (multiSource) {
            Qt.callLater(() => {
                if (root.multiSource)
                    root.animationsReady = true;
            });
        }
    }

    function sourceStatusText(entry, isActiveCenter) {
        if (!entry)
            return "";
        const isMpris = entry.kind === "mpris" && !!entry.player;
        const isPlaying = isMpris && entry.player.playbackState === MprisPlaybackState.Playing;
        const isSilent = !isMpris && (!entry.stream || AudioService.isSilent(entry.stream));
        const stateLabel = isMpris
            ? (isPlaying ? I18n.tr("Playing", "Audio output currently playing media") : I18n.tr("Paused"))
            : (isSilent ? I18n.tr("Muted") : I18n.tr("Active", "Unmuted audio stream status"));
        const base = entry.tooltip || entry.chipLabel || "";
        return isActiveCenter
            ? [base, stateLabel, I18n.tr("Players", "Media player selection")].filter(Boolean).join(" · ")
            : [base, stateLabel].filter(Boolean).join(" · ");
    }

    function centerStatusIcon(entry) {
        if (!entry)
            return "music_note";
        const isMpris = entry.kind === "mpris" && !!entry.player;
        if (isMpris)
            return entry.player.playbackState === MprisPlaybackState.Playing ? "graphic_eq" : "pause";
        return (!entry.stream || AudioService.isSilent(entry.stream)) ? "volume_off" : "volume_up";
    }

    function dismissStripTooltip() {
        tooltipDwellTimer.stop();
        root.activeTooltipSegment = null;
        stripTooltip.dismiss();
        stripTooltip.target = null;
    }

    function clearHoverState() {
        root.hoveredSegment = null;
        root.suppressedTooltipKey = "";
        dismissStripTooltip();
    }

    function presentSegmentTooltip(seg) {
        if (!seg || !seg.visible || !root.multiSource || !root.playerLive)
            return;
        const tip = seg.hoverTooltipText;
        if (tip === "" || (seg.sourceKey !== "" && seg.sourceKey === root.suppressedTooltipKey))
            return;
        root.activeTooltipSegment = seg;
        stripTooltip.target = seg;
        stripTooltip.text = tip;
        stripTooltip.present(0);
    }

    function realignStripTooltip() {
        if (scrollSpring.running || railFlick.moving)
            return;
        const seg = root.activeTooltipSegment;
        if (!seg || (!seg.visualFocus && root.hoveredSegment !== seg))
            return;
        presentSegmentTooltip(seg);
    }

    function handleSegmentHover(seg) {
        const key = seg.sourceKey;
        if (seg.hovered) {
            if (root.suppressedTooltipKey !== "" && root.suppressedTooltipKey !== key)
                root.suppressedTooltipKey = "";
            root.hoveredSegment = seg;
            if (root.activeTooltipSegment !== seg) {
                root.activeTooltipSegment = null;
                stripTooltip.dismiss();
            }
            if (!root.multiSource || !root.playerLive || seg.hoverTooltipText === "" || (key !== "" && key === root.suppressedTooltipKey)) {
                tooltipDwellTimer.stop();
                return;
            }
            tooltipDwellTimer.restart();
            return;
        }
        if (root.hoveredSegment === seg) {
            root.hoveredSegment = null;
            if (root.suppressedTooltipKey === key)
                root.suppressedTooltipKey = "";
            dismissStripTooltip();
        }
    }

    function suppressSegmentTooltip(key) {
        root.suppressedTooltipKey = key ?? "";
        dismissStripTooltip();
    }

    function handleSegmentFocus(seg) {
        const key = seg.sourceKey;
        if (seg.visualFocus) {
            if (root.suppressedTooltipKey !== "" && root.suppressedTooltipKey !== key)
                root.suppressedTooltipKey = "";
            if (root.multiSource && root.playerLive) {
                railFlick.scrollToSegment(seg);
                if (seg.hoverTooltipText !== "" && (key === "" || key !== root.suppressedTooltipKey)) {
                    tooltipDwellTimer.stop();
                    root.activeTooltipSegment = seg;
                    if (scrollSpring.running || railFlick.moving)
                        stripTooltip.dismiss();
                    else
                        presentSegmentTooltip(seg);
                }
            }
            return;
        }
        if (root.suppressedTooltipKey === key && root.hoveredSegment !== seg)
            root.suppressedTooltipKey = "";
        if (root.activeTooltipSegment === seg && root.hoveredSegment !== seg)
            dismissStripTooltip();
    }

    function handleSegmentTooltipTextChanged(seg) {
        const tip = seg.hoverTooltipText;
        if (root.hoveredSegment === seg && tip === "")
            tooltipDwellTimer.stop();
        if (root.activeTooltipSegment !== seg || !stripTooltip.shown)
            return;
        if (tip === "" || (seg.sourceKey !== "" && seg.sourceKey === root.suppressedTooltipKey)) {
            dismissStripTooltip();
            return;
        }
        stripTooltip.text = tip;
    }

    function handleSegmentDestroyed(seg) {
        if (root.suppressedTooltipKey !== "" && root.suppressedTooltipKey === seg.sourceKey)
            root.suppressedTooltipKey = "";
        if (root.hoveredSegment === seg) {
            tooltipDwellTimer.stop();
            root.hoveredSegment = null;
        }
        if (root.activeTooltipSegment === seg)
            dismissStripTooltip();
    }

    Timer {
        id: tooltipDwellTimer

        interval: Theme.tooltipDelay
        repeat: false
        onTriggered: root.presentSegmentTooltip(root.hoveredSegment)
    }

    DTooltipHost {
        id: stripTooltip
        side: "top"
        enabled: root.multiSource && root.playerLive
    }

    Row {
        id: singleRow
        anchors.centerIn: root.showListeningPrefix ? parent : undefined
        anchors.left: root.showListeningPrefix ? undefined : parent.left
        anchors.right: root.showListeningPrefix ? undefined : parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacingM
        visible: !root.multiSource

        StyledText {
            id: sourceLabel
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, root.width / 2)
            visible: root.showListeningPrefix
            text: I18n.tr("Listening from", "Label before the active media player")
            color: Theme.onSurfaceVariant
            font.pixelSize: Theme.fontSizeMedium
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }

        DButton {
            id: singlePlayerButton

            readonly property string panelId: "players"

            visible: root.showListeningPrefix
            focusRingColor: root.player.focusRing
            anchors.verticalCenter: parent.verticalCenter
            maximumWidth: Math.max(0, root.width - sourceLabel.width - parent.spacing)
            buttonHeight: Theme.buttonHeightXS
            horizontalPadding: Theme.spacingL
            text: root.player.presentation?.identity ?? ""
            backgroundColor: root.player.accentSecondaryContainer
            textColor: root.player.onAccentSecondaryContainer
            tooltipText: I18n.tr("Players", "Media player selection")
            tooltipSide: "top"
            Accessible.name: tooltipText + ": " + text
            onClicked: root.player.togglePanel(panelId, singlePlayerButton)
        }

        StyledText {
            visible: !root.showListeningPrefix
            width: parent.width
            anchors.verticalCenter: parent.verticalCenter
            text: root.player.presentation?.identity ?? ""
            color: Theme.onSurfaceVariant
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }
    }

    Item {
        id: multiRoot
        anchors.fill: parent
        visible: root.multiSource

        WheelHandler {
            property real wheelRemainder: 0

            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            enabled: root.multiSource
            onWheel: event => {
                const touchpad = WheelInput.isTouchpad(event);
                const point = touchpad ? event.pixelDelta : event.angleDelta;
                const raw = WheelInput.dominantDelta(point);
                if (raw === 0)
                    return;
                const horizontalAxis = Math.abs(point.x) > Math.abs(point.y);
                const delta = -raw * (horizontalAxis && I18n.isRtl ? -1 : 1);
                if (wheelRemainder !== 0 && Math.sign(delta) !== Math.sign(wheelRemainder))
                    wheelRemainder = 0;
                const threshold = touchpad ? Theme.buttonHeightM : DashMetrics.wheelNotch;
                wheelRemainder += delta;
                event.accepted = true;
                if (Math.abs(wheelRemainder) < threshold)
                    return;
                const dir = wheelRemainder > 0 ? 1 : -1;
                wheelRemainder = 0;
                const next = MediaSources.stepLinearIndex(root.sources.length, root.activeIndex, dir);
                if (next >= 0 && next !== root.activeIndex) {
                    root.dismissStripTooltip();
                    root.player.activateSource(root.sources[next]);
                }
            }
        }

        StyledText {
            id: listeningCaption
            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.showListeningPrefix
            text: I18n.tr("Listening from", "Label before the active media player")
            color: Theme.onSurfaceVariant
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            wrapMode: Text.NoWrap
            elide: Text.ElideRight
        }

        DFlickable {
            id: railFlick

            readonly property real focusBleed: Theme.focusRingOffset + Theme.focusRingWidth
            readonly property real viewportWidth: Math.max(0, width - focusBleed * 2)

            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: false
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: -focusBleed
            anchors.rightMargin: -focusBleed
            anchors.bottomMargin: -focusBleed
            height: Theme.buttonHeightXS + focusBleed * 2
            horizontal: true
            showScrollBar: false
            fadeEdges: false
            wheelEnabled: false
            clip: segmentRow.width > viewportWidth
            contentWidth: Math.max(width, segmentRow.width + focusBleed * 2)
            contentHeight: height
            interactive: segmentRow.width > viewportWidth
            property int pendingScrollIndex: -1

            function scrollToSegment(targetSeg) {
                if (!targetSeg)
                    return;
                for (let i = 0; i < segRepeater.count; i++) {
                    if (segRepeater.itemAt(i) === targetSeg) {
                        scrollToIndex(i);
                        return;
                    }
                }
            }

            function scrollToIndex(targetIdx) {
                let settledContentWidth = 0;
                let targetXPos = 0;
                let targetW = 0;
                for (let i = 0; i < segRepeater.count; i++) {
                    const item = segRepeater.itemAt(i) as SourceSegment;
                    const w = item?.targetWidth ?? 0;
                    if (i === targetIdx) {
                        targetXPos = settledContentWidth;
                        targetW = w;
                    }
                    settledContentWidth += w;
                    if (i + 1 < segRepeater.count)
                        settledContentWidth += segmentRow.spacing;
                }
                if (settledContentWidth <= viewportWidth) {
                    pendingScrollIndex = -1;
                    scrollSpring.snapTo(0);
                    contentX = 0;
                    return;
                }
                if (moving) {
                    pendingScrollIndex = targetIdx;
                    return;
                }
                if (targetIdx < 0 || targetW <= 0)
                    return;
                pendingScrollIndex = -1;
                const visualX = I18n.isRtl ? settledContentWidth - targetXPos - targetW : targetXPos;
                const targetScrollX = visualX + targetW / 2 - viewportWidth / 2;
                const clampedX = Math.max(0, Math.min(settledContentWidth - viewportWidth, Math.round(targetScrollX)));
                if (Math.abs(contentX - clampedX) < 0.5) {
                    scrollSpring.snapTo(clampedX);
                    contentX = clampedX;
                    return;
                }
                if (root.animationsActive) {
                    if (!scrollSpring.running)
                        scrollSpring.snapTo(contentX);
                    scrollSpring.retarget(clampedX);
                } else {
                    scrollSpring.snapTo(clampedX);
                    contentX = clampedX;
                }
            }

            function scrollToActive() {
                scrollToIndex(root.activeIndex);
            }

            onMovingChanged: {
                if (moving) {
                    scrollSpring.snapTo(contentX);
                    return;
                }
                if (pendingScrollIndex >= 0) {
                    const idx = pendingScrollIndex;
                    pendingScrollIndex = -1;
                    scrollToIndex(idx);
                    return;
                }
                root.realignStripTooltip();
            }
            onWidthChanged: Qt.callLater(scrollToActive)
            onContentWidthChanged: {
                if (segmentRow.width <= viewportWidth) {
                    scrollSpring.snapTo(0);
                    contentX = 0;
                } else if (!scrollSpring.running && !moving) {
                    const clamped = Math.min(contentX, Math.max(0, contentWidth - width));
                    scrollSpring.snapTo(clamped);
                    contentX = clamped;
                }
            }

            SpringMotion {
                id: scrollSpring
                enabled: root.animationsActive
                stiffness: root.spatialSpring.stiffness
                damping: root.spatialSpring.damping
                positionEpsilon: 0.5
                velocityEpsilon: 0.5
                onValueChanged: {
                    if (running && !railFlick.moving)
                        railFlick.contentX = Math.max(0, Math.min(Math.max(0, railFlick.contentWidth - railFlick.width), Math.round(value)));
                }
                onRunningChanged: {
                    if (!running)
                        root.realignStripTooltip();
                }
                Component.onCompleted: snapTo(railFlick.contentX)
            }

            Row {
                id: segmentRow

                x: railFlick.focusBleed + Math.max(0, Math.round((railFlick.viewportWidth - width) / 2))
                y: railFlick.focusBleed
                height: Theme.buttonHeightXS
                layoutDirection: I18n.isRtl ? Qt.RightToLeft : Qt.LeftToRight
                spacing: Theme.pillControls ? Theme.groupedListGap : Theme.spacingXS
                Keys.onPressed: event => event.accepted = FocusNavigation.handleHorizontalKey(event, root.focusTargets, I18n.isRtl)

                Repeater {
                    id: segRepeater

                    model: root.sources.length
                    onItemAdded: root.segmentRevision++
                    onItemRemoved: root.segmentRevision++

                    delegate: SourceSegment {
                        segmentCount: segRepeater.count
                        railWidth: railFlick.viewportWidth
                        segmentHeight: segmentRow.height
                    }
                }
            }
        }
    }

    component SourceSegment: DButtonGroupSegment {
        id: seg

        required property int index
        required property int segmentCount
        required property real railWidth
        required property real segmentHeight

        LayoutMirroring.enabled: I18n.isRtl
        LayoutMirroring.childrenInherit: true

        readonly property string panelId: "players"
        readonly property var sourceEntry: root.sources[index] ?? null
        readonly property bool isSelected: !!sourceEntry && sourceEntry.key === root.activeKey
        readonly property bool isMpris: sourceEntry?.kind === "mpris" && !!sourceEntry?.player
        readonly property bool isPlaying: isMpris && sourceEntry.player.playbackState === MprisPlaybackState.Playing
        readonly property bool isMuted: !isMpris && (!sourceEntry?.stream || AudioService.isSilent(sourceEntry.stream))
        readonly property bool isLive: isMpris ? isPlaying : !isMuted
        readonly property string labelText: sourceEntry?.chipLabel ?? root.player.presentation?.identity ?? ""
        readonly property real maxActiveWidth: Math.max(Theme.buttonHeightM * 2, Math.round(railWidth * DashMetrics.mediaSourceActiveWidthRatio))
        readonly property real padH: isSelected ? Theme.spacingM : (segmentCount >= 4 ? Theme.spacingS : Theme.spacingS + Theme.spacingXXS)
        readonly property real compactContentWidth: Theme.iconSizeSmall + Theme.spacingXXS + (Theme.iconSizeSmall - Theme.spacingXXS)
        readonly property real maxLabelWidth: Math.max(Theme.buttonHeightXS, maxActiveWidth - padH * 2 - compactContentWidth - (Theme.spacingXS - Theme.spacingXXS) - Theme.spacingXS * 2 - Theme.iconSizeSmall)
        readonly property real revealedLabelWidth: Math.min(Math.ceil(labelMetrics.advanceWidth), maxLabelWidth)
        readonly property real extraSelectedWidth: (Theme.spacingXS - Theme.spacingXXS) + revealedLabelWidth + Theme.spacingXS * 2 + Theme.iconSizeSmall
        readonly property string sourceKey: sourceEntry?.key ?? ""
        readonly property string hoverTooltipText: root.sourceStatusText(sourceEntry, isSelected)
        readonly property real minSegmentWidth: Math.round(compactContentWidth + padH * 2)
        readonly property real targetWidth: Math.round(compactContentWidth + (isSelected ? extraSelectedWidth : 0) + padH * 2)

        property real labelReveal: isSelected ? 1 : 0

        onTargetWidthChanged: widthSpring.retarget(targetWidth)

        SpringMotion {
            id: widthSpring
            enabled: root.animationsActive
            stiffness: root.spatialSpring.stiffness
            damping: root.spatialSpring.damping
            positionEpsilon: 0.5
            velocityEpsilon: 0.5
            onRunningChanged: {
                if (!running && root.activeTooltipSegment === seg)
                    root.realignStripTooltip();
            }
            Component.onCompleted: snapTo(seg.targetWidth)
        }

        Behavior on labelReveal {
            enabled: root.animationsActive
            DCommon.DAnim {
                duration: Theme.expressiveDurations.expressiveEffects
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }

        StyledTextMetrics {
            id: labelMetrics
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Theme.fontWeightMedium
            text: seg.labelText
        }

        checkable: false
        checked: seg.isSelected
        first: seg.index === 0
        last: seg.index === segmentCount - 1
        height: segmentHeight
        width: Math.max(minSegmentWidth, Math.round(widthSpring.value))
        animateShape: root.animationsActive
        animateColor: root.animationsActive
        selectedColor: root.player.accentContainer
        selectedContentColor: root.player.onAccentContainer
        unselectedColor: root.player.accentSecondaryContainer
        unselectedContentColor: root.player.onAccentSecondaryContainer
        focusRingColor: root.player.focusRing
        tooltipText: ""
        Accessible.role: Accessible.RadioButton
        Accessible.name: seg.hoverTooltipText
        onHoveredChanged: root.handleSegmentHover(seg)
        onVisualFocusChanged: root.handleSegmentFocus(seg)
        onHoverTooltipTextChanged: root.handleSegmentTooltipTextChanged(seg)
        onPressedChanged: {
            if (seg.pressed)
                root.suppressSegmentTooltip(seg.sourceKey);
        }
        onClicked: {
            root.suppressSegmentTooltip(seg.sourceKey);
            if (seg.isSelected)
                root.player.togglePanel(panelId, seg);
            else if (seg.sourceEntry && (seg.isMpris || !!seg.sourceEntry.stream))
                root.player.activateSource(seg.sourceEntry);
        }
        Component.onDestruction: root.handleSegmentDestroyed(seg)

        Item {
            anchors.centerIn: parent
            clip: true
            implicitWidth: Math.min(Math.max(0, seg.width - seg.padH * 2), Math.round(seg.compactContentWidth + seg.extraSelectedWidth * seg.labelReveal))
            implicitHeight: segRow.implicitHeight

            Row {
                id: segRow

                anchors.left: parent.left
                spacing: 0
                opacity: (seg.isSelected || seg.isLive) ? 1 : DashMetrics.mutedAlpha

                Behavior on opacity {
                    enabled: root.animationsActive
                    DCommon.DAnim {
                        duration: Theme.expressiveDurations.expressiveEffects
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }

                AppIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    appId: seg.sourceEntry?.appId ?? ""
                    iconSize: Theme.iconSizeSmall
                    fallbackIconName: seg.isMpris ? "music_note" : "volume_up"
                    fallbackIconColor: seg.contentColor

                    Behavior on fallbackIconColor {
                        enabled: root.animationsActive
                        DCommon.DColorAnim {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }

                Item {
                    width: Math.round(Theme.spacingXXS + (Theme.spacingXS - Theme.spacingXXS) * seg.labelReveal)
                    height: 1
                }

                Item {
                    id: segLabelSlot

                    anchors.verticalCenter: parent.verticalCenter
                    visible: seg.isSelected || seg.labelReveal > 0
                    width: Math.round(seg.revealedLabelWidth * seg.labelReveal)
                    height: segLabel.implicitHeight
                    clip: true

                    StyledText {
                        id: segLabel

                        anchors.verticalCenter: parent.verticalCenter
                        width: seg.revealedLabelWidth
                        text: seg.labelText
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Theme.fontWeightMedium
                        wrapMode: Text.NoWrap
                        elide: Text.ElideRight
                        opacity: seg.labelReveal
                        color: seg.contentColor

                        Behavior on color {
                            enabled: root.animationsActive
                            DCommon.DColorAnim {
                                duration: Theme.expressiveDurations.expressiveEffects
                                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                            }
                        }
                    }
                }

                Item {
                    visible: segLabelSlot.visible
                    width: Math.round(Theme.spacingXS * seg.labelReveal)
                    height: 1
                }

                AudioVisualization {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.iconSizeSmall - Theme.spacingXXS
                    height: width
                    maxBarHeight: Math.max(3, height - 2)
                    isPlaying: seg.isPlaying && root.playerLive && !Theme.reduceMotion
                    idleIconName: root.centerStatusIcon(seg.sourceEntry)
                    barColor: seg.isSelected ? seg.contentColor : (seg.isLive ? root.player.accent : seg.contentColor)

                    Behavior on barColor {
                        enabled: root.animationsActive
                        DCommon.DColorAnim {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }
                }

                Item {
                    visible: chevronSlot.visible
                    width: Math.round(Theme.spacingXS * seg.labelReveal)
                    height: 1
                }

                Item {
                    id: chevronSlot

                    anchors.verticalCenter: parent.verticalCenter
                    visible: seg.isSelected || seg.labelReveal > 0
                    width: Math.round(Theme.iconSizeSmall * seg.labelReveal)
                    height: Theme.iconSizeSmall
                    clip: true

                    DIcon {
                        anchors.centerIn: parent
                        name: "expand_more"
                        size: Theme.iconSizeSmall
                        opacity: seg.labelReveal
                        color: seg.contentColor

                        Behavior on color {
                            enabled: root.animationsActive
                            DCommon.DColorAnim {
                                duration: Theme.expressiveDurations.expressiveEffects
                                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                            }
                        }
                    }
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: seg.isMpris ? !!seg.sourceEntry?.player : !!seg.sourceEntry?.stream?.audio
            acceptedButtons: Qt.MiddleButton | Qt.RightButton
            cursorShape: Qt.PointingHandCursor
            onPressed: root.suppressSegmentTooltip(seg.sourceKey)
            onClicked: {
                root.suppressSegmentTooltip(seg.sourceKey);
                root.player.toggleSourcePlayback(seg.sourceEntry);
            }
        }
    }

}
