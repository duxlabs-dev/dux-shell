pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.Common
import qs.Services
import qs.DCommon.Common
import qs.DCommon.Widgets
import qs.Widgets
import "../DCommon/Common/Contrast.js" as Contrast

Item {
    id: root

    property real thickness: 14
    property bool vertical: false
    property bool showNumber: true
    property bool showBolt: true
    property string meterStyle: "solid"
    // A bar battery color mode ("primary", "theme", "lowcharging", "level"), or "accent": the accent, red when low.
    property string colorMode: "accent"
    property color neutralColor: Theme.isLightColor(Theme.primary) === Theme.isLightColor(Theme.surface) ? Theme.surfaceText : Theme.primary
    property real maxDiameter: 0
    // Longest side the solid body may take; the thickness shrinks to fit.
    property real maxLength: 0
    property bool hovered: false
    property color colorOverride: "transparent"
    // One number in a single readable color over the whole solid body.
    property bool singleTextColor: false
    // Reserve the cap/bolt space on the leading side too, so the body sits centered in its background.
    property bool balanceEnds: false

    readonly property bool outlined: root.meterStyle === "outline"
    readonly property bool ring: root.meterStyle === "ring"
    // Duo: an open arc around the network glyph, signal dots in the gap.
    readonly property bool duo: root.meterStyle === "duo"
    // Arc: the same open arc as duo, without the network face; vertical picks which side the opening is on.
    readonly property bool arc: root.meterStyle === "arc"
    readonly property bool circular: root.ring || root.duo || root.arc
    readonly property bool singleText: root.singleTextColor && !root.outlined && !root.circular
    readonly property real arcStart: root.duo ? 150 : root.arc ? (root.vertical ? 150 : 60) : -90
    readonly property real arcSpan: root.duo || root.arc ? 240 : 360
    readonly property real chargeTarget: SettingsData.batteryScaleToChargeLimit ? 100 : Math.max(root.level, Math.min(100, SettingsData.batteryChargeLimit))
    // Solid body geometry in units of thickness / 14.
    readonly property real bodyUnits: 25
    readonly property real capGapUnits: 1
    readonly property real capBreadthUnits: 1.25
    readonly property real barBoltUnits: 9
    readonly property real boltAspect: 8 / 13
    readonly property real lengthUnits: root.bodyUnits + root.capGapUnits + (root.vertical ? root.capBreadthUnits : root.barBoltUnits * root.boltAspect)
    readonly property real unit: root.maxLength > 0 ? Math.min(root.thickness / 14, root.maxLength / root.lengthUnits) : root.thickness / 14
    readonly property real level: Math.max(0, Math.min(100, BatteryService.displayBatteryLevel))
    readonly property bool charging: BatteryService.batteryAvailable && BatteryService.isCharging
    readonly property bool lowState: BatteryService.batteryAvailable && BatteryService.isLowBattery && !BatteryService.isCharging
    readonly property color fillColor: {
        if (root.colorOverride.a > 0)
            return root.colorOverride;
        if (!BatteryService.batteryAvailable)
            return Theme.onSurface_38;
        if (root.colorMode === "accent")
            return root.lowState ? Theme.error : root.neutralColor;
        return BatteryService.colorFor(root.colorMode, BatteryService.batteryLevel, root.charging, root.neutralColor, BatteryService.isPluggedIn);
    }
    readonly property color dimColor: Theme.withAlpha(root.fillColor, root.hovered ? 0.6 : 0.48)
    readonly property color trackColor: {
        if (root.duo)
            return Theme.withAlpha(root.fillColor, root.hovered ? 0.3 : 0.16);
        if (root.ring || root.arc)
            return Theme.withAlpha(root.fillColor, root.hovered ? 0.4 : 0.26);
        if (root.outlined)
            return root.hovered ? Theme.onSurface_12 : "transparent";
        if (root.singleText)
            return Theme.withAlpha(root.fillColor, 0.5);
        return root.dimColor;
    }
    readonly property color inkColor: {
        if (Theme.isLightColor(root.fillColor))
            return Theme.isLightColor(Theme.surface) ? Theme.surfaceText : Theme.surface;
        return Theme.isLightColor(Theme.surface) ? Theme.surface : Theme.surfaceText;
    }
    readonly property color singleInkColor: Contrast.readableOn(root.fillColor, [Theme.surface, Theme.surfaceText])
    readonly property int glyphWeight: Theme.fontWeight
    readonly property string numberText: Math.round(root.level).toString()
    readonly property bool boltVisible: root.charging && root.showBolt && !root.duo
    readonly property bool numberInside: !root.vertical && root.showNumber && BatteryService.batteryAvailable
    readonly property bool ringNumberVisible: root.ring && root.showNumber && !root.boltVisible && BatteryService.batteryAvailable
    readonly property real strokeWidth: root.outlined ? 1.5 * root.unit : 0
    readonly property real textCanvasLeft: 1.5 * root.unit
    readonly property real textCanvasWidth: root.bodyLength - root.textCanvasLeft - 1.5 * root.unit
    readonly property real textNeed: fitMetrics.advanceWidth
    property real fontSize: Theme.fontSizeSmall
    readonly property real baseTextSize: root.fontSize
    readonly property real ringDiameter: {
        const natural = Math.round(19 * root.unit);
        if (root.maxDiameter <= 0)
            return natural;
        return Math.min(natural, Math.round(root.maxDiameter));
    }
    readonly property real ringStroke: Math.max(1, Math.round(root.ringDiameter * 2 / 19))
    readonly property real ringRadius: (root.ringDiameter - root.ringStroke) / 2
    readonly property real ringInnerRadius: Math.max(1, (root.ringDiameter - 2 * root.ringStroke) / 2)
    readonly property real ringChordWidth: 2 * Math.sqrt(Math.max(1, Math.pow(root.ringInnerRadius, 2) - Math.pow(fitMetrics.tightBoundingRect.height / 2, 2)))
    readonly property real ringTextSize: root.textNeed > 0 ? Math.min(root.baseTextSize, root.baseTextSize * root.ringChordWidth / root.textNeed) : root.baseTextSize
    readonly property real textSize: root.circular ? root.ringTextSize : root.baseTextSize
    readonly property real textBaseline: root.height / 2 - digitInk.tightBoundingRect.y - digitInk.tightBoundingRect.height / 2
    readonly property real boltBadgeSize: Math.round((root.circular ? 12 : root.barBoltUnits) * root.unit)
    readonly property real boltBadgeWidth: Math.round(root.boltBadgeSize * root.boltAspect)
    readonly property real bodyLength: Math.max(Math.round(root.bodyUnits * root.unit), Math.ceil(root.numberInside ? root.textNeed + root.textCanvasLeft + 1.5 * root.unit : 0))
    readonly property real capGap: Math.max(1, Math.round(root.capGapUnits * root.unit))
    readonly property real endLength: root.capGap + (root.boltVisible ? root.boltBadgeWidth : root.capBreadth)
    readonly property real lead: root.balanceEnds && !root.vertical && !root.circular ? root.endLength : 0
    readonly property real capOffset: root.lead + root.bodyLength + root.capGap
    readonly property real capBreadth: Math.max(1, Math.round(root.capBreadthUnits * root.unit))
    readonly property real capSpan: Math.round(6 * root.unit)

    implicitWidth: root.circular ? root.ringDiameter : root.vertical ? Math.round(14 * root.unit) : root.capOffset + (root.boltVisible ? root.boltBadgeWidth : root.capBreadth)
    implicitHeight: root.circular ? root.ringDiameter : root.vertical ? root.capOffset + root.capBreadth : Math.round(14 * root.unit)

    StyledTextMetrics {
        id: fitMetrics

        font.weight: root.glyphWeight
        font.pixelSize: Math.max(1, root.baseTextSize)
        text: "100".replace(/\d/g, Fonts.widestDigit(fitMetrics.font))
    }

    StyledTextMetrics {
        id: digitInk

        font.weight: root.glyphWeight
        font.pixelSize: Math.max(1, root.textSize)
        text: "0"
    }

    component Bolt: Shape {
        id: bolt

        property color fillColor

        width: root.boltBadgeWidth
        height: root.boltBadgeSize
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            fillColor: bolt.fillColor
            strokeColor: "transparent"
            startX: bolt.width * (1 / 3)
            startY: bolt.height
            PathLine {
                x: bolt.width * (1 / 3)
                y: bolt.height * (7.5 / 13)
            }
            PathLine {
                x: 0
                y: bolt.height * (7.5 / 13)
            }
            PathLine {
                x: bolt.width * (2 / 3)
                y: 0
            }
            PathLine {
                x: bolt.width * (2 / 3)
                y: bolt.height * (5.5 / 13)
            }
            PathLine {
                x: bolt.width
                y: bolt.height * (5.5 / 13)
            }
            PathLine {
                x: bolt.width * (1 / 3)
                y: bolt.height
            }
        }
    }

    Component {
        id: ringGauge

        Shape {
            id: gauge

            property real sweep: root.level / 100 * root.arcSpan

            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            Behavior on sweep {
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveSlowEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
                }
            }

            ShapePath {
                fillColor: "transparent"
                strokeColor: root.trackColor
                strokeWidth: root.ringStroke
                capStyle: ShapePath.FlatCap

                PathAngleArc {
                    centerX: root.ringDiameter / 2
                    centerY: root.ringDiameter / 2
                    radiusX: root.ringRadius
                    radiusY: root.ringRadius
                    startAngle: root.arcStart
                    sweepAngle: root.arcSpan
                }
            }

            ShapePath {
                fillColor: "transparent"
                strokeColor: (root.duo || root.arc) && root.charging ? Theme.withAlpha(root.fillColor, 0.45) : "transparent"
                strokeWidth: root.ringStroke
                capStyle: ShapePath.RoundCap

                PathAngleArc {
                    centerX: root.ringDiameter / 2
                    centerY: root.ringDiameter / 2
                    radiusX: root.ringRadius
                    radiusY: root.ringRadius
                    startAngle: root.arcStart + gauge.sweep
                    sweepAngle: Math.max(0, (root.chargeTarget - root.level) / 100 * root.arcSpan)
                }
            }

            ShapePath {
                fillColor: "transparent"
                strokeColor: root.level > 0 ? root.fillColor : "transparent"
                strokeWidth: root.ringStroke
                capStyle: ShapePath.RoundCap

                PathAngleArc {
                    centerX: root.ringDiameter / 2
                    centerY: root.ringDiameter / 2
                    radiusX: root.ringRadius
                    radiusY: root.ringRadius
                    startAngle: root.arcStart
                    sweepAngle: gauge.sweep
                }
            }
        }
    }

    Loader {
        active: root.circular
        anchors.centerIn: parent
        width: root.ringDiameter
        height: root.ringDiameter
        sourceComponent: ringGauge
    }

    Loader {
        active: root.duo
        anchors.centerIn: parent
        width: root.ringDiameter
        height: root.ringDiameter
        sourceComponent: duoFace
    }

    Component {
        id: duoFace

        Item {
            id: face

            readonly property string networkIcon: {
                if (NetworkService.wifiToggling)
                    return "sync";
                switch (NetworkService.networkStatus) {
                case "ethernet":
                    return "lan";
                case "cellular":
                    return "network_cell";
                case "vpn":
                    return NetworkService.ethernetConnected ? "lan" : (NetworkService.cellularConnected ? "network_cell" : NetworkService.wifiSignalIcon);
                }
                return NetworkService.wifiEnabled && NetworkService.wifiAvailable ? NetworkService.wifiSignalIcon : "wifi_off";
            }
            // Inner pair first so a partial signal stays symmetric.
            readonly property int litDots: NetworkService.wifiConnected ? (NetworkService.wifiSignalStrength > 50 ? 4 : 2) : 0
            readonly property real dotSize: Math.max(2, Math.round(root.ringStroke * 1.25))
            readonly property int glyphInset: Math.round(root.ringDiameter * 0.2)

            DIcon {
                id: glyph

                x: face.glyphInset
                y: face.glyphInset
                name: face.networkIcon
                size: root.ringDiameter - 2 * face.glyphInset
                color: NetworkService.networkStatus !== "disconnected" ? Theme.surfaceText : Theme.surfaceTextMedium

                DBlink {
                    target: glyph
                    running: face.visible && (NetworkService.wifiToggling || NetworkService.isWifiConnecting)
                }
            }

            Repeater {
                model: 4

                Rectangle {
                    id: dot

                    required property int index
                    readonly property real angle: (54 + dot.index * 24) * Math.PI / 180
                    readonly property bool lit: dot.index === 1 || dot.index === 2 ? face.litDots >= 2 : face.litDots >= 4

                    x: root.ringDiameter / 2 + Math.cos(dot.angle) * root.ringRadius - width / 2
                    y: root.ringDiameter / 2 + Math.sin(dot.angle) * root.ringRadius - height / 2
                    width: face.dotSize
                    height: face.dotSize
                    radius: width / 2
                    color: dot.lit ? Theme.surfaceText : Theme.withAlpha(Theme.surfaceText, 0.16)
                }
            }
        }
    }

    NumericText {
        visible: root.ringNumberVisible
        x: (root.width - width) / 2
        y: root.textBaseline - baselineOffset
        text: root.numberText
        color: Theme.surfaceText
        font.weight: root.glyphWeight
        font.pixelSize: Math.max(1, root.textSize)
    }

    Rectangle {
        id: cap

        x: root.vertical ? (root.width - root.capSpan) / 2 : root.capOffset
        y: root.vertical ? 0 : (root.height - root.capSpan) / 2
        width: root.vertical ? root.capSpan : root.capBreadth
        height: root.vertical ? root.capBreadth : root.capSpan
        radius: root.capBreadth / 2
        visible: !root.circular && (root.vertical || !root.boltVisible)
        color: root.outlined ? root.fillColor : root.singleText ? root.trackColor : root.dimColor
    }

    Rectangle {
        id: frame

        x: root.lead
        y: root.vertical ? root.height - root.bodyLength : 0
        width: root.vertical ? root.width : root.bodyLength
        height: root.vertical ? root.bodyLength : root.height
        radius: 4 * root.unit
        visible: !root.circular
        color: root.trackColor
        border.width: root.strokeWidth
        border.color: root.fillColor
    }

    Item {
        id: interior

        readonly property real cornerRadius: Math.max(0, frame.radius - root.strokeWidth)

        x: Math.ceil(frame.x + root.strokeWidth)
        y: Math.ceil(frame.y + root.strokeWidth)
        width: Math.floor(frame.x + frame.width - root.strokeWidth) - x
        height: Math.floor(frame.y + frame.height - root.strokeWidth) - y
        visible: !root.circular

        // A scissor clip over a full-size rounded rectangle keeps the leading end rounded without an offscreen pass.
        Item {
            id: fill

            x: 0
            y: root.vertical ? parent.height - height : 0
            width: root.vertical ? parent.width : Math.round(parent.width * root.level / 100)
            height: root.vertical ? Math.round(parent.height * root.level / 100) : parent.height
            clip: true

            Rectangle {
                x: -fill.x
                y: -fill.y
                width: interior.width
                height: interior.height
                radius: interior.cornerRadius
                color: root.outlined ? Theme.withAlpha(root.fillColor, 0.32) : root.fillColor
            }

            Behavior on width {
                enabled: !root.vertical
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveSlowEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
                }
            }

            Behavior on height {
                enabled: root.vertical
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveSlowEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
                }
            }
        }
    }

    component Glyphs: Item {
        id: glyphs

        property color ink

        width: root.width
        height: root.height

        NumericText {
            visible: root.numberInside
            x: root.lead + root.textCanvasLeft + (root.textCanvasWidth - width) / 2
            y: root.textBaseline - baselineOffset
            text: root.numberText
            color: glyphs.ink
            font.weight: root.glyphWeight
            font.pixelSize: Math.max(1, root.textSize)
        }
    }

    Glyphs {
        visible: root.numberInside && !root.circular
        ink: root.singleText ? root.singleInkColor : Theme.surfaceText
    }

    Item {
        x: interior.x + fill.x
        y: interior.y + fill.y
        width: fill.width
        height: fill.height
        clip: true
        visible: root.numberInside && !root.outlined && !root.circular && !root.singleText

        Glyphs {
            x: -parent.x
            y: -parent.y
            ink: root.inkColor
        }
    }

    Bolt {
        visible: root.boltVisible
        x: root.circular || root.vertical ? (root.width - width) / 2 : root.capOffset
        y: !root.circular && root.vertical ? frame.y + (frame.height - height) / 2 : (root.height - height) / 2
        fillColor: Theme.surfaceText
    }
}
