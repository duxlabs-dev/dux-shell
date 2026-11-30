pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.DCommon.Common
import qs.DCommon.Widgets

Item {
    id: root

    property var model: []
    property bool active: false
    property real topRadius: Theme.groupedListOuterRadius
    property real bottomRadius: Theme.groupedListOuterRadius
    property bool spread: false

    readonly property string layout: SettingsData.batteryPopoutDetailsLayout
    readonly property int count: model.length
    readonly property int columns: Math.max(1, count)

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    visible: count > 0
    implicitHeight: count === 0 ? 0 : body.implicitHeight

    Loader {
        id: body
        width: parent.width
        active: root.count > 0
        sourceComponent: root.layout === "compact" ? summaryComp : root.layout === "grid" ? gridComp : root.layout === "chips" ? chipsComp : listComp
    }

    Component {
        id: summaryComp

        FrameCard {
            id: summary

            readonly property real innerWidth: width - pad * 2
            readonly property real naturalWidth: measureRow.implicitWidth
            readonly property bool wrapped: root.count > 2 && naturalWidth > innerWidth
            readonly property int columns: wrapped ? 2 : root.columns
            readonly property bool cells: root.spread || wrapped

            height: summaryGrid.implicitHeight + pad * 2

            Row {
                id: measureRow
                visible: false
                spacing: BatteryPopoutMetrics.statsGap

                Repeater {
                    model: root.model

                    SummaryEntry {
                        required property var modelData

                        label: modelData.label
                        value: modelData.value
                        reserve: modelData.reserve ?? ""
                        iconName: modelData.icon
                        ratio: modelData.ratio ?? -1
                    }
                }
            }

            Column {
                id: summaryGrid
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: BatteryPopoutMetrics.innerGap

                Repeater {
                    model: Math.ceil(root.count / summary.columns)

                    Row {
                        required property int index

                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: summary.cells ? 0 : BatteryPopoutMetrics.statsGap

                        Repeater {
                            model: root.model.slice(parent.index * summary.columns, (parent.index + 1) * summary.columns)

                            SummaryEntry {
                                required property var modelData

                                width: summary.cells ? Math.floor(summary.innerWidth / summary.columns) : implicitWidth
                                label: modelData.label
                                value: modelData.value
                                iconName: modelData.icon
                                ratio: modelData.ratio ?? -1
                                bad: modelData.bad === true
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: gridComp

        Flow {
            spacing: Theme.groupedListGap

            Repeater {
                model: root.model

                BatteryTile {
                    id: tile

                    required property var modelData
                    required index

                    count: root.count
                    topRadius: Theme.cornerRadiusM
                    bottomRadius: Theme.cornerRadiusM
                    color: Theme.chipSurface
                    label: tile.modelData.label
                    value: tile.modelData.value
                    valueColor: root.tone(tile.modelData.bad, Theme.surfaceText)

                    leading: DIcon {
                        name: tile.modelData.icon
                        size: BatteryPopoutMetrics.iconLarge
                        color: root.tone(tile.modelData.bad, Theme.primary)
                    }
                }
            }
        }
    }

    Component {
        id: chipsComp

        FrameCard {
            height: chipFlow.implicitHeight + pad * 2

            BatteryChipFlow {
                id: chipFlow
                width: parent.width
                model: root.model

                delegate: BatteryChip {
                    id: chip

                    maximumWidth: chipFlow.chipMaxWidth

                    required property var modelData

                    value: chip.modelData.value
                    valueColor: root.tone(chip.modelData.bad, Theme.surfaceText)
                    Accessible.name: chip.modelData.label + ": " + chip.modelData.value

                    leading: DIcon {
                        name: chip.modelData.icon
                        size: BatteryPopoutMetrics.compactGlyph
                        color: root.tone(chip.modelData.bad, Theme.primary)
                    }
                }
            }
        }
    }

    Component {
        id: listComp

        Column {
            id: listColumn
            spacing: Theme.groupedListGap

            Repeater {
                model: root.model

                StatRow {
                    required property var modelData
                    required property int index

                    width: listColumn.width
                    label: modelData.label
                    value: modelData.value
                    iconName: modelData.icon
                    ratio: modelData.ratio ?? -1
                    bad: modelData.bad === true
                    radii: BatteryPopoutMetrics.cornerRadii(index, root.count, 1, root.topRadius, root.bottomRadius)
                }
            }
        }
    }

    component FrameCard: BatteryCard {
        restRadius: Theme.groupedListInnerRadius
        topLeftRadius: root.topRadius
        topRightRadius: root.topRadius
        bottomLeftRadius: root.bottomRadius
        bottomRightRadius: root.bottomRadius
    }

    function tone(bad, normal) {
        return bad === true ? Theme.error : normal;
    }

    component StatGlyph: DRingGauge {
        id: glyph
        property string iconName: ""
        property real ratio: -1
        property bool bad: false

        implicitWidth: BatteryPopoutMetrics.icon
        implicitHeight: implicitWidth
        value: ratio
        strokeWidth: Theme.outlineWidthFocused
        trackGap: Theme.spacingXXS
        ringColor: root.tone(bad, Theme.primary)
        animated: root.active

        DIcon {
            anchors.centerIn: parent
            name: glyph.iconName
            size: glyph.ratio >= 0 ? BatteryPopoutMetrics.iconInRing : BatteryPopoutMetrics.icon
            color: root.tone(glyph.bad, Theme.primary)
        }
    }

    component SummaryEntry: Item {
        id: entry
        property string label: ""
        property string value: ""
        // Widest value this stat can show, so a wrap decision does not flip when the value changes
        property string reserve: ""
        property string iconName: ""
        property real ratio: -1
        property bool bad: false

        readonly property real reserveWidth: reserve === "" ? 0 : Fonts.textWidth(valueText.font, reserve.replace(/\d/g, Fonts.widestDigit(valueText.font)))

        implicitWidth: entryGlyph.width + entryRow.spacing + Math.max(labelText.implicitWidth, valueText.implicitWidth, entry.reserveWidth)
        implicitHeight: entryRow.implicitHeight
        Accessible.role: Accessible.StaticText
        Accessible.name: label + ": " + value

        Row {
            id: entryRow
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: BatteryPopoutMetrics.innerGap

            StatGlyph {
                id: entryGlyph
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: BatteryPopoutMetrics.iconLarge
                iconName: entry.iconName
                ratio: entry.ratio
                bad: entry.bad
            }

            Column {
                readonly property real room: entry.width - entryGlyph.width - entryRow.spacing
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, room)

                StyledText {
                    id: labelText
                    width: Math.min(implicitWidth, parent.room)
                    text: entry.label
                    font.pixelSize: BatteryPopoutMetrics.fontSmall
                    color: Theme.onSurfaceVariant
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }

                StyledText {
                    id: valueText
                    width: Math.min(implicitWidth, parent.room)
                    text: entry.value
                    font.pixelSize: BatteryPopoutMetrics.fontMedium
                    font.weight: Theme.fontWeightMedium
                    font.features: {
                        "tnum": 1
                    }
                    color: root.tone(entry.bad, Theme.onSurface)
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }
        }
    }

    component StatRow: BatteryCard {
        id: row
        property string label: ""
        property string value: ""
        property string iconName: ""
        property real ratio: -1
        property bool bad: false
        property var radii

        pad: 0
        height: Math.max(BatteryPopoutMetrics.row, rowContent.implicitHeight + Theme.spacingXS * 2)
        restRadius: Theme.groupedListInnerRadius
        topLeftRadius: radii?.topLeft ?? restRadius
        topRightRadius: radii?.topRight ?? restRadius
        bottomLeftRadius: radii?.bottomLeft ?? restRadius
        bottomRightRadius: radii?.bottomRight ?? restRadius
        Accessible.role: Accessible.StaticText
        Accessible.name: label + ": " + value

        RowLayout {
            id: rowContent
            anchors.fill: parent
            anchors.topMargin: Theme.spacingXS
            anchors.bottomMargin: Theme.spacingXS
            spacing: BatteryPopoutMetrics.innerGap

            StatGlyph {
                iconName: row.iconName
                ratio: row.ratio
                bad: row.bad
            }

            StyledText {
                Layout.fillWidth: true
                text: row.label
                font.pixelSize: BatteryPopoutMetrics.fontMedium
                font.weight: Theme.fontWeightMedium
                color: Theme.onSurface
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }

            StyledText {
                text: row.value
                font.pixelSize: BatteryPopoutMetrics.fontMedium
                font.weight: Theme.fontWeightMedium
                font.features: {
                    "tnum": 1
                }
                color: root.tone(row.bad, Theme.onSurface)
                wrapMode: Text.NoWrap
            }
        }
    }
}
