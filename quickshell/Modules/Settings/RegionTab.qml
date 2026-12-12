import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null
    readonly property string _systemDefaultLabel: I18n.tr("System default")
    readonly property string _defaultLabel: I18n.tr("Default")

    function _localeDisplayName(localeCode) {
        if (!I18n.presentLocales[localeCode])
            return;
        const nativeName = I18n.presentLocales[localeCode].nativeLanguageName;
        return nativeName[0].toUpperCase() + nativeName.slice(1);
    }

    function _allLocaleOptions() {
        return [_systemDefaultLabel].concat(Object.keys(I18n.presentLocales).map(_localeDisplayName));
    }

    function _codeForDisplayName(displayName) {
        if (displayName === _systemDefaultLabel)
            return "";
        for (const code of Object.keys(I18n.presentLocales)) {
            if (_localeDisplayName(code) === displayName)
                return code;
        }
        return "";
    }

    function _dayNames() {
        // Local noon on Sunday 1 March 2026 onwards; a UTC midnight is the day before west of UTC.
        return Array(7).fill(0).map((_, i) => new Date(2026, 2, 1 + i, 12, 0, 0).toLocaleDateString(I18n.locale(), "dddd")).map(d => d[0].toUpperCase() + d.slice(1));
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                tab: "region"
                tags: ["location", "city", "coordinates", "auto", "gps", "ip", "weather", "night", "sunrise", "sunset"]
                settingKey: "regionLocation"
                title: I18n.tr("Location")
                iconName: "location_on"

                SettingsLocationPicker {
                    autoDetect: SessionData.regionLocationAuto
                    name: SessionData.regionLocationName
                    latitude: SessionData.regionLatitude
                    longitude: SessionData.regionLongitude
                    onAutoToggled: checked => SessionData.set("regionLocationAuto", checked)
                    onPicked: (name, lat, lon) => SessionData.setRegionLocation(name, lat, lon)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "region"
                tags: ["locale", "language", "format", "date", "time", "units"]
                settingKey: "shellFormat"
                title: I18n.tr("Shell format")
                iconName: "globe"

                SettingsDropdownRow {
                    tab: "region"
                    tags: ["locale", "language", "country", "translation"]
                    settingKey: "locale"
                    text: I18n.tr("Language", "interface language dropdown label")
                    options: root._allLocaleOptions()
                    enableFuzzySearch: true

                    Component.onCompleted: {
                        currentValue = SessionData.locale ? root._localeDisplayName(SessionData.locale) : root._systemDefaultLabel;
                    }

                    onValueChanged: value => {
                        SessionData.set("locale", root._codeForDisplayName(value));
                    }
                }

                SettingsDropdownRow {
                    tab: "region"
                    tags: ["first", "day", "week", "calendar"]
                    settingKey: "firstDayOfWeek"
                    text: I18n.tr("First day of week")
                    options: [root._systemDefaultLabel].concat(root._dayNames())
                    currentValue: {
                        if (SettingsData.firstDayOfWeek < 0 || SettingsData.firstDayOfWeek >= 7)
                            return root._systemDefaultLabel;
                        return root._dayNames()[SettingsData.weekStart];
                    }
                    onValueChanged: value => {
                        if (value === root._systemDefaultLabel) {
                            SettingsData.set("firstDayOfWeek", -1);
                            return;
                        }
                        SettingsData.set("firstDayOfWeek", root._dayNames().indexOf(value));
                    }
                }

                SettingsDateFormatRow {
                    tab: "region"
                    tags: ["date", "format", "calendar", "clock"]
                    settingKey: "dateFormat"
                    text: I18n.tr("Date format")
                    description: format ? preview : I18n.tr("Each clock uses its own format")
                    format: SettingsData.dateFormat
                    placeholderText: "ddd, MMM d"
                    onFormatPicked: format => SettingsData.set("dateFormat", format)
                }

                SettingsDropdownRow {
                    tab: "region"
                    tags: ["time", "24hour", "12hour", "format", "locale", "clock"]
                    settingKey: "clockFormat"
                    text: I18n.tr("Time format")
                    readonly property var _sample: new Date(2000, 0, 1, 13, 0, 0)
                    readonly property string _twelve: Qt.formatTime(_sample, "h:mm AP")
                    readonly property string _twentyFour: Qt.formatTime(_sample, "HH:mm")
                    options: [root._systemDefaultLabel, _twelve, _twentyFour]
                    currentValue: {
                        switch (SettingsData.clockFormat) {
                        case "12h":
                            return _twelve;
                        case "24h":
                            return _twentyFour;
                        default:
                            return root._systemDefaultLabel;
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
                    tab: "region"
                    tags: ["time", "seconds", "clock"]
                    settingKey: "showSeconds"
                    text: I18n.tr("Show seconds")
                    checked: SettingsData.showSeconds
                    onToggled: checked => SettingsData.set("showSeconds", checked)
                }

                SettingsToggleRow {
                    enabled: !SettingsData.use24HourClock
                    tab: "region"
                    tags: ["time", "12hour", "format", "padding", "leading", "zero"]
                    settingKey: "padHours12Hour"
                    text: I18n.tr("Leading zero on hours")
                    checked: SettingsData.padHours12Hour
                    onToggled: checked => SettingsData.set("padHours12Hour", checked)
                }

                SettingsToggleRow {
                    enabled: !SettingsData.use24HourClock
                    tab: "region"
                    tags: ["time", "12hour", "format", "am", "pm", "meridiem"]
                    settingKey: "showAmPm"
                    text: I18n.tr("Show AM/PM")
                    checked: SettingsData.showAmPm
                    onToggled: checked => SettingsData.set("showAmPm", checked)
                }

                SettingsDropdownRow {
                    readonly property var units: ["auto", "c", "f"]

                    tab: "region"
                    tags: ["temperature", "celsius", "fahrenheit", "units", "imperial", "metric", "weather"]
                    settingKey: "temperatureUnit"
                    text: I18n.tr("Temperature")
                    description: SettingsData.isManaged("useFahrenheit") ? I18n.tr("Managed by administrator policy", "settings note: the administrator lock policy sets this value") : ""
                    enabled: !SettingsData.isManaged("useFahrenheit")
                    options: [root._defaultLabel, "°C", "°F"]
                    currentValue: options[units.indexOf(SettingsData.temperatureUnit)] ?? options[0]
                    onValueChanged: value => SettingsData.set("temperatureUnit", units[options.indexOf(value)] ?? "auto")
                }

                SettingsDropdownRow {
                    readonly property var units: ["auto", "kmh", "ms", "mph"]

                    tab: "region"
                    tags: ["wind", "speed", "units", "imperial", "metric", "weather", "mph"]
                    settingKey: "windSpeedUnit"
                    text: I18n.tr("Wind speed")
                    options: [root._defaultLabel, "km/h", "m/s", "mph"]
                    currentValue: options[units.indexOf(SettingsData.windSpeedUnit)] ?? options[0]
                    onValueChanged: value => SettingsData.set("windSpeedUnit", units[options.indexOf(value)] ?? "auto")
                }

                SettingsRow {
                    readonly property date now: new Date()

                    subtitle: I18n.tr("Preview: %1", "date format setting description, %1 is the current date formatted").arg(now.toLocaleDateString(I18n.locale(), SettingsData.dateFormat || Locale.LongFormat) + " · " + now.toLocaleTimeString(I18n.locale(), SettingsData.getEffectiveTimeFormat()))
                }
            }
        }
    }
}
