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

    function areaPoints(samples, width, height) {
        const line = points(samples, width, height);
        if (line.length === 0)
            return [];
        return line.concat([Qt.point(line[line.length - 1].x, height), Qt.point(line[0].x, height), line[0]]);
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

        Rectangle {
            anchors.fill: parent
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHighest
        }

        Repeater {
            model: 2

            Item {
                id: half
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
                        strokeColor: "transparent"
                        fillColor: half.index === 0 ? Theme.withAlpha(Theme.primary, Theme.stateLayerDrag) : "transparent"

                        PathPolyline {
                            path: root.areaPoints(root.sunSamples, sky.width, sky.height)
                        }
                    }

                    ShapePath {
                        strokeColor: Theme.surfaceVariantText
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
            color: Theme.outline
        }

        Rectangle {
            x: sky.width * root.across(root.nowFraction) - width / 2
            width: Theme.dividerWidth
            height: sky.height
            color: Theme.outline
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
            color: Theme.outline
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
