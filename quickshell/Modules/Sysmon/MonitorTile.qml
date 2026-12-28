pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Modules.ProcessList
import qs.Modules.Sysmon

Item {
    id: root

    property var row: ({})
    property string style: "icon"
    property string size: "sm"
    property bool solo: false
    property color accentColor: Theme.primary
    property color tileColor: Theme.surfaceContainer
    property color contentColor: Theme.surfaceText
    property color mutedColor: Theme.surfaceVariantText
    property color trendSecondaryColor: mutedColor
    property bool halo: false
    property real radius: Theme.cornerRadiusL
    // Another tile in the same grid row shows extras, so this one keeps their line free to stay level with it.
    property bool reserveExtras: false
    required property MonitorZoom zoomed

    readonly property real pad: zoomed.spacingM
    readonly property bool sm: size === "sm"
    readonly property bool wide: !sm
    readonly property bool big: size === "big"
    readonly property bool tall: big || (solo && height >= zoomed.wideThreshold)
    readonly property bool compact: sm && !tall
    readonly property bool asleep: row.asleep === true
    readonly property bool missing: row.missing === true
    readonly property var main: row.values?.[0] ?? null
    readonly property var extras: asleep ? [] : (row.values ?? []).slice(1)
    readonly property real fraction: asleep || missing ? 0 : Math.min(Math.max(main?.fraction ?? 0, 0), 1)
    readonly property color levelColor: MonitorMetrics.levelColor(main?.level, accentColor)
    readonly property string valueText: asleep ? I18n.tr("Idle", "device state") : missing ? "—" : (main?.text ?? "—")
    readonly property string shortValueText: missing ? "—" : (main?.shortText ?? valueText)
    readonly property var trend: missing || asleep ? ({}) : (row.trend ?? {})
    readonly property bool hasTrend: (trend.values?.length ?? 0) > 1
    readonly property real extrasLineHeight: Math.max(zoomed.iconSizeSmall, extrasProbe.implicitHeight)
    readonly property bool extrasLine: extras.length > 0 || reserveExtras
    readonly property real valueSize: big ? zoomed.fontSizeDisplay : compact && solo ? zoomed.tileValueSizeCompact : zoomed.fontSizeXXLarge

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true
    Accessible.role: Accessible.StaticText
    Accessible.name: (row.name ?? "") + " " + valueText

    StyledText {
        id: extrasProbe
        visible: false
        text: "0"
        font.pixelSize: root.zoomed.fontSizeMedium
        font.weight: Theme.fontWeightMedium
    }

    // Measured on each kind's widest sample, so the choice holds while values change. A missing value only needs its dash.
    function fitExtras(values, available) {
        const font = extrasProbe.font;
        const digit = DCommon.Fonts.widestDigit(font);
        const sample = (v, abbreviated) => v?.value === null || v?.value === undefined ? "—" : MonitorMetrics.reserveFor(v.kind ?? "", abbreviated, true) || (abbreviated ? v.shortText : "") || v.text || "—";
        const widths = abbreviated => values.map(v => root.zoomed.iconSizeSmall + root.zoomed.spacingXXS + Math.ceil(DCommon.Fonts.textWidth(font, sample(v, abbreviated).replace(/\d/g, digit))));
        const total = list => list.reduce((sum, w) => sum + w, 0) + root.zoomed.spacingS * Math.max(0, list.length - 1);
        if (total(widths(false)) <= available)
            return {
                "count": values.length,
                "abbreviated": false
            };
        const abbreviatedWidths = widths(true);
        let count = abbreviatedWidths.length;
        while (count > 0 && total(abbreviatedWidths.slice(0, count)) > available)
            count--;
        return {
            "count": count,
            "abbreviated": true
        };
    }

    component Extras: Row {
        id: extrasHost

        property var values: root.extras
        property real available: parent?.width ?? 0
        readonly property var fit: root.fitExtras(values, available)

        spacing: root.zoomed.spacingS

        Repeater {
            model: extrasHost.visible ? extrasHost.fit.count : 0

            Row {
                id: extra

                required property int index
                readonly property var modelData: extrasHost.values[index] ?? ({})
                readonly property bool flagged: (modelData.level ?? 0) > 0

                spacing: root.zoomed.spacingXXS

                DeviceIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: extra.modelData.icon ?? ""
                    size: root.zoomed.iconSizeSmall
                    color: extra.flagged ? MonitorMetrics.levelColor(extra.modelData?.level, root.accentColor) : root.mutedColor
                }

                MonitorText {
                    halo: root.halo
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.missing ? "—" : ((extrasHost.fit.abbreviated ? extra.modelData.shortText : undefined) ?? extra.modelData.text ?? "—")
                    font.pixelSize: root.zoomed.fontSizeMedium
                    font.weight: Theme.fontWeightMedium
                    color: extra.flagged ? MonitorMetrics.levelColor(extra.modelData?.level, root.accentColor) : root.contentColor
                }
            }
        }
    }

    component Header: Item {
        property bool showBadge: false
        property bool keepName: false
        property var badgeValues: root.extras

        anchors.left: parent.left
        anchors.right: parent.right
        height: glyph.height

        DeviceIcon {
            id: glyph

            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            name: root.row.icon ?? ""
            size: root.zoomed.iconSizeMedium
            color: root.levelColor
        }

        MonitorText {
            id: label

            halo: root.halo
            anchors.left: glyph.right
            anchors.leftMargin: root.zoomed.spacingS
            anchors.right: badge.visible ? badge.left : parent.right
            anchors.rightMargin: badge.visible ? root.zoomed.spacingS : 0
            anchors.verticalCenter: parent.verticalCenter
            text: root.row.name ?? ""
            Accessible.ignored: true
            font.pixelSize: root.zoomed.fontSizeMedium
            font.weight: Theme.fontWeightMedium
            color: root.contentColor
            horizontalAlignment: Text.AlignLeft
            elide: Text.ElideRight
        }

        Extras {
            id: badge

            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            values: parent.badgeValues
            available: parent.width - glyph.width - root.zoomed.spacingS * 2 - (parent.keepName ? Math.ceil(label.implicitWidth) : 0)
            visible: parent.showBadge && fit.count > 0
        }
    }

    component Value: MonitorText {
        halo: root.halo
        Accessible.ignored: true
        wrapMode: Text.NoWrap
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: root.zoomed.fontSizeLarge
        text: root.valueText
        font.pixelSize: root.valueSize
        font.weight: Theme.fontWeightMedium
        color: root.contentColor
        horizontalAlignment: Text.AlignLeft
        elide: Text.ElideRight
    }

    component Trend: MetricChart {
        values: root.trend.values ?? []
        secondaryValues: root.trend.secondaryValues ?? []
        historyLength: values.length
        maximum: root.trend.maximum ?? 0
        color: root.levelColor
        secondaryColor: root.trendSecondaryColor
        curved: true
        grid: false
        gridColor: Theme.withAlpha(root.contentColor, Theme.stateLayerFocus)
        fillOpacity: MonitorMetrics.tileTrendFillAlpha
        insetBottom: Theme.outlineWidthFocused
    }

    component Meter: Item {
        id: meterBar

        property real fraction: root.fraction
        property color color: root.levelColor
        property real thickness: root.zoomed.meterThickness

        readonly property real gap: fraction > 0 && fraction < 1 ? root.zoomed.spacingXS : 0
        readonly property real active: width * shown

        property real shown: fraction

        width: parent.width
        height: thickness

        MeterBehavior on shown {}

        Rectangle {
            anchors.left: parent.left
            width: parent.active
            height: parent.height
            radius: Theme.fullRadius(width, height)
            color: parent.color
            visible: width > 0
        }

        Rectangle {
            id: track

            anchors.right: parent.right
            width: Math.max(0, parent.width - parent.active - parent.gap)
            height: parent.height
            radius: Theme.fullRadius(width, height)
            color: Theme.withAlpha(root.contentColor, Theme.stateLayerFocus)
            visible: width > 0

            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: (parent.height - width) / 2
                anchors.verticalCenter: parent.verticalCenter
                width: root.zoomed.spacingXS
                height: width
                radius: width / 2
                color: meterBar.color
                visible: track.width >= track.height
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.zoomed.radius(root.radius)
        color: root.tileColor
    }

    ClippingRectangle {
        anchors.fill: parent
        radius: root.zoomed.radius(root.radius)
        color: "transparent"

        Loader {
            anchors.fill: parent
            anchors.margins: root.pad
            sourceComponent: {
                if (root.asleep)
                    return idleBody;
                switch (root.style) {
                case "meter":
                    return meterBody;
                case "ring":
                    return root.big ? ringBigBody : root.wide ? ringWideBody : ringSmallBody;
                case "graph":
                    return graphBody;
                }
                return stackBody;
            }
        }
    }

    Component {
        id: idleBody

        Item {
            Header {
            }

            Row {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                spacing: root.zoomed.spacingXS

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "bedtime"
                    size: root.zoomed.iconSize
                    color: root.mutedColor
                }

                MonitorText {
                    halo: root.halo
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.valueText
                    Accessible.ignored: true
                    font.pixelSize: root.zoomed.fontSizeXLarge
                    font.weight: Theme.fontWeightMedium
                    color: root.mutedColor
                }
            }
        }
    }

    // Icon: in small tiles of a grid the value sits under the name, elsewhere at the bottom.
    Component {
        id: stackBody

        Item {
            id: stack

            readonly property bool valueOnTop: root.sm && !root.solo
            readonly property bool showTrend: !!root.row.graph && root.hasTrend && (root.wide || root.tall || !root.solo)

            Header {
                id: header

                showBadge: root.wide || (root.solo && !upperExtras.visible)
                keepName: root.sm
            }

            Extras {
                id: upperExtras

                anchors.left: parent.left
                y: header.height + root.zoomed.spacingXS
                visible: root.sm && root.solo && root.extras.length > 0 && (root.tall || y + root.extrasLineHeight + root.zoomed.spacingXS <= value.y)
            }

            MonitorText {
                halo: root.halo
                anchors.left: parent.left
                anchors.right: parent.right
                y: header.height + root.zoomed.spacingXS
                text: root.row.detail ?? ""
                font.pixelSize: root.zoomed.fontSizeSmall
                color: root.mutedColor
                horizontalAlignment: Text.AlignLeft
                elide: Text.ElideRight
                visible: root.big && text !== ""
            }

            TextMetrics {
                id: valueMetrics

                font: value.font
                text: root.valueText
            }

            Value {
                id: value

                anchors.left: parent.left
                y: stack.valueOnTop ? header.height + root.zoomed.spacingXS : parent.height - height
                width: root.wide ? Math.min(Math.ceil(valueMetrics.advanceWidth), stack.showTrend ? parent.width * (1 - MonitorMetrics.tileTrendRatio) - root.zoomed.spacingM : parent.width) : parent.width
            }

            Extras {
                id: lowerExtras

                anchors.left: parent.left
                y: value.y + value.height + root.zoomed.spacingXXS
                height: root.extrasLineHeight
                visible: stack.valueOnTop && root.extrasLine
            }

            Trend {
                readonly property real startY: stack.valueOnTop ? (lowerExtras.visible ? lowerExtras.y + lowerExtras.height : value.y + value.height) + root.zoomed.spacingS : (upperExtras.visible ? upperExtras.y + upperExtras.height : header.height) + root.zoomed.spacingS

                visible: stack.showTrend
                anchors.left: root.wide ? value.right : parent.left
                anchors.leftMargin: root.wide ? root.zoomed.spacingM : -root.pad
                anchors.right: parent.right
                anchors.rightMargin: root.wide ? 0 : -root.pad
                y: root.wide ? parent.height + root.pad - height : startY
                height: root.wide ? root.height * MonitorMetrics.tileTrendRatio : Math.max(0, (stack.valueOnTop ? parent.height + root.pad : value.y - root.zoomed.spacingXS) - startY)
                insetBottom: root.wide ? root.pad : Theme.outlineWidthFocused
            }
        }
    }

    // Wide tiles give the first extra its own meter and badge the rest; without room the badge takes all. Small tiles put
    // them above the value, or beside the name when that line doesn't fit.
    Component {
        id: meterBody

        Item {
            id: meter

            readonly property real room: height - header.height - root.zoomed.spacingS - value.height - mainMeter.height - column.spacing
            readonly property bool extraMeter: root.wide && root.extras.length > 0 && room >= (extraLabel.height + root.zoomed.barThicknessExtra + column.spacing * 2)
            readonly property bool extrasLine: root.sm && root.extras.length > 0 && room >= root.extrasLineHeight + column.spacing

            Header {
                id: header

                showBadge: root.wide || !meter.extrasLine
                keepName: root.sm
                badgeValues: meter.extraMeter ? root.extras.slice(1) : root.extras
            }

            // The trend takes the room between the header and the value, when there is a line's worth of it.
            Trend {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: header.bottom
                anchors.topMargin: root.zoomed.spacingXS
                anchors.bottom: column.top
                anchors.bottomMargin: root.zoomed.spacingXS
                visible: !!root.row.graph && root.hasTrend && height >= root.zoomed.iconSize
            }

            Column {
                id: column

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                spacing: root.zoomed.spacingS

                Extras {
                    id: extrasRow

                    visible: meter.extrasLine
                }

                Value {
                    id: value

                    width: parent.width
                }

                Meter {
                    id: mainMeter

                    thickness: root.big ? root.zoomed.meterThicknessBig : root.zoomed.meterThickness
                }

                Item {
                    width: parent.width
                    height: extraLabel.height
                    visible: meter.extraMeter

                    MonitorText {
                        id: extraLabel
                        halo: root.halo

                        anchors.left: parent.left
                        anchors.right: extraValue.left
                        anchors.rightMargin: root.zoomed.spacingS
                        text: root.extras[0]?.label ?? ""
                        font.pixelSize: root.zoomed.fontSizeSmall
                        color: root.mutedColor
                        horizontalAlignment: Text.AlignLeft
                        elide: Text.ElideRight
                    }

                    MonitorText {
                        id: extraValue
                        halo: root.halo

                        anchors.right: parent.right
                        text: root.missing ? "—" : (root.extras[0]?.text ?? "—")
                        font.pixelSize: root.zoomed.fontSizeSmall
                        font.weight: Theme.fontWeightMedium
                        color: root.contentColor
                    }
                }

                Meter {
                    visible: meter.extraMeter
                    fraction: root.missing ? 0 : Math.min(Math.max(root.extras[0]?.fraction ?? 0, 0), 1)
                    color: MonitorMetrics.levelColor(root.extras[0]?.level, root.accentColor)
                    thickness: root.zoomed.barThicknessExtra
                }
            }
        }
    }

    component Ring: DRingGauge {
        property real token: root.zoomed.ringSizeSmall
        property real room: token
        readonly property real textWidth: innerSize - strokeWidth * 2

        width: Math.min(token, room)
        height: width
        value: root.fraction
        trackGap: root.zoomed.spacingXS
        ringColor: root.levelColor
        trackColor: Theme.withAlpha(root.contentColor, Theme.stateLayerFocus)
        animated: MonitorMetrics.animationsEnabled
        animationDuration: MonitorMetrics.meterDuration
    }

    component RingValue: MonitorText {
        Accessible.ignored: true
        halo: root.halo
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.NoWrap
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: root.zoomed.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        color: root.contentColor
    }

    Component {
        id: ringSmallBody

        Item {
            id: ringSmall

            readonly property bool extrasBelow: root.extrasLine && height - root.zoomed.ringSizeSmall - name.height - column.spacing * 2 >= root.extrasLineHeight

            Column {
                id: column

                anchors.centerIn: parent
                width: parent.width
                spacing: root.zoomed.spacingXS

                Ring {
                    id: ring

                    anchors.horizontalCenter: parent.horizontalCenter
                    strokeWidth: root.zoomed.ringStrokeSmall
                    room: Math.min(column.width, ringSmall.height - nameRow.height - column.spacing - (extrasRow.visible ? root.extrasLineHeight + column.spacing : 0))

                    // Only the value inside a small ring: the name sits right below it.
                    RingValue {
                        anchors.centerIn: parent
                        width: ring.textWidth
                        text: root.shortValueText
                        font.pixelSize: root.zoomed.fontSizeLarge
                    }
                }

                // Extras without a line of their own sit beside the name; a reserved line keeps rings level across the row.
                Row {
                    id: nameRow

                    anchors.horizontalCenter: parent.horizontalCenter
                    height: Math.max(name.height, root.extrasLine && !ringSmall.extrasBelow ? root.extrasLineHeight : 0)
                    spacing: root.zoomed.spacingS

                    MonitorText {
                        id: name
                        halo: root.halo

                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(Math.ceil(implicitWidth), column.width - (inlineExtras.visible ? inlineExtras.width + nameRow.spacing : 0))
                        horizontalAlignment: Text.AlignHCenter
                        text: root.row.name ?? ""
                        Accessible.ignored: true
                        font.pixelSize: root.zoomed.fontSizeSmall
                        font.weight: Theme.fontWeightMedium
                        color: root.mutedColor
                        elide: Text.ElideRight
                    }

                    Extras {
                        id: inlineExtras

                        anchors.verticalCenter: parent.verticalCenter
                        available: column.width - Math.ceil(name.implicitWidth) - nameRow.spacing
                        visible: !ringSmall.extrasBelow && fit.count > 0
                    }
                }

                Extras {
                    id: extrasRow

                    anchors.horizontalCenter: parent.horizontalCenter
                    // Column skips items of zero width, and a reserved line has no extras of its own.
                    width: Math.max(1, implicitWidth)
                    height: root.extrasLineHeight
                    visible: ringSmall.extrasBelow
                }
            }
        }
    }

    Component {
        id: ringWideBody

        Item {
            Ring {
                id: ring

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                token: root.zoomed.ringSizeWide
                room: parent.height
                strokeWidth: root.zoomed.ringStrokeWide

                RingValue {
                    width: ring.textWidth
                    anchors.centerIn: parent
                    text: root.shortValueText
                    font.pixelSize: root.zoomed.fontSizeXLarge
                }
            }

            Column {
                anchors.left: ring.right
                anchors.leftMargin: root.zoomed.spacingL
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.zoomed.spacingXS

                MonitorText {
                    halo: root.halo
                    width: parent.width
                    text: root.row.name ?? ""
                    Accessible.ignored: true
                    font.pixelSize: root.zoomed.fontSizeMedium
                    font.weight: Theme.fontWeightMedium
                    color: root.contentColor
                    horizontalAlignment: Text.AlignLeft
                    elide: Text.ElideRight
                }

                Extras {
                    visible: root.extras.length > 0
                }

                MonitorText {
                    halo: root.halo
                    width: parent.width
                    text: root.main?.label ?? ""
                    font.pixelSize: root.zoomed.fontSizeSmall
                    color: root.mutedColor
                    horizontalAlignment: Text.AlignLeft
                    elide: Text.ElideRight
                    visible: text !== ""
                }
            }
        }
    }

    Component {
        id: ringBigBody

        Item {
            Header {
                id: header

                showBadge: true
            }

            Ring {
                id: ring

                anchors.horizontalCenter: parent.horizontalCenter
                y: header.height + (parent.height - header.height - height) / 2
                token: root.zoomed.ringSizeBig
                room: Math.min(parent.width, parent.height - header.height - root.zoomed.spacingS * 2)
                strokeWidth: root.zoomed.ringStrokeBig

                Column {
                    anchors.centerIn: parent
                    width: parent.width

                    RingValue {
                        width: ring.textWidth
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.valueText
                        font.pixelSize: root.zoomed.fontSizeDisplay
                    }

                    MonitorText {
                        halo: root.halo
                        width: ring.textWidth
                        anchors.horizontalCenter: parent.horizontalCenter
                        horizontalAlignment: Text.AlignHCenter
                        text: root.main?.label ?? ""
                        font.pixelSize: root.zoomed.fontSizeSmall
                        color: root.mutedColor
                    }
                }
            }
        }
    }

    Component {
        id: graphBody

        Item {
            id: graph

            readonly property var extra: root.extras[0] ?? null
            readonly property bool extraLine: root.big && (extra?.history?.length ?? 0) > 1 && extra.maximum === root.trend.maximum

            Header {
                id: header

                showBadge: root.wide
            }

            Value {
                id: value

                anchors.left: parent.left
                y: header.height + root.zoomed.spacingXS
                width: parent.width
            }

            Extras {
                id: extrasRow

                anchors.left: parent.left
                y: value.y + value.height + root.zoomed.spacingXXS
                height: root.extrasLineHeight
                visible: root.sm && root.extrasLine
            }

            Trend {
                readonly property real textBottom: (extrasRow.visible ? extrasRow.y + extrasRow.height : value.y + value.height) + root.zoomed.spacingS

                visible: root.hasTrend
                anchors.left: parent.left
                anchors.leftMargin: -root.pad
                anchors.right: parent.right
                anchors.rightMargin: -root.pad
                y: root.sm ? textBottom : Math.max(textBottom, root.height / 2 - root.pad)
                height: Math.max(0, parent.height + root.pad - y)
                secondaryValues: graph.extraLine ? graph.extra.history : (root.trend.secondaryValues ?? [])
                fillOpacity: Theme.tonalTintAlpha
                grid: root.big
            }
        }
    }
}
