import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import "../Common/TimezoneData.js" as TimezoneData

Item {
    id: root

    property bool vertical: false
    property bool live: visible && enabled
    property string displayMode: "both"
    property bool dateFirst: false
    property bool showTimezone: false
    property bool showSecondaryTime: false
    property int secondaryOffsetMins: 0
    property string secondaryTimezoneText: ""
    property real fontSize: Theme.fontSizeMedium
    property real availableWidth: fontSize * 2
    property color textColor: Theme.surfaceText
    property color dateColor: textColor
    property color separatorColor: Theme.outlineButton
    property bool segmented: false
    property var locale: I18n.locale()
    property date date: systemClock.date

    readonly property var _timeFormatOptions: ({
            "use24HourClock": SettingsData.use24HourClock,
            "showSeconds": SettingsData.showSeconds,
            "padHours12Hour": SettingsData.padHours12Hour,
            "showAmPm": SettingsData.showAmPm,
            "amText": locale?.amText ?? "AM",
            "pmText": locale?.pmText ?? "PM"
        })
    readonly property string timeText: date.toLocaleTimeString(locale, SettingsData.getEffectiveTimeFormat())
    readonly property string timezoneText: showTimezone ? timeZoneText() : ""
    readonly property string secondaryTimeText: showSecondary ? TimezoneData.formatTimeAtOffset(date, secondaryOffsetMins, _timeFormatOptions) : ""
    readonly property string dateText: date.toLocaleDateString(locale, SettingsData.getEffectiveDateFormat())
    readonly property var timeLines: vertical ? stackedTime() : [timeText]
    readonly property var secondaryTimeLines: showSecondary ? (vertical ? TimezoneData.stackedTimeAtOffset(date, secondaryOffsetMins, _timeFormatOptions) : [secondaryTimeText]) : []
    readonly property var dateLines: vertical ? stackedDate() : [dateText]
    readonly property bool showTime: displayMode !== "date"
    readonly property bool showSecondary: showTime && showSecondaryTime
    readonly property bool showDate: displayMode !== "time"
    readonly property bool showSlot2: showTime && (showSecondary || showDate)
    readonly property bool showSlot3: showTime && showSecondary && showDate
    readonly property bool split: segmented && !vertical && showSlot2
    readonly property var splitOffsets: {
        if (!split)
            return [];
        const offsets = [layout.x + separator1.x + separator1.width / 2];
        if (showSlot3)
            offsets.push(layout.x + separator2.x + separator2.width / 2);
        return offsets.sort((a, b) => a - b);
    }
    readonly property real splitOffset: splitOffsets.length > 0 ? splitOffsets[0] : 0

    implicitWidth: vertical ? availableWidth : layout.implicitWidth
    implicitHeight: layout.implicitHeight

    function pad(value) {
        return String(value).padStart(2, "0");
    }

    function timeZoneText() {
        return date.toLocaleTimeString(locale, "t").trim();
    }

    function stackedTime() {
        const hours = date.getHours();
        const lines = [pad(SettingsData.use24HourClock ? hours : (hours % 12 || 12)), pad(date.getMinutes())];
        if (SettingsData.showSeconds)
            lines.push(pad(date.getSeconds()));
        if (!SettingsData.use24HourClock && SettingsData.showAmPm)
            lines.push(hours >= 12 ? locale.pmText : locale.amText);
        return lines;
    }

    function stackedDate() {
        const format = locale.dateFormat(Locale.ShortFormat);
        const day = pad(date.getDate());
        const month = pad(date.getMonth() + 1);
        return format.indexOf("d") < format.indexOf("M") ? [day, month] : [month, day];
    }

    component StackedLines: Column {
        id: stack

        property var lines: []
        property color color: root.textColor

        width: root.vertical ? root.availableWidth : implicitWidth

        Repeater {
            model: stack.lines.length

            Row {
                id: line

                required property int index
                readonly property string text: stack.lines[index] ?? ""
                readonly property var cells: root.vertical ? (text.match(/\d|\D+/g) || []) : [text]

                anchors.horizontalCenter: parent.horizontalCenter
                LayoutMirroring.enabled: false

                Repeater {
                    model: line.cells.length

                    NumericText {
                        required property int index
                        text: line.cells[index] ?? ""
                        color: stack.color
                        font.pixelSize: root.fontSize
                    }
                }
            }
        }
    }

    component ClockSeparator: Item {
        width: root.vertical ? root.availableWidth : (root.split ? Theme.groupedListGap : dot.implicitWidth)
        height: root.vertical ? Theme.spacingM : root.fontSize

        DDivider {
            visible: root.vertical
            anchors.centerIn: parent
            width: parent.width * 0.6
            color: root.separatorColor
        }

        StyledText {
            id: dot
            visible: !root.vertical && !root.split
            anchors.centerIn: parent
            text: "•"
            color: root.separatorColor
            font.pixelSize: Theme.fontSizeSmall
        }
    }

    component TimeBlock: Grid {
        id: timeBlock

        property var lines: []
        property string zoneText: ""

        columns: root.vertical ? 1 : (zoneText.length > 0 ? 2 : 1)
        spacing: zoneText.length > 0 ? (root.vertical ? Theme.spacingXXS : Theme.spacingXS) : 0
        verticalItemAlignment: Grid.AlignVCenter
        horizontalItemAlignment: Grid.AlignHCenter

        StackedLines {
            lines: timeBlock.lines
        }

        StyledText {
            visible: timeBlock.zoneText.length > 0
            width: root.vertical ? root.availableWidth : implicitWidth
            text: timeBlock.zoneText
            color: Theme.surfaceVariantText
            font.pixelSize: Math.round(root.fontSize * 0.75)
            horizontalAlignment: root.vertical ? Text.AlignHCenter : Text.AlignLeft
            elide: root.vertical ? Text.ElideRight : Text.ElideNone
        }
    }

    Grid {
        id: layout

        anchors.centerIn: parent
        columns: root.vertical ? 1 : Math.max(1, layout.visibleChildren.length)
        spacing: root.vertical ? 0 : Theme.spacingS
        verticalItemAlignment: Grid.AlignVCenter

        Loader {
            sourceComponent: root.dateFirst && root.showDate || !root.showTime ? dateComponent : timeComponent
        }

        ClockSeparator {
            id: separator1
            visible: root.showSlot2
        }

        Loader {
            active: root.showSlot2
            visible: active
            sourceComponent: root.dateFirst && root.showDate ? timeComponent : (root.showSecondary ? secondaryTimeComponent : dateComponent)
        }

        ClockSeparator {
            id: separator2
            visible: root.showSlot3
        }

        Loader {
            active: root.showSlot3
            visible: active
            sourceComponent: root.dateFirst ? secondaryTimeComponent : dateComponent
        }
    }

    Component {
        id: timeComponent

        TimeBlock {
            lines: root.timeLines
            zoneText: root.timezoneText
        }
    }

    Component {
        id: secondaryTimeComponent

        TimeBlock {
            lines: root.secondaryTimeLines
            zoneText: root.secondaryTimezoneText
        }
    }

    Component {
        id: dateComponent

        StackedLines {
            lines: root.dateLines
            color: root.dateColor
        }
    }

    SystemClock {
        id: systemClock
        enabled: root.live
        precision: SettingsData.showSeconds ? SystemClock.Seconds : SystemClock.Minutes
    }

    Connections {
        target: SessionService
        function onSessionResumed() {
            systemClock.enabled = false;
            systemClock.enabled = Qt.binding(() => root.live);
        }
    }
}
