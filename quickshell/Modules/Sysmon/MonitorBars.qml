pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets
import qs.Modules.ProcessList
import qs.Modules.Sysmon

Item {
    id: root

    property var rows: []
    property bool barNames: false
    property color accentColor: Theme.primary
    property color contentColor: Theme.surfaceText
    property color mutedColor: Theme.surfaceVariantText
    property bool halo: false
    property bool vertical: false
    property color tileColor: "transparent"
    property real tileRadius: Theme.cornerRadiusL
    // "tiles", "brackets" or "grouped"; anything else renders as tiles.
    property string style: "tiles"
    readonly property bool brackets: style === "brackets"
    readonly property bool grouped: style === "grouped"
    readonly property bool tiled: !brackets && !grouped
    required property MonitorZoom zoomed
    readonly property real tilePad: !tiled ? 0 : vertical ? zoomed.spacingS : zoomed.spacingM
    readonly property string idleText: I18n.tr("Idle", "device state")
    readonly property int count: rows.length

    readonly property bool lineIcons: grouped || rows.some(r => MonitorMetrics.shownEntries(r).some((e, i) => showsLineIcon(r, e, i)))
    readonly property real lineIconSize: grouped ? zoomed.iconSizeSmall : zoomed.markerSize
    // Grouped puts the device icon (and name) at the start of the first line and indents the rest by as much.
    readonly property real leadWidth: lineIconSize + (barNames ? zoomed.spacingS + zoomed.barNameWidth : 0)
    readonly property real columnWidth: Math.max(shortProbe.reservedWidth, lineIcons ? lineIconSize : 0, zoomed.barWidth)
    // Only the gaps follow the font scale, so larger values don't crowd while bars and icons keep their size.
    readonly property real columnGap: zoomed.spacingXS * Theme.fontScale
    readonly property real looseGap: zoomed.spacingS * Theme.fontScale
    property real availableHeight: Infinity
    // A single value's group is two lines tall, unless the stack then needs columns.
    readonly property bool tight: !grouped && !vertical && stackHeight(2, zoomed.spacingS, tilePad, looseGap) > availableHeight
    readonly property int minLines: grouped || tight ? 1 : 2
    readonly property real lineGap: tight ? zoomed.spacingXS : zoomed.spacingS
    readonly property bool shortValues: vertical || !brackets
    readonly property real lineHeight: Math.max(fullProbe.implicitHeight, lineIcons ? lineIconSize : 0)
    readonly property real columnHeight: shortProbe.implicitHeight + zoomed.barThickness + zoomed.spacingXS + (lineIcons ? lineIconSize + zoomed.spacingXS : 0)

    property int columns: 1
    readonly property real minGap: tight && tiled ? columnGap : looseGap
    readonly property real tilePadY: tight ? Math.min(tilePad, zoomed.spacingXS) : tilePad
    readonly property bool built: groups.built
    readonly property real groupWidth: largest("implicitWidth")
    readonly property real groupHeight: largest("implicitHeight")
    readonly property real stackLength: {
        void groups.revision;
        let s = Math.max(0, count - 1) * minGap;
        for (let i = 0; i < groups.count; i++)
            s += groups.itemAt(i)?.[vertical ? "implicitWidth" : "implicitHeight"] ?? 0;
        return s;
    }
    readonly property bool wrapped: !vertical && columns > 1
    readonly property int slots: wrapped ? Math.ceil(count / columns) : count
    readonly property real mainLength: wrapped ? slots * groupHeight + (slots - 1) * minGap : stackLength
    readonly property real spare: Math.max(0, (vertical ? width : height) - mainLength)
    // Framed groups grow to fill the box; bare ones stay packed and centered.
    readonly property real share: tiled ? spare / Math.max(1, slots) : 0

    function stackHeight(minLines, gap, pad, groupGap) {
        let s = Math.max(0, count - 1) * groupGap;
        for (const r of rows) {
            const n = Math.max(MonitorMetrics.shownEntries(r).length, minLines);
            s += Math.max(n * lineHeight + (n - 1) * gap, zoomed.iconSizeSmall) + pad * 2;
        }
        return s;
    }

    // The main line's bar takes its icon's room, except for a short clock, whose bare number needs the icon as its unit.
    function showsLineIcon(row, entry, index) {
        return index > 0 || (shortValues && entry?.kind === "clock" && row?.asleep !== true);
    }

    function largest(prop) {
        void groups.revision;
        let v = 0;
        for (let i = 0; i < groups.count; i++)
            v = Math.max(v, groups.itemAt(i)?.[prop] ?? 0);
        return v;
    }

    implicitWidth: vertical ? stackLength : columns * groupWidth + (columns - 1) * minGap
    implicitHeight: vertical ? groupHeight : mainLength

    NumericText {
        id: shortProbe
        visible: false
        text: ""
        reserveText: MonitorMetrics.widestReserve(root.rows, true)
        font.pixelSize: root.zoomed.fontSizeMedium
        font.weight: Theme.fontWeightMedium
    }

    NumericText {
        id: fullProbe
        visible: false
        text: ""
        reserveText: MonitorMetrics.widestReserve(root.rows, false)
        font.pixelSize: root.zoomed.fontSizeMedium
        font.weight: Theme.fontWeightMedium
    }

    MonitorText {
        id: idleProbe
        visible: false
        text: root.idleText
        font.pixelSize: root.zoomed.fontSizeMedium
        font.weight: Theme.fontWeightMedium
    }

    component Track: MonitorTrack {
        required property BarLine owner

        fraction: owner.fraction
        fillColor: owner.color
        primary: owner.index === 0
        vertical: root.vertical
        color: Theme.withAlpha(root.contentColor, Theme.stateLayerFocus)
    }

    component LineIcon: DeviceIcon {
        required property BarLine owner

        visible: root.showsLineIcon(owner.row, owner.entry, owner.index)
        name: owner.entry.icon ?? ""
        size: root.lineIconSize
        color: root.mutedColor
    }

    component Value: NumericText {
        required property BarLine owner

        style: root.halo ? Text.Outline : Text.Normal
        styleColor: Theme.surface
        text: owner.valueText
        font.pixelSize: shortProbe.font.pixelSize
        font.weight: Theme.fontWeightMedium
        color: owner.asleep ? root.mutedColor : root.contentColor
    }

    component BarLine: Item {
        id: line

        required property var row
        required property var entry
        required property int index

        readonly property bool asleep: row.asleep === true
        readonly property color color: MonitorMetrics.levelColor(entry?.level, root.accentColor)
        readonly property real fraction: asleep ? 0 : Math.min(Math.max(entry.fraction ?? 0, 0), 1)
        readonly property string valueText: asleep ? root.idleText : root.shortValues ? (entry.shortText ?? entry.text ?? "—") : (entry.text ?? "—")

        implicitWidth: root.vertical ? root.columnWidth : horizontalLine.implicitWidth
        implicitHeight: root.vertical ? root.columnHeight : root.lineHeight
        Accessible.role: Accessible.StaticText
        Accessible.name: (row.name ?? "") + " " + (entry.label ?? "") + " " + valueText

        ColumnLayout {
            id: verticalColumn
            anchors.fill: parent
            visible: root.vertical
            spacing: root.zoomed.spacingXS

            Value {
                owner: line
                Layout.alignment: Qt.AlignHCenter
            }

            Track {
                owner: line
                Layout.alignment: Qt.AlignHCenter
                Layout.fillHeight: true
                Layout.preferredWidth: root.zoomed.barWidth
                Layout.minimumHeight: root.zoomed.barThickness
            }

            LineIcon {
                owner: line
                Layout.alignment: Qt.AlignHCenter
            }
        }

        RowLayout {
            id: horizontalLine
            anchors.fill: parent
            visible: !root.vertical
            spacing: root.zoomed.spacingS

            Item {
                visible: root.grouped
                Layout.fillHeight: true
                Layout.preferredWidth: root.leadWidth

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    visible: line.index === 0
                    spacing: root.zoomed.spacingS

                    GroupIcon {
                        row: line.row
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    GroupName {
                        row: line.row
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.zoomed.barNameWidth
                        color: root.contentColor
                        font.weight: Theme.fontWeightMedium
                    }
                }
            }

            LineIcon {
                owner: line
                Layout.alignment: Qt.AlignVCenter
            }

            Track {
                owner: line
                Layout.fillWidth: true
                Layout.minimumWidth: root.zoomed.barThickness * 2
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredHeight: root.zoomed.barWidth
            }

            Value {
                owner: line
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: reservedWidth
                reserveText: root.shortValues ? shortProbe.reserveText : fullProbe.reserveText
                horizontalAlignment: Text.AlignRight
            }
        }
    }

    component Bracket: Item {
        clip: true
        opacity: MonitorMetrics.bracketOpacity

        Rectangle {
            readonly property real r: root.zoomed.bracketDepth

            x: root.vertical || !I18n.isRtl ? 0 : -r
            y: root.vertical ? -r : 0
            width: parent.width + (root.vertical ? 0 : r)
            height: parent.height + (root.vertical ? r : 0)
            radius: r
            color: "transparent"
            border.width: root.zoomed.bracketStroke
            border.color: root.mutedColor
        }
    }

    component GroupIcon: DeviceIcon {
        required property var row

        name: row.icon ?? ""
        size: root.zoomed.iconSizeSmall
        color: root.mutedColor
    }

    component GroupName: MonitorText {
        required property var row

        visible: root.barNames
        halo: root.halo
        text: row.name ?? ""
        color: root.mutedColor
        font.pixelSize: root.zoomed.fontSizeSmall
        elide: Text.ElideRight
    }

    component Group: Item {
        id: group

        required property var row

        readonly property var entries: MonitorMetrics.shownEntries(row)
        readonly property real pad: root.tilePad
        readonly property real padY: root.vertical ? pad : root.tilePadY
        readonly property bool built: (root.vertical ? verticalLines : horizontalLines).built
        // Upright Grouped centers the device icon, name and Idle on the first column.
        readonly property real headWidth: Math.max(root.columnWidth, foot.implicitWidth, row.asleep ? idleProbe.implicitWidth : 0)

        implicitWidth: (root.vertical ? verticalGroup.implicitWidth : horizontalGroup.implicitWidth) + pad * 2
        implicitHeight: (root.vertical ? verticalGroup.implicitHeight : horizontalGroup.implicitHeight) + padY * 2

        Rectangle {
            anchors.fill: parent
            visible: root.tiled
            radius: root.zoomed.radius(root.tileRadius)
            color: root.tileColor
        }

        ColumnLayout {
            id: verticalGroup
            anchors.fill: parent
            anchors.margins: group.pad
            visible: root.vertical
            spacing: root.zoomed.spacingXS

            RowLayout {
                Layout.alignment: root.grouped ? Qt.AlignLeft : Qt.AlignHCenter
                Layout.fillHeight: true
                spacing: 0

                Item {
                    visible: root.grouped
                    Layout.preferredWidth: (group.headWidth - root.columnWidth) / 2
                }

                Item {
                    Layout.fillHeight: true
                    implicitWidth: Math.max(columns.implicitWidth, !root.grouped && group.row.asleep ? idleProbe.implicitWidth : 0)
                    implicitHeight: root.columnHeight

                    Row {
                        id: columns
                        anchors.horizontalCenter: parent.horizontalCenter
                        height: parent.height
                        spacing: root.columnGap

                        MonitorRepeater {
                            id: verticalLines

                            model: root.vertical ? group.entries.length : 0

                            BarLine {
                                height: columns.height
                                row: group.row
                                entry: group.entries[index] ?? ({})
                            }
                        }
                    }
                }
            }

            Bracket {
                visible: root.brackets && group.entries.length > 1
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: columns.implicitWidth - root.zoomed.spacingXXS * 2
                Layout.preferredHeight: root.zoomed.bracketDepth
            }

            ColumnLayout {
                id: foot
                Layout.alignment: root.grouped ? Qt.AlignLeft : Qt.AlignHCenter
                Layout.preferredWidth: root.grouped ? group.headWidth : -1
                spacing: root.zoomed.spacingXS

                GroupIcon {
                    row: group.row
                    Layout.alignment: Qt.AlignHCenter
                }

                GroupName {
                    row: group.row
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Math.min(implicitWidth, root.zoomed.barNameWidth)
                }
            }
        }

        RowLayout {
            id: horizontalGroup
            anchors.fill: parent
            anchors.leftMargin: group.pad
            anchors.rightMargin: group.pad
            anchors.topMargin: group.padY
            anchors.bottomMargin: group.padY
            visible: !root.vertical
            spacing: root.zoomed.spacingS

            GroupIcon {
                row: group.row
                visible: !root.grouped
                Layout.alignment: Qt.AlignVCenter
            }

            GroupName {
                row: group.row
                visible: !root.grouped && root.barNames
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: root.zoomed.barNameWidth
                color: root.contentColor
                font.weight: Theme.fontWeightMedium
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredHeight: Math.max(lines.implicitHeight, root.lineHeight * root.minLines + root.lineGap * (root.minLines - 1))
                spacing: root.zoomed.spacingS

                Bracket {
                    visible: root.brackets && group.entries.length > 1
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.zoomed.bracketDepth
                }

                ColumnLayout {
                    id: lines
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: root.lineGap

                    MonitorRepeater {
                        id: horizontalLines

                        model: root.vertical ? 0 : group.entries.length

                        BarLine {
                            Layout.fillWidth: true
                            row: group.row
                            entry: group.entries[index] ?? ({})
                        }
                    }
                }
            }
        }
    }

    Grid {
        anchors.centerIn: parent
        columns: root.vertical ? Math.max(1, root.count) : Math.max(1, root.columns)
        rowSpacing: root.vertical ? 0 : root.minGap
        columnSpacing: root.minGap

        MonitorRepeater {
            id: groups

            model: root.count

            Group {
                required property int index

                width: root.vertical ? implicitWidth + root.share : root.wrapped ? (root.width - (root.columns - 1) * root.minGap) / root.columns : root.width
                height: root.vertical ? root.height : (root.wrapped ? root.groupHeight : implicitHeight) + root.share
                row: root.rows[index] ?? ({})
            }
        }
    }
}
