pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Common
import qs.DCommon.Widgets
import "../../../DCommon/Common/Contrast.js" as Contrast

Item {
    id: root

    // level is the unscaled reading; percentage drives the fill and number
    property var source: ({})
    property bool showEdit: true
    property bool active: false
    property color surfaceColor: Theme.surfaceContainer

    signal settingsRequested
    signal editRequested

    readonly property string style: SettingsData.batteryPopoutStyle
    readonly property bool unknown: root.source.unknown ?? false
    readonly property real percentage: root.unknown ? 0 : Math.max(0, Math.min(100, root.source.percentage ?? 0))
    readonly property real value: root.unknown ? -1 : root.percentage
    readonly property bool charging: root.source.charging ?? false
    readonly property real limit: root.source.limit ?? 100
    // At or above the limit the gauges show the plain level.
    readonly property bool limited: root.limit > 0 && root.limit < 100 && root.level < root.limit
    readonly property bool towardLimit: root.charging && root.limited
    readonly property string status: root.towardLimit ? I18n.tr("Charging to %1", "battery popout title while charging toward the charge limit, %1 is the limit like 80%").arg(Math.round(root.limit) + "%") : (root.source.status ?? "")
    readonly property string time: root.source.time ?? ""
    readonly property string timeLine: [root.time, root.source.rate ?? ""].filter(part => part !== "").join(" · ")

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

    component HeroNumber: Item {
        id: number

        property color color: root.accent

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
            color: number.color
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
            color: number.color
        }
    }

    component HeroActions: Row {
        id: actions

        // Over the card fill each button picks its own ink, since the fill edge can run between them.
        property var inkFor: null

        spacing: Theme.spacingXXS

        DActionButton {
            id: editButton
            visible: root.showEdit
            iconName: "edit"
            iconSize: Theme.iconSize
            buttonSize: BatteryPopoutMetrics.button
            iconColor: actions.inkFor ? actions.inkFor(editButton) : Theme.onSurfaceVariant
            stateColor: Theme.onSurfaceVariant
            tooltipText: I18n.tr("Widget settings", "battery popout button that opens the battery widget options")
            onClicked: root.editRequested()
        }

        DActionButton {
            id: settingsButton
            iconName: "settings"
            iconSize: Theme.iconSize
            buttonSize: BatteryPopoutMetrics.button
            iconColor: actions.inkFor ? actions.inkFor(settingsButton) : Theme.onSurfaceVariant
            stateColor: Theme.onSurfaceVariant
            Accessible.name: I18n.tr("Settings")
            onClicked: root.settingsRequested()
        }
    }

    component CardFace: Item {
        id: face

        property color ink

        StyledText {
            anchors.left: parent.left
            anchors.top: parent.top
            width: parent.width
            text: root.status
            elide: Text.ElideRight
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            color: face.ink
        }

        Column {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.rightMargin: root.actionsWidth
            anchors.bottom: parent.bottom

            HeroNumber {
                color: face.ink
            }

            StyledText {
                width: parent.width
                text: root.timeLine
                visible: text !== ""
                elide: Text.ElideRight
                font.pixelSize: Theme.fontSizeSmall
                color: face.ink
            }
        }
    }

    Loader {
        id: body

        width: root.width
        sourceComponent: {
            switch (root.style) {
            case "ring":
                return ringGauge;
            case "card":
                return cardGauge;
            default:
                return lineGauge;
            }
        }
    }

    HeroActions {
        visible: root.style !== "card"
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.topMargin: root.actionsInset
        anchors.rightMargin: root.actionsInset
    }

    Component {
        id: lineGauge

        Column {
            spacing: BatteryPopoutMetrics.gap

            StyledText {
                width: parent.width - root.actionsReserve
                text: root.status
                elide: Text.ElideRight
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceVariantText
            }

            HeroNumber {}

            StyledText {
                width: parent.width
                text: root.timeLine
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
    }

    Component {
        id: ringGauge

        Item {
            implicitHeight: ring.height

            DCircularWavyProgress {
                id: ring

                anchors.horizontalCenter: parent.horizontalCenter
                width: BatteryPopoutMetrics.heroRing
                height: width
                progress: root.shownValue / 100
                limit: root.limit / 100
                showLimitMarker: true
                wavy: root.waveOn
                waveSpeed: root.active ? wavelength : 0
                gapSize: BatteryPopoutMetrics.ringGap
                strokeWidth: BatteryPopoutMetrics.gaugeStroke
                trackStrokeWidth: BatteryPopoutMetrics.gaugeStroke
                color: root.unknown ? "transparent" : root.accent
                trackColor: Theme.secondaryContainer

                Column {
                    anchors.centerIn: parent
                    width: parent.width - 2 * (BatteryPopoutMetrics.gaugeStroke + Theme.spacingM)
                    spacing: Theme.spacingXXS

                    HeroNumber {
                        anchors.horizontalCenter: parent.horizontalCenter
                    }

                    StyledText {
                        width: parent.width
                        text: root.status
                        visible: text !== ""
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Theme.fontWeightMedium
                        color: Theme.surfaceText
                    }

                    StyledText {
                        width: parent.width
                        text: root.timeLine
                        visible: text !== ""
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                    }
                }
            }
        }
    }

    Component {
        id: cardGauge

        // Clipped on screen: an offscreen clip pass resamples the text at fractional scales.
        Rectangle {
            id: track

            readonly property color tint: Contrast.mix(root.surfaceColor, root.accent, BatteryPopoutMetrics.trackTintAmount)
            readonly property color pastLimitTint: Contrast.mix(track.tint, Theme.scrimColor, BatteryPopoutMetrics.pastLimitShade)
            // The text is drawn once per surface: fill ink over the fill, track ink everywhere else.
            readonly property color fillInk: Contrast.readableOn(root.accent, [Theme.surfaceText, Theme.surface])
            readonly property color trackInk: Contrast.readableOnAll(root.limited ? [track.tint, track.pastLimitTint] : [track.tint], [Theme.surfaceText, Theme.surface])

            function inkAt(item) {
                // Summing x (not mapToItem) keeps the binding live while the layout settles.
                let center = item.width / 2;
                for (let it = item; it && it !== track; it = it.parent)
                    center += it.x;
                return center >= fill.x && center <= fill.x + fill.width ? track.fillInk : track.trackInk;
            }

            implicitHeight: BatteryPopoutMetrics.cardFill
            radius: Theme.cornerRadiusM
            color: track.tint

            Behavior on color {
                enabled: !Theme.reduceMotion
                DColorAnim {}
            }

            Item {
                id: fill
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * root.shownValue / 100
                clip: true

                Rectangle {
                    x: -fill.x
                    width: track.width
                    height: parent.height
                    radius: track.radius
                    color: root.accent

                    Behavior on color {
                        enabled: !Theme.reduceMotion
                        DColorAnim {}
                    }
                }
            }

            Item {
                id: pastLimit
                visible: root.limited
                anchors.left: parent.left
                anchors.leftMargin: track.width * root.limit / 100
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                clip: true

                Rectangle {
                    x: -pastLimit.x
                    width: track.width
                    height: parent.height
                    radius: track.radius
                    color: Theme.withAlpha(Theme.scrimColor, BatteryPopoutMetrics.pastLimitShade)
                }
            }

            CardFace {
                anchors.fill: parent
                anchors.margins: Theme.spacingM
                ink: track.trackInk
            }

            Item {
                id: fillClip
                anchors.fill: fill
                clip: true

                CardFace {
                    x: Theme.spacingM - fillClip.x
                    y: Theme.spacingM
                    width: track.width - Theme.spacingM * 2
                    height: track.height - Theme.spacingM * 2
                    ink: track.fillInk
                }
            }

            HeroActions {
                anchors.right: parent.right
                anchors.rightMargin: Theme.spacingS
                y: track.height - height - Theme.spacingS
                inkFor: item => track.inkAt(item)
            }
        }
    }
}
