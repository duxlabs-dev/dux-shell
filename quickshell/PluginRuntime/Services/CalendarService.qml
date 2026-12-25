pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's CalendarService as a sandboxed plugin sees it, once the user let it read the
// calendar. Changing it is the shell's.
Singleton {
    id: root

    readonly property var d: Bridge.shared.CalendarService ?? ({})
    readonly property var eventsByDate: _dated(d.eventsByDate ?? {})
    readonly property bool calendarAvailable: d.calendarAvailable ?? false
    readonly property bool khalAvailable: true
    readonly property bool isLoading: d.isLoading ?? false

    // The dates cross as text.
    function _dated(days) {
        const out = {};
        for (const day in days) {
            out[day] = days[day].map(event => {
                const dates = {};
                for (const name of ["start", "end"]) {
                    if (typeof event[name] === "string")
                        dates[name] = new Date(event[name]);
                }
                return Object.assign({}, event, dates);
            });
        }
        return out;
    }

    function loadEvents(startDate, endDate) {
        Bridge.act("CalendarService", "loadEvents", [startDate.getTime(), endDate.getTime()]);
    }

    function getEventsForDate(date) {
        return eventsByDate[Qt.formatDate(date, "yyyy-MM-dd")] ?? [];
    }

    function hasEventsForDate(date) {
        return getEventsForDate(date).length > 0;
    }
}
