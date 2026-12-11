import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/TimezoneData.js" as TimezoneData

Item {
    id: root

    property var parentModal: null

    readonly property string _systemDefaultLabel: I18n.tr("System default")
    readonly property var presetDateFormats: ["ddd d", "ddd MMM d", "MMM d", "M/d", "d/M", "ddd d MMM yyyy", "yyyy-MM-dd", "dddd, MMMM d"]
    property bool editingBarFormat: false
    property bool editingLockFormat: false

    readonly property var _zoneLabels: {
        const labels = {};
        for (const entry of TimezoneData.TIMEZONES)
            labels[entry.id] = entry.label;
        return labels;
    }

    function zoneLabel(id) {
        return _zoneLabels[id] || id.replace(/_/g, " ");
    }

    function utcOffsetText(date) {
        const minutes = -date.getTimezoneOffset();
        const sign = minutes < 0 ? "-" : "+";
        const abs = Math.abs(minutes);
        return "UTC" + sign + String(Math.floor(abs / 60)).padStart(2, "0") + ":" + String(abs % 60).padStart(2, "0");
    }

    Component.onCompleted: {
        TimeDateService.refCount++;
        TimeDateService.loadTimezones();
    }
    Component.onDestruction: TimeDateService.refCount--

    Connections {
        target: TimeDateService

        function onAvailableChanged() {
            TimeDateService.loadTimezones();
        }
    }

    property bool pickerOpen: false

    Loader {
        parent: root.parentModal?.dialogHostFor(root) ?? root
        anchors.fill: parent
        z: 100
        active: root.pickerOpen
        onLoaded: item.show(new Date())

        sourceComponent: SettingsDatePicker {
            dayNames: root._dayNames()
            weekStart: root.weekStartJs()
            onRejected: root.pickerOpen = false
            onApplied: value => {
                TimeDateService.setTime(value);
                root.pickerOpen = false;
            }
        }
    }

    SystemClock {
        id: clock
        precision: SystemClock.Seconds
    }

    function isCustomFormat(format) {
        return !!format && !presetDateFormats.includes(format);
    }

    function weekStartQt() {
        if (SettingsData.firstDayOfWeek < 0 || SettingsData.firstDayOfWeek >= 7)
            return Qt.locale().firstDayOfWeek;
        return SettingsData.firstDayOfWeek;
    }

    function weekStartJs() {
        return weekStartQt() % 7;
    }

    function _dayNames() {
        // Local noon on Sunday 1 March 2026 onwards; a UTC midnight is the day before west of UTC.
        return Array(7).fill(0).map((_, i) => new Date(2026, 2, 1 + i, 12, 0, 0).toLocaleDateString(I18n.locale(), "dddd")).map(d => d[0].toUpperCase() + d.slice(1));
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                tab: "time"
                tags: ["time", "date", "overview", "timezone"]
                settingKey: "timeOverview"
                iconName: "schedule"

                SettingsRow {
                    body: Row {
                        width: parent.width
                        spacing: Theme.spacingM

                        Column {
                            width: parent.width - zoneColumn.width - Theme.spacingM
                            spacing: Theme.spacingXXS

                            StyledText {
                                text: clock.date.toLocaleTimeString(I18n.locale(), SettingsData.use24HourClock ? "HH:mm:ss" : "h:mm:ss AP")
                                font.pixelSize: Theme.fontSizeXXLarge
                                color: Theme.surfaceText
                            }

                            StyledText {
                                text: clock.date.toLocaleDateString(I18n.locale(), Locale.LongFormat)
                                font.pixelSize: Theme.fontSizeMedium
                                color: Theme.surfaceVariantText
                            }
                        }

                        Column {
                            id: zoneColumn
                            spacing: Theme.spacingXXS

                            StyledText {
                                anchors.right: parent.right
                                text: TimeDateService.timezone ? root.zoneLabel(TimeDateService.timezone) : ""
                                font.pixelSize: Theme.fontSizeMedium
                                color: Theme.surfaceText
                            }

                            StyledText {
                                anchors.right: parent.right
                                text: root.utcOffsetText(clock.date) + " / " + clock.date.toLocaleTimeString(I18n.locale(), "t").trim()
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                            }
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "time"
                tags: ["time", "timezone", "ntp", "sync", "system"]
                title: I18n.tr("System")
                settingKey: "timeSystem"
                iconName: "dns"
                visible: TimeDateService.available

                SettingsToggleRow {
                    visible: TimeDateService.canNtp
                    tab: "time"
                    tags: ["time", "ntp", "sync", "automatic", "network"]
                    settingKey: "ntp"
                    text: I18n.tr("Set time automatically")
                    description: TimeDateService.ntpSynchronized ? I18n.tr("Synced with time server") : I18n.tr("Not synced")
                    checked: TimeDateService.ntp
                    enabled: !TimeDateService.busy
                    onToggled: checked => TimeDateService.setNtp(checked)
                }

                SettingsDropdownRow {
                    tab: "time"
                    tags: ["time", "timezone", "zone", "region", "city"]
                    settingKey: "timezone"
                    text: I18n.tr("Time zone")
                    enableFuzzySearch: true
                    enabled: !TimeDateService.busy
                    options: TimeDateService.timezones.map(id => root.zoneLabel(id))
                    currentValue: TimeDateService.timezone ? root.zoneLabel(TimeDateService.timezone) : ""
                    onValueChanged: value => {
                        const id = TimeDateService.timezones.find(z => root.zoneLabel(z) === value);
                        if (id && id !== TimeDateService.timezone)
                            TimeDateService.setTimezone(id);
                    }
                }

                SettingsRow {
                    tab: "time"
                    tags: ["time", "date", "manual", "set", "clock"]
                    settingKey: "manualTime"
                    title: I18n.tr("Set date and time manually")
                    subtitle: TimeDateService.ntp ? I18n.tr("Turn off automatic time to change manually") : ""
                    clickable: true
                    enabled: !TimeDateService.ntp && !TimeDateService.busy
                    onClicked: root.pickerOpen = true
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "time"
                tags: ["time", "clock", "format", "24hour"]
                title: I18n.tr("Time")
                settingKey: "timeFormat"
                iconName: "schedule"

                SettingsDropdownRow {
                    tab: "time"
                    tags: ["time", "24hour", "12hour", "format", "locale"]
                    settingKey: "clockFormat"
                    text: I18n.tr("Format", "noun, time or date format setting label")
                    readonly property var _sample: new Date(2000, 0, 1, 13, 0, 0)
                    readonly property string _twelve: Qt.formatTime(_sample, "h:mm AP")
                    readonly property string _twentyFour: Qt.formatTime(_sample, "HH:mm")
                    options: [I18n.tr("System default"), _twelve, _twentyFour]
                    currentValue: {
                        switch (SettingsData.clockFormat) {
                        case "12h":
                            return _twelve;
                        case "24h":
                            return _twentyFour;
                        default:
                            return I18n.tr("System default");
                        }
                    }
                    onValueChanged: value => {
                        if (value === _twelve) {
                            SettingsData.set("clockFormat", "12h");
                            return;
                        }
                        if (value === _twentyFour) {
                            SettingsData.set("clockFormat", "24h");
                            return;
                        }
                        SettingsData.set("clockFormat", "auto");
                    }
                }

                SettingsToggleRow {
                    tab: "time"
                    tags: ["time", "seconds", "clock"]
                    settingKey: "showSeconds"
                    text: I18n.tr("Show seconds")
                    checked: SettingsData.showSeconds
                    onToggled: checked => SettingsData.set("showSeconds", checked)
                }

                SettingsToggleRow {
                    enabled: !SettingsData.use24HourClock
                    tab: "time"
                    tags: ["time", "12hour", "format", "padding", "leading", "zero"]
                    settingKey: "padHours12Hour"
                    text: I18n.tr("Leading zero on hours")
                    checked: SettingsData.padHours12Hour
                    onToggled: checked => SettingsData.set("padHours12Hour", checked)
                }

                SettingsToggleRow {
                    enabled: !SettingsData.use24HourClock
                    tab: "time"
                    tags: ["time", "12hour", "format", "am", "pm", "meridiem"]
                    settingKey: "showAmPm"
                    text: I18n.tr("Show AM/PM")
                    checked: SettingsData.showAmPm
                    onToggled: checked => SettingsData.set("showAmPm", checked)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "time"
                tags: ["date", "format", "calendar"]
                title: I18n.tr("Date")
                settingKey: "dateFormat"
                iconName: "calendar_today"

                SettingsDropdownRow {
                    tab: "time"
                    tags: ["first", "day", "week"]
                    settingKey: "firstDayOfWeek"
                    text: I18n.tr("First day of week")
                    options: [root._systemDefaultLabel].concat(root._dayNames())
                    currentValue: {
                        if (SettingsData.firstDayOfWeek < 0 || SettingsData.firstDayOfWeek >= 7)
                            return root._systemDefaultLabel;
                        return root._dayNames()[root.weekStartJs()];
                    }
                    onValueChanged: value => {
                        if (value === root._systemDefaultLabel) {
                            SettingsData.set("firstDayOfWeek", -1);
                            return;
                        }
                        SettingsData.set("firstDayOfWeek", root._dayNames().indexOf(value));
                    }
                }

                SettingsDropdownRow {
                    tab: "time"
                    tags: ["date", "format", "topbar"]
                    settingKey: "clockDateFormat"
                    text: I18n.tr("Bar format")
                    description: I18n.tr("Preview: %1", "date format setting description, %1 is the current date formatted").arg(SettingsData.clockDateFormat ? new Date().toLocaleDateString(I18n.locale(), SettingsData.clockDateFormat) : new Date().toLocaleDateString(I18n.locale(), "ddd d"))
                    options: [I18n.tr("System default", "date format option"), I18n.tr("Day date", "date format option"), I18n.tr("Day month date", "date format option"), I18n.tr("Month date", "date format option"), I18n.tr("Numeric (M/D)", "date format option"), I18n.tr("Numeric (D/M)", "date format option"), I18n.tr("Full with year", "date format option"), I18n.tr("ISO date", "date format option"), I18n.tr("Full day & month", "date format option"), I18n.tr("Custom", "date format option") + "…"]
                    currentValue: {
                        if (!SettingsData.clockDateFormat || SettingsData.clockDateFormat.length === 0)
                            return I18n.tr("System default", "date format option");
                        const presets = [
                            {
                                "format": "ddd d",
                                "label": I18n.tr("Day date", "date format option")
                            },
                            {
                                "format": "ddd MMM d",
                                "label": I18n.tr("Day month date", "date format option")
                            },
                            {
                                "format": "MMM d",
                                "label": I18n.tr("Month date", "date format option")
                            },
                            {
                                "format": "M/d",
                                "label": I18n.tr("Numeric (M/D)", "date format option")
                            },
                            {
                                "format": "d/M",
                                "label": I18n.tr("Numeric (D/M)", "date format option")
                            },
                            {
                                "format": "ddd d MMM yyyy",
                                "label": I18n.tr("Full with year", "date format option")
                            },
                            {
                                "format": "yyyy-MM-dd",
                                "label": I18n.tr("ISO date", "date format option")
                            },
                            {
                                "format": "dddd, MMMM d",
                                "label": I18n.tr("Full day & month", "date format option")
                            }
                        ];
                        const match = presets.find(p => p.format === SettingsData.clockDateFormat);
                        return match ? match.label : I18n.tr("Custom") + ": " + SettingsData.clockDateFormat;
                    }
                    onValueChanged: value => {
                        const formatMap = {};
                        formatMap[I18n.tr("System default", "date format option")] = "";
                        formatMap[I18n.tr("Day date", "date format option")] = "ddd d";
                        formatMap[I18n.tr("Day month date", "date format option")] = "ddd MMM d";
                        formatMap[I18n.tr("Month date", "date format option")] = "MMM d";
                        formatMap[I18n.tr("Numeric (M/D)", "date format option")] = "M/d";
                        formatMap[I18n.tr("Numeric (D/M)", "date format option")] = "d/M";
                        formatMap[I18n.tr("Full with year", "date format option")] = "ddd d MMM yyyy";
                        formatMap[I18n.tr("ISO date", "date format option")] = "yyyy-MM-dd";
                        formatMap[I18n.tr("Full day & month", "date format option")] = "dddd, MMMM d";
                        root.editingBarFormat = value === I18n.tr("Custom", "date format option") + "…";
                        if (root.editingBarFormat)
                            return;
                        SettingsData.set("clockDateFormat", formatMap[value]);
                    }
                }

                DTextField {
                    id: customFormatInput
                    outlined: true
                    leftIconName: "calendar_today"
                    labelText: I18n.tr("Format")
                    visible: root.editingBarFormat || root.isCustomFormat(SettingsData.clockDateFormat)
                    placeholderText: I18n.tr("Enter custom top bar format (e.g., ddd MMM d)")
                    text: SettingsData.clockDateFormat
                    onTextChanged: {
                        if (visible && text)
                            SettingsData.set("clockDateFormat", text);
                    }
                }

                SettingsDropdownRow {
                    tab: "time"
                    tags: ["date", "format", "lock", "screen"]
                    settingKey: "lockDateFormat"
                    text: I18n.tr("Lock screen format")
                    description: I18n.tr("Preview: %1").arg(SettingsData.lockDateFormat ? new Date().toLocaleDateString(I18n.locale(), SettingsData.lockDateFormat) : new Date().toLocaleDateString(I18n.locale(), Locale.LongFormat))
                    options: [I18n.tr("System default", "date format option"), I18n.tr("Day date", "date format option"), I18n.tr("Day month date", "date format option"), I18n.tr("Month date", "date format option"), I18n.tr("Numeric (M/D)", "date format option"), I18n.tr("Numeric (D/M)", "date format option"), I18n.tr("Full with year", "date format option"), I18n.tr("ISO date", "date format option"), I18n.tr("Full day & month", "date format option"), I18n.tr("Custom", "date format option") + "…"]
                    currentValue: {
                        if (!SettingsData.lockDateFormat || SettingsData.lockDateFormat.length === 0)
                            return I18n.tr("System default", "date format option");
                        const presets = [
                            {
                                "format": "ddd d",
                                "label": I18n.tr("Day date", "date format option")
                            },
                            {
                                "format": "ddd MMM d",
                                "label": I18n.tr("Day month date", "date format option")
                            },
                            {
                                "format": "MMM d",
                                "label": I18n.tr("Month date", "date format option")
                            },
                            {
                                "format": "M/d",
                                "label": I18n.tr("Numeric (M/D)", "date format option")
                            },
                            {
                                "format": "d/M",
                                "label": I18n.tr("Numeric (D/M)", "date format option")
                            },
                            {
                                "format": "ddd d MMM yyyy",
                                "label": I18n.tr("Full with year", "date format option")
                            },
                            {
                                "format": "yyyy-MM-dd",
                                "label": I18n.tr("ISO date", "date format option")
                            },
                            {
                                "format": "dddd, MMMM d",
                                "label": I18n.tr("Full day & month", "date format option")
                            }
                        ];
                        const match = presets.find(p => p.format === SettingsData.lockDateFormat);
                        return match ? match.label : I18n.tr("Custom") + ": " + SettingsData.lockDateFormat;
                    }
                    onValueChanged: value => {
                        const formatMap = {};
                        formatMap[I18n.tr("System default", "date format option")] = "";
                        formatMap[I18n.tr("Day date", "date format option")] = "ddd d";
                        formatMap[I18n.tr("Day month date", "date format option")] = "ddd MMM d";
                        formatMap[I18n.tr("Month date", "date format option")] = "MMM d";
                        formatMap[I18n.tr("Numeric (M/D)", "date format option")] = "M/d";
                        formatMap[I18n.tr("Numeric (D/M)", "date format option")] = "d/M";
                        formatMap[I18n.tr("Full with year", "date format option")] = "ddd d MMM yyyy";
                        formatMap[I18n.tr("ISO date", "date format option")] = "yyyy-MM-dd";
                        formatMap[I18n.tr("Full day & month", "date format option")] = "dddd, MMMM d";
                        root.editingLockFormat = value === I18n.tr("Custom", "date format option") + "…";
                        if (root.editingLockFormat)
                            return;
                        SettingsData.set("lockDateFormat", formatMap[value]);
                    }
                }

                DTextField {
                    id: customLockFormatInput
                    outlined: true
                    leftIconName: "calendar_today"
                    labelText: I18n.tr("Format")
                    visible: root.editingLockFormat || root.isCustomFormat(SettingsData.lockDateFormat)
                    placeholderText: I18n.tr("Enter custom lock screen format (e.g., dddd, MMMM d)")
                    text: SettingsData.lockDateFormat
                    onTextChanged: {
                        if (visible && text)
                            SettingsData.set("lockDateFormat", text);
                    }
                }

                SettingsRow {
                    visible: customFormatInput.visible || customLockFormatInput.visible
                    body: Column {
                        width: parent.width
                        spacing: Theme.spacingXS

                        StyledText {
                            text: I18n.tr("Format legend")
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.primary
                            font.weight: Theme.fontWeightMedium
                        }

                        Grid {
                            id: formatLegend

                            readonly property string day: I18n.tr("Day", "date format legend, calendar day")
                            readonly property string month: I18n.tr("Month", "date format legend, calendar month")
                            readonly property string year: I18n.tr("Year", "date format legend, calendar year")
                            readonly property string thisYear: new Date().getFullYear().toString()
                            readonly property var entries: [["d", day, "1-31"], ["dd", day, "01-31"], ["ddd", day, I18n.locale().dayName(1, Locale.ShortFormat)], ["dddd", day, I18n.locale().dayName(1, Locale.LongFormat)], ["M", month, "1-12"], ["MM", month, "01-12"], ["MMM", month, I18n.locale().monthName(0, Locale.ShortFormat)], ["MMMM", month, I18n.locale().monthName(0, Locale.LongFormat)], ["yy", year, thisYear.slice(-2)], ["yyyy", year, thisYear]]

                            width: parent.width
                            columns: 2
                            rows: 5
                            flow: Grid.TopToBottom
                            columnSpacing: Theme.spacingL
                            rowSpacing: Theme.spacingXXS

                            Repeater {
                                model: formatLegend.entries

                                StyledText {
                                    required property var modelData

                                    width: (formatLegend.width - formatLegend.columnSpacing) / 2
                                    text: "• %1 - %2 (%3)".arg(modelData[0]).arg(modelData[1]).arg(modelData[2])
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
