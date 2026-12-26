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
    readonly property real fillRatio: Math.max(0, Math.min(1, (root.systemModel.value - root.systemModel.minimum) / Math.max(1, root.maximum - root.systemModel.minimum)))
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
        const level = root.systemModel.minimum + clamped * (root.maximum - root.systemModel.minimum);
        root.systemModel.setRatio(level / Math.max(1, root.maximum));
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
        trackMaximum: Math.max(root.systemModel.minimum + 1, root.systemModel.trackMaximum)
        step: root.systemModel.trackStep
        showStops: root.systemModel.trackShowStops
        unit: root.systemModel.unit
        displayText: root.systemModel.displayValue
        sliderEnabled: root.systemModel.available
        onIconClicked: root.systemModel.toggleMute()
        onSliderValueChanged: newValue => root.systemModel.setRatio(newValue / Math.max(1, root.systemModel.trackMaximum))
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
            }

            Rectangle {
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
