import QtQuick
import QtQuick.Shapes
import qs.Common
import qs.DCommon.Widgets
import "../../../Common/DateFormats.js" as DateFormats
import "../../../Common/SkyPath.js" as SkyPath
import "../../../Common/suncalc.js" as SunCalc

Column {
    id: root

    property var location: null
    property real now: 0
    property string zone: ""
    readonly property real belowOpacity: 0.4

    readonly property real dayStart: {
        zone; // midnight moves with the time zone
        const date = new Date(now);
        return new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
    }
    readonly property real dayEnd: {
        const date = new Date(dayStart);
        return new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1).getTime();
    }
    readonly property var sunSamples: samplesFor(SunCalc.getPosition)
    readonly property var moonSamples: samplesFor(SunCalc.getMoonPosition)
    readonly property var sunEvents: SkyPath.riseSet(sunSamples, -0.833 * Math.PI / 180)
    readonly property var moonEvents: SkyPath.riseSet(moonSamples, 0.133 * Math.PI / 180)
    readonly property real peak: Math.max(0.01, ...sunSamples.concat(moonSamples).map(s => Math.abs(s[1])))
    readonly property real nowFraction: (now - dayStart) / (dayEnd - dayStart)

    function samplesFor(position) {
        if (!location)
            return [];
        return SkyPath.sample(time => position(new Date(time), location.latitude, location.longitude).altitude, dayStart, dayEnd, 72);
    }

    function across(fraction) {
        return I18n.isRtl ? 1 - fraction : fraction;
    }

    function fractionOf(time) {
        return (time - dayStart) / (dayEnd - dayStart);
    }

    // asinh lifts a low winter sun next to a deep night, without kinking at the horizon.
    function height01(altitude) {
        return 0.5 - 0.42 * Math.asinh(4 * altitude / peak) / Math.asinh(4);
    }

    function scatter(seed) {
        const value = Math.sin(seed) * 43758.5453;
        return value - Math.floor(value);
    }

    function altitudeAt(samples, fraction) {
        if (samples.length === 0)
            return 0;
        const at = Math.max(0, Math.min(1, fraction)) * (samples.length - 1);
        const low = Math.floor(at);
        const high = Math.min(samples.length - 1, low + 1);
        return samples[low][1] + (samples[high][1] - samples[low][1]) * (at - low);
    }

    function points(samples, width, height) {
        return samples.map(s => Qt.point(width * across(fractionOf(s[0])), height * height01(s[1])));
    }

    function eventText(time) {
        if (time === null)
            return "--";
        const date = new Date(time);
        return date.toLocaleTimeString(I18n.locale(), DateFormats.timeFormat(date, SettingsData.use24HourClock, SettingsData.padHours12Hour, false, SettingsData.showAmPm));
    }

    function eventLine(events, riseLabel, setLabel) {
        const rise = riseLabel + " " + eventText(events.rise);
        const set = setLabel + " " + eventText(events.set);
        const setFirst = events.set !== null && events.rise !== null && events.set < events.rise;
        return setFirst ? set + "\u2003\u2003" + rise : rise + "\u2003\u2003" + set;
    }

    spacing: Theme.spacingXS

    Item {
        id: sky
        width: parent.width
        height: Theme.buttonHeightM * 2.5
        LayoutMirroring.enabled: false
        LayoutMirroring.childrenInherit: true

        readonly property bool light: SessionData.isLightMode
        readonly property color night: Theme.withAlpha(Theme.primary, light ? Theme.stateLayerDrag : 0)
        readonly property color twilight: Theme.withAlpha(Theme.tertiary, Theme.stateLayerHover * 0.75)
        readonly property color day: Theme.withAlpha(Theme.primary, light ? Theme.stateLayerHover / 2 : Theme.stateLayerHover * 0.75)

        component TintStop: GradientStop {
            property real at: 0
            readonly property real altitude: root.altitudeAt(root.sunSamples, at)

            position: root.across(at)
            color: altitude > 0.1 ? sky.day : altitude > -0.14 ? sky.twilight : sky.night
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerLowest
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.cornerRadius
            gradient: Gradient {
                orientation: Gradient.Horizontal

                TintStop {
                    at: 0
                }
                TintStop {
                    at: 0.0625
                }
                TintStop {
                    at: 0.125
                }
                TintStop {
                    at: 0.1875
                }
                TintStop {
                    at: 0.25
                }
                TintStop {
                    at: 0.3125
                }
                TintStop {
                    at: 0.375
                }
                TintStop {
                    at: 0.4375
                }
                TintStop {
                    at: 0.5
                }
                TintStop {
                    at: 0.5625
                }
                TintStop {
                    at: 0.625
                }
                TintStop {
                    at: 0.6875
                }
                TintStop {
                    at: 0.75
                }
                TintStop {
                    at: 0.8125
                }
                TintStop {
                    at: 0.875
                }
                TintStop {
                    at: 0.9375
                }
                TintStop {
                    at: 1
                }
            }
        }

        Repeater {
            model: 36

            Rectangle {
                required property int index
                readonly property real fx: root.scatter(index * 12.9898 + 1)
                readonly property real fy: root.scatter(index * 78.233 + 2)

                x: sky.width * root.across(fx)
                y: Theme.spacingXS + (sky.height / 2 - Theme.spacingM) * fy
                width: index % 4 === 0 ? Theme.outlineWidthFocused + Theme.outlineWidth : Theme.outlineWidthFocused
                height: width
                radius: width / 2
                color: sky.light ? Theme.surfaceContainerLowest : Theme.withAlpha(Theme.surfaceText, index % 3 === 0 ? 0.7 : 0.4)
                visible: root.altitudeAt(root.sunSamples, fx) < -0.1
            }
        }

        Repeater {
            model: 2

            Item {
                required property int index

                y: index * sky.height / 2
                width: sky.width
                height: sky.height / 2
                clip: true
                opacity: index === 0 ? 1 : root.belowOpacity

                Shape {
                    y: -parent.y
                    width: sky.width
                    height: sky.height
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        strokeColor: Theme.outline
                        strokeWidth: Theme.outlineWidth
                        fillColor: "transparent"

                        PathPolyline {
                            path: root.points(root.moonSamples, sky.width, sky.height)
                        }
                    }

                    ShapePath {
                        strokeColor: Theme.primary
                        strokeWidth: Theme.outlineWidthFocused
                        fillColor: "transparent"

                        PathPolyline {
                            path: root.points(root.sunSamples, sky.width, sky.height)
                        }
                    }
                }
            }
        }

        Rectangle {
            y: sky.height / 2
            width: sky.width
            height: Theme.dividerWidth
            color: Theme.outlineVariant
        }

        Rectangle {
            x: sky.width * root.across(root.nowFraction) - width / 2
            width: Theme.dividerWidth
            height: sky.height
            color: Theme.outlineVariant
        }

        DMaterialShape {
            readonly property real altitude: root.altitudeAt(root.sunSamples, root.nowFraction)

            x: sky.width * root.across(root.nowFraction) - width / 2
            y: sky.height * root.height01(altitude) - height / 2
            width: Theme.iconSize
            height: width
            shape: "sunny"
            color: Theme.primary
            opacity: altitude > 0 ? 1 : root.belowOpacity
        }

        Rectangle {
            id: moonMarker
            readonly property real altitude: root.altitudeAt(root.moonSamples, root.nowFraction)
            readonly property real sunAltitude: root.altitudeAt(root.sunSamples, root.nowFraction)
            readonly property real centerY: sky.height * root.height01(altitude)
            readonly property real sunY: sky.height * root.height01(sunAltitude)
            readonly property real shift: Math.abs(centerY - sunY) < width ? width : 0

            x: sky.width * root.across(root.nowFraction) - width / 2 + shift
            y: centerY - height / 2
            width: Theme.iconSize
            height: width
            radius: width / 2
            color: Theme.surfaceContainerHighest
            opacity: altitude > 0 ? 1 : root.belowOpacity

            readonly property real phase: SunCalc.getMoonIllumination(new Date(root.now)).phase
            readonly property bool mirrored: (phase > 0.5) !== ((root.location?.latitude ?? 0) < 0)

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                transform: Scale {
                    origin.x: moonMarker.width / 2
                    xScale: moonMarker.mirrored ? -1 : 1
                }

                ShapePath {
                    fillColor: Theme.surfaceText
                    strokeColor: "transparent"

                    PathSvg {
                        readonly property real r: moonMarker.width / 2
                        readonly property real bulge: Math.cos(2 * Math.PI * moonMarker.phase)

                        path: `M ${r} 0 A ${r} ${r} 0 0 1 ${r} ${2 * r} A ${r * Math.abs(bulge)} ${r} 0 0 ${bulge > 0 ? 0 : 1} ${r} 0 Z`
                    }
                }
            }
        }
    }

    Row {
        width: parent.width
        spacing: Theme.spacingM

        StyledText {
            width: (parent.width - parent.spacing) / 2
            text: root.eventLine(root.sunEvents, I18n.tr("Sunrise"), I18n.tr("Sunset"))
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.primary
            wrapMode: Text.WordWrap
        }

        StyledText {
            width: (parent.width - parent.spacing) / 2
            text: root.eventLine(root.moonEvents, I18n.tr("Moonrise", "Weather moonrise time"), I18n.tr("Moonset", "Weather moonset time"))
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.WordWrap
        }
    }
}
