pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.OSD
import qs.DCommon.Widgets

Item {
    id: root

    required property var systemModel
    property var controller: null
    property bool isVertical: false
    property real iconSize: 36
    property color foreground: Theme.surfaceText
    // Without its container, onSecondaryContainer only reads on the theme's own surfaces.
    readonly property color iconColor: Qt.colorEqual(root.foreground, Theme.surfaceText) ? Theme.onSecondaryContainer : root.foreground

    // Around a camera notch the mute icon takes one ear and the slider the other.
    readonly property real notchGap: root.controller?.notchGap ?? 0
    readonly property bool ears: !root.isVertical && root.notchGap > 0
    readonly property real earLength: Math.max(0, (root.width - root.notchGap) / 2)
    readonly property string kind: root.systemModel.kind

    function pushSplit() {
        root.controller?.setFaceSplit(root.kind, root.ears ? 0 : NaN);
    }

    onEarsChanged: root.pushSplit()
    onKindChanged: root.pushSplit()
    Component.onCompleted: root.pushSplit()

    readonly property int maximum: Math.max(root.systemModel.minimum + 1, Math.round(root.systemModel.maximum))
    readonly property int effectiveTrackMaximum: Math.max(root.systemModel.minimum + 1, root.systemModel.trackMaximum)
    readonly property int effectiveTrackStep: Math.max(1, root.systemModel.trackStep)
    readonly property real fillRatio: Math.max(0, Math.min(1, (root.systemModel.trackValue - root.systemModel.minimum) / Math.max(1, root.effectiveTrackMaximum - root.systemModel.minimum)))
    // DSlider's own metrics, transposed, so the two orientations read as the same control.
    readonly property real trackThickness: 12
    readonly property real handleThickness: 4
    readonly property real handleBreadth: 20
    readonly property real fillHandleGap: 3

    function trackFraction(localY) {
        if (track.travel <= 0)
            return 0;
        return 1 - (localY - root.handleThickness / 2) / track.travel;
    }

    function applyFraction(fraction) {
        const clamped = Math.max(0, Math.min(1, fraction));
        const rawTrack = root.systemModel.minimum + clamped * (root.effectiveTrackMaximum - root.systemModel.minimum);
        const snappedTrack = root.systemModel.minimum + Math.round((rawTrack - root.systemModel.minimum) / root.effectiveTrackStep) * root.effectiveTrackStep;
        const boundedTrack = Math.max(root.systemModel.minimum, Math.min(root.effectiveTrackMaximum, snappedTrack));
        root.systemModel.setRatio(boundedTrack / Math.max(1, root.effectiveTrackMaximum));
    }

    OsdIcon {
        readonly property real inset: Theme.spacingS - Theme.spacingXXS

        x: I18n.isRtl ? root.width - width - inset : inset
        anchors.verticalCenter: parent.verticalCenter
        visible: root.ears
        width: Theme.iconSize
        height: width
        iconName: root.systemModel.iconName
        tonal: false
        iconColor: root.iconColor
        interactive: root.systemModel.mutable
        available: root.systemModel.available
        label: root.systemModel.muted ? I18n.tr("Unmute") : I18n.tr("Mute")
        onClicked: root.systemModel.toggleMute()
    }

    OsdLevelRow {
        // The level glyph carries side bearing; give its side less room so the ends look even. The row mirrors this in RTL.
        x: !root.ears ? -Theme.spacingXXS : I18n.isRtl ? 0 : root.earLength + root.notchGap
        width: root.ears ? root.earLength : parent.width + Theme.spacingXXS
        height: parent.height
        visible: !root.isVertical
        showIcon: !root.ears
        iconColor: root.iconColor
        textColor: root.foreground
        iconName: root.systemModel.iconName
        tonalIcon: false
        iconInteractive: root.systemModel.mutable
        iconLabel: root.systemModel.muted ? I18n.tr("Unmute") : I18n.tr("Mute")
        value: Math.round(root.systemModel.value)
        minimum: root.systemModel.minimum
        maximum: root.maximum
        trackValue: root.systemModel.trackValue
        trackMaximum: root.effectiveTrackMaximum
        step: root.systemModel.trackStep
        showStops: root.systemModel.trackShowStops
        unit: root.systemModel.unit
        displayText: root.systemModel.displayValue
        sliderEnabled: root.systemModel.available
        onIconClicked: root.systemModel.toggleMute()
        onSliderValueChanged: newValue => root.systemModel.setRatio(newValue / Math.max(1, root.effectiveTrackMaximum))
    }

    // DSlider is horizontal only, so a side strip gets its own stacked track.
    Item {
        id: verticalFace

        anchors.fill: parent
        anchors.topMargin: Theme.spacingS
        anchors.bottomMargin: Theme.spacingS
        visible: root.isVertical

        DIcon {
            id: levelIcon

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            name: root.systemModel.iconName
            size: Math.min(Theme.iconSize, root.iconSize)
            color: root.systemModel.mutable ? root.foreground : Theme.primary

            MouseArea {
                anchors.fill: parent
                enabled: root.systemModel.mutable
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.systemModel.toggleMute()
            }
        }

        StyledText {
            id: levelLabel

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            text: root.systemModel.displayValue.length > 0 ? root.systemModel.displayValue : (Math.round(root.systemModel.value) + root.systemModel.unit)
            color: root.foreground
            font.pixelSize: Theme.fontSizeSmall
            font.weight: Theme.fontWeightMedium
        }

        Item {
            id: track

            readonly property real travel: Math.max(0, height - root.handleThickness)
            readonly property real handleOffset: track.travel * root.fillRatio
            readonly property int tickCount: Math.floor((root.effectiveTrackMaximum - root.systemModel.minimum) / root.effectiveTrackStep) + 1
            readonly property real tickSpacing: track.tickCount > 1 ? track.travel / (track.tickCount - 1) : 0
            readonly property bool ticksVisible: root.systemModel.trackShowStops && track.tickCount > 2 && track.tickSpacing >= Theme.sliderTickSize + Theme.sliderHandleGap

            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: levelIcon.bottom
            anchors.topMargin: Theme.spacingS
            anchors.bottom: levelLabel.top
            anchors.bottomMargin: Theme.spacingS
            width: root.handleBreadth

            Rectangle {
                id: groove

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: root.trackThickness
                radius: Theme.cornerRadius
                color: Theme.withAlpha(Theme.outline, Theme.foregroundAlpha)

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: Math.max(0, Math.min(parent.height, track.handleOffset - root.fillHandleGap))
                    radius: Theme.cornerRadius
                    topLeftRadius: 0
                    topRightRadius: 0
                    color: root.systemModel.available ? Theme.primary : Theme.withAlpha(root.foreground, 0.12)
                }

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: Theme.sliderHandleGap
                    width: Theme.sliderStopSize
                    height: width
                    radius: Theme.fullRadius(width, height)
                    color: root.systemModel.available ? Theme.primary : Theme.withAlpha(root.foreground, 0.12)
                    visible: root.systemModel.trackShowStops && (handle.y - root.fillHandleGap) > Theme.sliderHandleGap * 2 + height
                }
            }

            Repeater {
                model: track.ticksVisible ? track.tickCount : 0

                Rectangle {
                    required property int index
                    readonly property real tickRatio: (index * root.effectiveTrackStep) / Math.max(1, root.effectiveTrackMaximum - root.systemModel.minimum)
                    readonly property real tickY: root.handleThickness / 2 + track.travel * (1 - tickRatio)
                    readonly property bool onFilled: tickY > handle.y + handle.height + root.fillHandleGap

                    anchors.horizontalCenter: parent.horizontalCenter
                    y: tickY - height / 2
                    width: Theme.sliderTickSize
                    height: width
                    radius: Theme.fullRadius(width, height)
                    color: onFilled ? Theme.onPrimary : Theme.surfaceVariantText
                    visible: index !== 0 && index !== track.tickCount - 1 && Math.abs(tickY - (handle.y + handle.height / 2)) > Theme.sliderHandleGap * 2
                }
            }

            Rectangle {
                id: handle

                anchors.horizontalCenter: parent.horizontalCenter
                y: track.travel - track.handleOffset
                width: root.handleBreadth
                height: root.handleThickness
                radius: Theme.cornerRadius
                color: root.systemModel.available ? Theme.primary : Theme.withAlpha(root.foreground, 0.12)
            }

            MouseArea {
                id: trackArea

                readonly property real grabPad: Theme.spacingS

                anchors.fill: parent
                anchors.margins: -grabPad
                enabled: root.systemModel.available
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onPressed: mouse => root.applyFraction(root.trackFraction(mouse.y - grabPad))
                onPositionChanged: mouse => {
                    if (pressed)
                        root.applyFraction(root.trackFraction(mouse.y - grabPad));
                }
            }
        }
    }
}
