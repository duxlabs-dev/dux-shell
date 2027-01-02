import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null

    SettingsPage {
        SettingsDeferred {
            SettingsCard {
                tab: "calendar"
                title: I18n.tr("Calendar", "settings section title for calendar backend and tasks")
                settingKey: "calendarSettings"
                iconName: "event"
                tags: ["calendar", "backend", "tasks", "events"]

                SettingsDropdownRow {
                    tab: "calendar"
                    tags: ["calendar", "backend", "daemon", "khal", "dankcalendar", "events"]
                    settingKey: "calendarBackend"
                    text: I18n.tr("Calendar backend")
                    readonly property var _backendValues: ["auto", "khal", "dankcal"]
                    readonly property var _backendLabels: [I18n.tr("Auto", "calendar backend option"), "khal", I18n.tr("Dux Calendar", "calendar backend option")]
                    options: _backendLabels
                    currentValue: _backendLabels[Math.max(0, _backendValues.indexOf(SettingsData.calendarBackend))]
                    onValueChanged: value => {
                        const idx = _backendLabels.indexOf(value);
                        if (idx < 0)
                            return;
                        SettingsData.set("calendarBackend", _backendValues[idx]);
                    }
                }

                SettingsDropdownRow {
                    tab: "calendar"
                    tags: ["calendar", "tasks", "list", "default", "caldav", "todo"]
                    settingKey: "defaultTaskCalendarId"
                    visible: CalendarService.isDankActive && _taskLists.length > 0 // search: SettingsData.calendarBackend !== "khal"
                    text: I18n.tr("Default task list")
                    readonly property var _taskLists: (CalendarService.calendars || []).filter(c => c.holdsTasks && !c.readOnly && !c.hidden)
                    readonly property var _labels: [I18n.tr("Auto", "default task list option, picks automatically")].concat(_taskLists.map(c => c.name))
                    options: _labels
                    currentValue: {
                        const idx = _taskLists.findIndex(c => c.id === SettingsData.defaultTaskCalendarId);
                        return idx >= 0 ? _labels[idx + 1] : I18n.tr("Auto", "default task list option, picks automatically");
                    }
                    onValueChanged: value => {
                        const idx = _labels.indexOf(value);
                        SettingsData.set("defaultTaskCalendarId", idx > 0 ? _taskLists[idx - 1].id : "");
                    }
                }
            }
        }
    }
}
