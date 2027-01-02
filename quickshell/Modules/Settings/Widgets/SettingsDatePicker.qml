pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets

DDialog {
    id: root

    property date displayMonth: new Date()
    property date selectedDate: new Date()
    property int hour: 0
    property int minute: 0
    property var dayNames: []
    property int weekStart: 0

    signal applied(date value)

    embedded: false
    opened: false
    maximumWidth: Theme.fontSizeMedium * 30
    surfaceColor: Theme.hostSurface
    title: I18n.tr("Set date and time", "dialog title, manually set the system date and time")
    onAccepted: apply()

    function show(initial) {
        selectedDate = initial;
        displayMonth = new Date(initial.getFullYear(), initial.getMonth(), 1, 12);
        hour = initial.getHours();
        minute = initial.getMinutes();
        opened = true;
        forceActiveFocus();
    }

    function apply() {
        const d = selectedDate;
        applied(new Date(d.getFullYear(), d.getMonth(), d.getDate(), hour, minute, 0));
    }

    function shiftMonth(delta) {
        displayMonth = new Date(displayMonth.getFullYear(), displayMonth.getMonth() + delta, 1, 12);
    }

    function timeText() {
        const m = (minute < 10 ? "0" : "") + minute;
        if (SettingsData.use24HourClock)
            return (hour < 10 ? "0" : "") + hour + ":" + m;
        return (hour % 12 || 12) + ":" + m + " " + (hour >= 12 ? I18n.tr("PM", "12 hour clock suffix after noon in time setting") : I18n.tr("AM", "12 hour clock suffix before noon in time setting"));
    }

    actions: [
        DButton {
            text: I18n.tr("Cancel", "button, closes the date and time dialog without changes")
            variant: "text"
            onClicked: root.rejected()
        },
        DButton {
            text: I18n.tr("Apply", "verb, button that applies the chosen date and time")
            onClicked: root.apply()
        }
    ]

    Rectangle {
        width: parent.width
        height: Theme.fontSizeXXLarge * 2
        radius: Theme.cornerRadius
        color: Theme.primaryContainer
        Accessible.role: Accessible.Button
        Accessible.name: I18n.tr("Set time", "accessible name of the button that opens the time picker")

        StyledText {
            anchors.centerIn: parent
            text: root.timeText()
            font.pixelSize: Theme.fontSizeXXLarge
            color: Theme.onPrimaryContainer
        }

        StateLayer {
            anchors.fill: parent
            cornerRadius: parent.radius
            stateColor: Theme.onPrimaryContainer
            onClicked: {
                timePicker.hour = root.hour;
                timePicker.minute = root.minute;
                timePicker.open();
            }
        }
    }

    Row {
        width: parent.width
        spacing: Theme.spacingS

        DIconButton {
            id: prevButton
            iconName: "chevron_left"
            Accessible.name: I18n.tr("Previous month", "accessible name, date picker arrow button")
            onClicked: root.shiftMonth(-1)
        }

        StyledText {
            width: parent.width - prevButton.width - nextButton.width - parent.spacing * 2
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            text: root.displayMonth.toLocaleDateString(I18n.locale(), "MMMM yyyy")
            font.pixelSize: Theme.fontSizeLarge
            color: Theme.surfaceText
        }

        DIconButton {
            id: nextButton
            iconName: "chevron_right"
            Accessible.name: I18n.tr("Next month", "accessible name, date picker arrow button")
            onClicked: root.shiftMonth(1)
        }
    }

    DMonthGrid {
        width: parent.width
        height: width * 0.75
        displayDate: root.displayMonth
        selectedDate: root.selectedDate
        firstDayOfWeek: root.weekStart
        dayNames: root.dayNames
        onDayClicked: date => root.selectedDate = date
    }

    DTimePicker {
        id: timePicker
        parent: root
        is24Hour: SettingsData.use24HourClock
        onAccepted: (h, m) => {
            root.hour = h;
            root.minute = m;
        }
    }
}
