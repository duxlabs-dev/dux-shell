pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Common
import qs.DCommon.Widgets

Item {
    id: root

    // level is the unscaled reading; percentage drives the fill and number
    property var source: ({})
    property bool showEdit: true

    signal settingsRequested
    signal editRequested

    readonly property bool unknown: root.source.unknown ?? false
    readonly property real percentage: root.unknown ? 0 : Math.max(0, Math.min(100, root.source.percentage ?? 0))
    readonly property real value: root.unknown ? -1 : root.percentage
    readonly property bool charging: root.source.charging ?? false
    readonly property real limit: root.source.limit ?? 100
    // At or above the limit the gauge shows the plain level.
    readonly property bool limited: root.limit > 0 && root.limit < 100 && root.level < root.limit
    readonly property bool towardLimit: root.charging && root.limited
    readonly property string status: root.towardLimit ? I18n.tr("Charging to %1", "battery popout title while charging toward the charge limit, %1 is the limit like 80%").arg(Math.round(root.limit) + "%") : (root.source.status ?? "")

    readonly property real level: root.unknown ? 0 : Math.max(0, Math.min(100, root.source.level ?? root.source.percentage ?? 0))
    readonly property color accent: BatteryService.colorFor("primary", root.level, root.charging, Theme.surfaceText, root.source.pluggedIn ?? false)
    // The wave only shows while charging and away from both ends, where it would read as noise.
    readonly property bool waveOn: root.charging && !Theme.reduceMotion && root.level > 10 && root.level < 95

    property real shownValue: Math.max(0, root.value)

    readonly property real actionsWidth: BatteryPopoutMetrics.button * (root.showEdit ? 2 : 1) + (root.showEdit ? Theme.spacingXXS : 0)
    // The shared card around the hero pads it, so the buttons reach back out into that padding.
    readonly property real actionsInset: BatteryPopoutMetrics.heroActionsInset - BatteryPopoutMetrics.pad
    readonly property real actionsReserve: Math.max(0, root.actionsInset + root.actionsWidth) + Theme.spacingS

    implicitHeight: body.implicitHeight
    Accessible.role: Accessible.ProgressBar
    Accessible.name: [root.status, root.value >= 0 ? Math.round(root.value) + "%" : "–"].filter(part => part !== "").join(": ")
    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    Behavior on shownValue {
        enabled: !Theme.reduceMotion
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveSlowEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
        }
    }

    Column {
        id: body
        width: parent.width
        spacing: BatteryPopoutMetrics.gap

        StyledText {
            width: parent.width - root.actionsReserve
            text: root.status
            elide: Text.ElideRight
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            color: Theme.surfaceVariantText
        }

        Item {
            implicitWidth: digits.implicitWidth + (unit.visible ? unit.implicitWidth : 0)
            implicitHeight: Theme.fontSizeDisplayLarge

            StyledText {
                id: digits
                Accessible.ignored: true
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                text: root.value >= 0 ? Math.round(root.value).toString() : "–"
                font.pixelSize: Theme.fontSizeDisplayLarge
                font.weight: Theme.fontWeightMedium
                font.features: {
                    "tnum": 1
                }
                color: root.accent
            }

            StyledText {
                id: unit
                Accessible.ignored: true
                anchors.left: digits.right
                anchors.baseline: digits.baseline
                visible: root.value >= 0
                text: "%"
                font.pixelSize: Math.round(Theme.fontSizeDisplayLarge / 2)
                font.weight: Theme.fontWeight
                color: root.accent
            }
        }

        StyledText {
            width: parent.width
            text: root.source.time ?? ""
            visible: text !== ""
            wrapMode: Text.WordWrap
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.surfaceText
        }

        M3WaveProgress {
            width: parent.width
            implicitHeight: lineWidth + 2 * amp
            value: root.shownValue / 100
            limit: root.limit / 100
            lineWidth: BatteryPopoutMetrics.heroStroke
            wavelength: BatteryPopoutMetrics.wavelength
            amp: BatteryPopoutMetrics.waveAmp
            isPlaying: root.waveOn
            trackGap: BatteryPopoutMetrics.trackGap
            roundEnds: true
            showPlayhead: false
            showStopDot: true
            pastLimit: "dim"
            mirrored: I18n.isRtl
            fillColor: root.unknown ? "transparent" : root.accent
            stopDotColor: root.accent
            trackColor: Theme.secondaryContainer
        }
    }

    Row {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: root.actionsInset
        anchors.rightMargin: root.actionsInset
        spacing: Theme.spacingXXS

        DActionButton {
            visible: root.showEdit
            iconName: "edit"
            iconSize: Theme.iconSize
            buttonSize: BatteryPopoutMetrics.button
            iconColor: Theme.onSurfaceVariant
            stateColor: Theme.onSurfaceVariant
            tooltipText: I18n.tr("Widget settings", "battery popout button that opens the battery widget options")
            onClicked: root.editRequested()
        }

        DActionButton {
            iconName: "settings"
            iconSize: Theme.iconSize
            buttonSize: BatteryPopoutMetrics.button
            iconColor: Theme.onSurfaceVariant
            stateColor: Theme.onSurfaceVariant
            tooltipText: I18n.tr("Settings")
            onClicked: root.settingsRequested()
        }
    }
}
