pragma ComponentBehavior: Bound

import QtQuick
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

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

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
    property int windowStart: 0

    readonly property real segmentSpacing: Theme.pillControls ? Theme.groupedListGap : Theme.spacingXS
    readonly property real compactContentWidth: Theme.iconSizeSmall + Theme.spacingXXS + (Theme.iconSizeSmall - Theme.spacingXXS)
    readonly property real unselectedPadH: sources.length >= 4 ? Theme.spacingS : Theme.spacingS + Theme.spacingXXS
    readonly property real fullSegmentWidth: Math.round(compactContentWidth + unselectedPadH * 2)
    readonly property real minActiveSegmentWidth: Theme.buttonHeightM * 2
    readonly property real maxActiveSegmentWidth: Math.max(minActiveSegmentWidth, Math.round(width * DashMetrics.mediaSourceActiveWidthRatio))
    readonly property real singlePeekWidth: Theme.iconSizeSmall + (Theme.spacingXS + Theme.spacingXXS) * 2
    readonly property real twoPeekWidth: singlePeekWidth + DashMetrics.mediaSourceStackStep + Theme.outlineWidth * 2
    readonly property real threePeekWidth: twoPeekWidth + DashMetrics.mediaSourceStackStep
    readonly property var stripMetrics: ({
        gap: segmentSpacing,
        fullWidth: fullSegmentWidth,
        minActiveWidth: minActiveSegmentWidth,
        maxActiveWidth: maxActiveSegmentWidth,
        singlePeekWidth: singlePeekWidth,
        twoPeekWidth: twoPeekWidth,
        threePeekWidth: threePeekWidth,
        maxStackIcons: DashMetrics.mediaSourceMaxStackIcons
    })
    readonly property var stripLayout: MediaSources.layoutSourceStrip(sources.length, activeIndex, width, stripMetrics, windowStart)

    readonly property int visualFirstIndex: {
        if (segmentRevision < 0 || !multiSource)
            return -1;
        for (let i = 0; i < segRepeater.count; i++) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot && slot.rawSegWidth > 0)
                return i;
        }
        return -1;
    }
    readonly property int visualLastIndex: {
        if (segmentRevision < 0 || !multiSource)
            return -1;
        for (let i = segRepeater.count - 1; i >= 0; i--) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot && slot.rawSegWidth > 0)
                return i;
        }
        return -1;
    }
    readonly property real rawTotalWidth: {
        if (segmentRevision < 0 || !multiSource)
            return 0;
        let sum = 0;
        for (let i = 0; i < segRepeater.count; i++) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot)
                sum += slot.rawSlotWidth;
        }
        return sum;
    }
    readonly property real budgetScale: (width > 0 && rawTotalWidth > width) ? (width / rawTotalWidth) : 1
    readonly property bool anySpringRunning: {
        if (segmentRevision < 0 || !multiSource)
            return false;
        for (let i = 0; i < segRepeater.count; i++) {
            const slot = segRepeater.itemAt(i) as SegmentSlot;
            if (slot && slot.springRunning)
                return true;
        }
        return false;
    }

    readonly property Item primaryButton: {
        if (segmentRevision < 0)
            return null;
        if (multiSource)
            return segmentAt(activeIndex) ?? segmentAt(stripLayout.start) ?? segmentAt(0);
        return showListeningPrefix ? singlePlayerButton : null;
    }
    readonly property var focusTargets: {
        if (segmentRevision < 0)
            return [];
        if (!multiSource)
            return primaryButton ? [primaryButton] : [];
        const items = [];
        for (let i = 0; i < segRepeater.count; i++) {
            const seg = segmentAt(i);
            if (seg && seg.visible && seg.enabled)
                items.push(seg);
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
        syncWindowStart();
        if (!multiSource) {
            animationsReady = false;
            clearHoverState();
            return;
        }
        scheduleAnimationsReady();
    }

    onSourcesChanged: syncWindowStart()
    onActiveIndexChanged: syncWindowStart()
    onWidthChanged: {
        syncWindowStart();
        scheduleAnimationsReady();
    }
    onSegmentSpacingChanged: syncWindowStart()

    onAnySpringRunningChanged: {
        if (anySpringRunning)
            stripTooltip.dismiss();
        else
            realignStripTooltip();
    }

    Component.onCompleted: {
        syncWindowStart();
        scheduleAnimationsReady();
    }

    function scheduleAnimationsReady() {
        if (animationsReady || !multiSource || width <= 0)
            return;
        Qt.callLater(() => {
            if (root.multiSource && root.width > 0)
                root.animationsReady = true;
        });
    }

    function segmentAt(idx) {
        if (segmentRevision < 0 || idx < 0 || idx >= segRepeater.count)
            return null;
        const slot = segRepeater.itemAt(idx) as SegmentSlot;
        return slot?.segment ?? null;
    }

    function syncWindowStart() {
        if (!multiSource) {
            if (windowStart !== 0)
                windowStart = 0;
            return;
        }
        if (width <= 0)
            return;
        const next = MediaSources.layoutSourceStrip(sources.length, activeIndex, width, stripMetrics, windowStart).start;
        if (next !== windowStart)
            windowStart = next;
    }

    function isSourceEntryLive(entry) {
        if (!entry)
            return false;
        if (entry.kind === "mpris" && !!entry.player)
            return entry.player.playbackState === MprisPlaybackState.Playing;
        return !!entry.stream && !AudioService.isSilent(entry.stream);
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
            return entry.player.playbackState === MprisPlaybackState.Playing ? "graphic_eq" : "play_arrow";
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
        if (!seg || !seg.visible || !seg.enabled || !root.multiSource || !root.playerLive)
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
        if (root.anySpringRunning)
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
            if (root.multiSource && root.playerLive && seg.hoverTooltipText !== "" && (key === "" || key !== root.suppressedTooltipKey)) {
                tooltipDwellTimer.stop();
                root.activeTooltipSegment = seg;
                if (root.anySpringRunning)
                    stripTooltip.dismiss();
                else
                    presentSegmentTooltip(seg);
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

    function handleStripHorizontalKey(event) {
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;
        if (event.key !== Qt.Key_Left && event.key !== Qt.Key_Right)
            return false;
        const backwards = (event.key === Qt.Key_Left) !== I18n.isRtl;
        const startIdx = root.stripLayout.start;
        const endIdx = root.stripLayout.end;
        const startSeg = root.segmentAt(startIdx);
        const endSeg = root.segmentAt(endIdx);
        if (backwards && startIdx > 0 && startSeg && FocusNavigation.containsFocus(startSeg)) {
            const targetIdx = startIdx === root.activeIndex ? startIdx - 1 : startIdx;
            const entry = root.sources[targetIdx];
            if (entry) {
                root.dismissStripTooltip();
                root.player.activateSource(entry);
                Qt.callLater(() => FocusNavigation.focusItem(root.segmentAt(targetIdx), true));
            }
            return true;
        }
        if (!backwards && endIdx >= 0 && endIdx < root.sources.length - 1 && endSeg && FocusNavigation.containsFocus(endSeg)) {
            const targetIdx = endIdx === root.activeIndex ? endIdx + 1 : endIdx;
            const entry = root.sources[targetIdx];
            if (entry) {
                root.dismissStripTooltip();
                root.player.activateSource(entry);
                Qt.callLater(() => FocusNavigation.focusItem(root.segmentAt(targetIdx), false));
            }
            return true;
        }
        return FocusNavigation.handleHorizontalKey(event, root.focusTargets, I18n.isRtl);
    }

    Timer {
        id: tooltipDwellTimer

        interval: Theme.tooltipDelay
        repeat: false
        onTriggered: {
            if (!root.anySpringRunning)
                root.presentSegmentTooltip(root.hoveredSegment);
        }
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

        Row {
            id: segmentRow

            anchors.bottom: parent.bottom
            anchors.horizontalCenter: root.showListeningPrefix ? parent.horizontalCenter : undefined
            anchors.left: root.showListeningPrefix ? undefined : parent.left
            height: Theme.buttonHeightXS
            spacing: 0
            clip: false
            Keys.onPressed: event => event.accepted = root.handleStripHorizontalKey(event)

            Repeater {
                id: segRepeater

                model: root.sources.length
                onItemAdded: root.segmentRevision++
                onItemRemoved: root.segmentRevision++

                delegate: SegmentSlot {
                    segmentCount: segRepeater.count
                    segmentHeight: segmentRow.height
                }
            }
        }
    }

    component SegmentSlot: Item {
        id: slot

        required property int index
        required property int segmentCount
        required property real segmentHeight

        readonly property SourceSegment segment: seg
        readonly property real rawSegWidth: seg.rawWidth
        readonly property bool hasTrailingGap: slot.index >= root.visualFirstIndex && slot.index < root.visualLastIndex && rawSegWidth > 0
        readonly property real rawGap: hasTrailingGap
            ? Math.round(root.segmentSpacing * Math.min(1, rawSegWidth / Math.max(1, root.singlePeekWidth)))
            : 0
        readonly property real rawSlotWidth: rawSegWidth + rawGap
        readonly property real scaledGap: Math.min(width, Math.floor(rawGap * root.budgetScale))
        readonly property bool springRunning: seg.springRunning

        width: Math.floor(rawSlotWidth * root.budgetScale)
        height: segmentHeight
        visible: seg.targetWidth > 0 || width > 0

        SourceSegment {
            id: seg

            index: slot.index
            segmentCount: slot.segmentCount
            segmentHeight: slot.segmentHeight
            renderedWidth: Math.max(0, slot.width - slot.scaledGap)
        }
    }

    component EdgeIconStack: Item {
        id: stackRoot

        required property var entries
        required property color ringColor
        required property color contentColor
        required property color dotColor
        required property bool showLiveDot

        readonly property real ringSize: Theme.iconSizeSmall + Theme.outlineWidth * 2
        readonly property real dotSize: Theme.spacingXS + Theme.spacingXXS

        implicitWidth: stackRow.implicitWidth
        implicitHeight: ringSize

        Row {
            id: stackRow

            anchors.centerIn: parent
            spacing: -DashMetrics.mediaSourceStackStep

            Repeater {
                model: stackRoot.entries

                delegate: Item {
                    id: stackEntry

                    required property var modelData

                    readonly property int depth: stackEntry.modelData.depth ?? 0

                    width: stackRoot.ringSize
                    height: stackRoot.ringSize
                    z: DashMetrics.mediaSourceMaxStackIcons - depth
                    scale: Math.max(0, 1 - depth * DashMetrics.mediaSourceStackScaleStep)
                    opacity: Math.max(0, 1 - depth * (1 - DashMetrics.mutedAlpha) / 2)

                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: stackRoot.ringColor
                        border.width: Theme.outlineWidth
                        border.color: stackRoot.ringColor

                        AppIcon {
                            anchors.centerIn: parent
                            appId: stackEntry.modelData.appId ?? ""
                            iconSize: Theme.iconSizeSmall
                            fallbackIconName: stackEntry.modelData.isMpris ? "music_note" : "volume_up"
                            fallbackIconColor: stackRoot.contentColor
                        }
                    }
                }
            }
        }

        Rectangle {
            visible: stackRoot.showLiveDot
            width: stackRoot.dotSize
            height: stackRoot.dotSize
            radius: width / 2
            anchors.right: stackRow.right
            anchors.bottom: stackRow.bottom
            color: stackRoot.dotColor
            border.width: Theme.outlineWidth
            border.color: stackRoot.ringColor
            z: DashMetrics.mediaSourceMaxStackIcons + 1
        }
    }

    component SourceSegment: DButtonGroupSegment {
        id: seg

        required property int index
        required property int segmentCount
        required property real segmentHeight
        required property real renderedWidth

        readonly property string panelId: "players"
        readonly property var sourceEntry: root.sources[index] ?? null
        readonly property var slotInfo: root.stripLayout.slots[index] ?? null
        readonly property string tier: slotInfo?.tier ?? "hidden"
        readonly property bool isPeek: tier === "peek"
        readonly property bool isHidden: tier === "hidden"
        readonly property bool isSelected: tier === "active" || (!!sourceEntry && sourceEntry.key === root.activeKey && !isHidden && !isPeek)
        readonly property bool isMpris: sourceEntry?.kind === "mpris" && !!sourceEntry?.player
        readonly property bool isPlaying: isMpris && sourceEntry.player.playbackState === MprisPlaybackState.Playing
        readonly property bool isMuted: !isMpris && (!sourceEntry?.stream || AudioService.isSilent(sourceEntry.stream))
        readonly property bool isLive: isMpris ? isPlaying : !isMuted
        readonly property bool sheetOpen: root.player.panel === panelId
        readonly property string labelText: sourceEntry?.chipLabel ?? root.player.presentation?.identity ?? ""
        readonly property real activeWidthCap: slotInfo?.targetWidth ?? root.maxActiveSegmentWidth
        readonly property real padH: isSelected
            ? Theme.spacingM
            : (isPeek ? Theme.spacingXS + Theme.spacingXXS : (segmentCount >= 4 ? Theme.spacingS : Theme.spacingS + Theme.spacingXXS))
        readonly property real compactContentWidth: root.compactContentWidth
        readonly property real maxLabelWidth: Math.max(
            0,
            activeWidthCap - padH * 2 - compactContentWidth - (Theme.spacingXS - Theme.spacingXXS) - Theme.spacingXS * 2 - Theme.iconSizeSmall
        )
        readonly property real revealedLabelWidth: Math.min(Math.ceil(labelMetrics.advanceWidth), maxLabelWidth)
        readonly property real extraSelectedWidth: (Theme.spacingXS - Theme.spacingXXS) + revealedLabelWidth + Theme.spacingXS * 2 + Theme.iconSizeSmall
        readonly property string sourceKey: sourceEntry?.key ?? ""
        readonly property int hiddenBeyond: slotInfo?.hiddenBeyond ?? 0
        readonly property var stackIndices: slotInfo?.stackIndices ?? [index]
        readonly property string peekSide: slotInfo?.side ?? "none"
        readonly property var visualStackEntries: {
            if (!isPeek)
                return [];
            const indices = stackIndices;
            const count = indices.length;
            const out = [];
            for (let k = 0; k < count; k++) {
                const pos = peekSide === "left" ? (count - 1 - k) : k;
                const srcIdx = indices[pos];
                const entry = root.sources[srcIdx] ?? null;
                out.push({
                    appId: entry?.appId ?? "",
                    isMpris: entry?.kind === "mpris" && !!entry?.player,
                    depth: pos
                });
            }
            return out;
        }
        readonly property bool isStackLive: {
            if (!isPeek)
                return isLive;
            const indices = stackIndices;
            for (let k = 0; k < indices.length; k++) {
                if (root.isSourceEntryLive(root.sources[indices[k]]))
                    return true;
            }
            return false;
        }
        readonly property string hoverTooltipText: {
            const base = root.sourceStatusText(sourceEntry, isSelected);
            if (isPeek && hiddenBeyond > 0 && base !== "")
                return [base, "+" + hiddenBeyond].join(" · ");
            return base;
        }
        readonly property real targetWidth: {
            if (isHidden)
                return 0;
            if (isPeek)
                return slotInfo?.targetWidth ?? root.singlePeekWidth;
            if (isSelected)
                return Math.min(activeWidthCap, Math.round(compactContentWidth + extraSelectedWidth + padH * 2));
            return slotInfo?.targetWidth ?? root.fullSegmentWidth;
        }
        readonly property real rawWidth: Math.max(0, Math.round(widthSpring.value))
        readonly property bool springRunning: widthSpring.running

        property real labelReveal: isSelected ? 1 : 0

        onTargetWidthChanged: widthSpring.retarget(targetWidth)
        onIsHiddenChanged: {
            if (isHidden && seg.activeFocus) {
                Qt.callLater(() => {
                    const fallback = root.primaryButton;
                    if (fallback && fallback !== seg && fallback.visible && fallback.enabled)
                        fallback.forceActiveFocus(Qt.OtherFocusReason);
                });
            }
        }

        SpringMotion {
            id: widthSpring
            enabled: root.animationsActive
            stiffness: root.spatialSpring.stiffness
            damping: root.spatialSpring.damping
            positionEpsilon: 0.5
            velocityEpsilon: 0.5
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
        first: seg.index === root.visualFirstIndex
        last: seg.index === root.visualLastIndex
        height: segmentHeight
        width: seg.renderedWidth
        visible: seg.targetWidth > 0 || seg.renderedWidth > 0
        enabled: !seg.isHidden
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

        Loader {
            id: peekStackLoader

            readonly property var entries: seg.visualStackEntries
            readonly property color ringColor: seg.color
            readonly property color contentColor: seg.contentColor
            readonly property color dotColor: root.player.accent
            readonly property bool showLiveDot: seg.isStackLive

            anchors.centerIn: parent
            width: Math.max(0, seg.width - Theme.spacingXXS * 2)
            height: seg.height
            clip: true
            active: seg.isPeek && !seg.isHidden
            visible: active
            sourceComponent: Component {
                EdgeIconStack {
                    entries: peekStackLoader.entries
                    ringColor: peekStackLoader.ringColor
                    contentColor: peekStackLoader.contentColor
                    dotColor: peekStackLoader.dotColor
                    showLiveDot: peekStackLoader.showLiveDot
                }
            }
        }

        Item {
            anchors.centerIn: parent
            visible: !seg.isPeek && !seg.isHidden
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
                    height: Theme.outlineWidth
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
                    height: Theme.outlineWidth
                }

                AudioVisualization {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.iconSizeSmall - Theme.spacingXXS
                    height: width
                    maxBarHeight: Math.max(minBarHeight, height - Theme.spacingXXS)
                    isPlaying: !seg.isPeek && !seg.isHidden && seg.isPlaying && root.playerLive && !Theme.reduceMotion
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
                    height: Theme.outlineWidth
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
                        name: seg.sheetOpen ? "expand_less" : "expand_more"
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
            enabled: !seg.isHidden && (seg.isMpris ? !!seg.sourceEntry?.player : !!seg.sourceEntry?.stream?.audio)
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
