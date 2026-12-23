import QtQuick
import qs.Common
import qs.Modals.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/DateFormats.js" as DateFormats
import "../../Common/Format.js" as Format
import "../../Common/Units.js" as Units

Item {
    id: root

    property var parentModal: null
    readonly property string _systemDefaultLabel: I18n.tr("System default")
    readonly property string _defaultLabel: I18n.tr("Default", "region setting option, use the default")

    function _localeDisplayName(localeCode) {
        if (!I18n.presentLocales[localeCode])
            return;
        return Format.capitalize(I18n.presentLocales[localeCode].nativeLanguageName);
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

    Component.onCompleted: LocaleService.refCount++
    Component.onDestruction: LocaleService.refCount--

    readonly property bool localeAvailable: LocaleService.available
    onLocaleAvailableChanged: LocaleService.loadLocales()

    ConfirmModal {
        id: logoutConfirm
    }

    // Only UTF-8 is offered; a legacy value that is already set is still listed so it shows.
    readonly property var _systemLocaleCodes: {
        const codes = LocaleService.locales.filter(code => code.includes(".UTF-8"));
        for (const [name, value] of Object.entries(LocaleService.locale)) {
            if (name !== "LANGUAGE" && value && !codes.includes(value))
                codes.push(value);
        }
        return codes;
    }
    // Qt ignores the codeset and modifier, so sr_RS and sr_RS@latin share a name and need their code.
    readonly property var _systemLocaleLabels: {
        const names = _systemLocaleCodes.map(_systemLocaleName);
        return names.map((name, i) => name === _systemLocaleCodes[i] || names.indexOf(name) === names.lastIndexOf(name) ? name : name + " · " + _systemLocaleCodes[i]);
    }

    // localed drops an LC_* equal to LANG, so picking it would just turn into "Same as language".
    readonly property var _categoryLocaleCodes: _systemLocaleCodes.filter(code => code !== LocaleService.locale.LANG)
    readonly property var _categoryLocaleLabels: _systemLocaleLabels.filter((_, i) => _systemLocaleCodes[i] !== LocaleService.locale.LANG)

    function _systemLocaleName(code) {
        const locale = Qt.locale(code);
        const name = Format.capitalize(locale.nativeLanguageName);
        if (!name)
            return code;
        const territory = locale.nativeTerritoryName;
        return territory ? name + " (" + territory + ")" : name;
    }

    function _setSystemLocale(variable, value, row) {
        if ((LocaleService.locale[variable] ?? "") === value)
            return;
        LocaleService.setVariable(variable, value, () => row.resync());
    }

    readonly property var _dayNames: DateFormats.dayNames(I18n.locale())

    // "Default" options name what they resolve to, since that follows the system locale.
    function _resolvedLabel(label, resolved) {
        return label + " (" + resolved + ")";
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                tab: "region"
                tags: ["location", "city", "coordinates", "auto", "gps", "ip", "weather", "night", "sunrise", "sunset"]
                settingKey: "regionLocation"
                title: I18n.tr("Location", "settings section title for weather and night mode location")
                iconName: "location_on"

                SettingsLocationPicker {
                    autoDetect: LocationService.region.auto
                    autoDetectManaged: LocationService.regionAutoManaged
                    location: SessionData.regionLocation
                    onAutoToggled: checked => SessionData.set("regionLocationAuto", checked)
                    onPicked: location => SessionData.set("regionLocation", location)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "region"
                tags: ["locale", "system", "language", "lang", "lc", "format", "numbers", "currency", "measurement", "paper"]
                settingKey: "systemLocale"
                title: I18n.tr("System locale", "settings section title for the system-wide locale")
                iconName: "translate"
                visible: LocaleService.available

                SettingsDropdownRow {
                    id: systemLanguageRow
                    tab: "region"
                    tags: ["locale", "system", "language", "lang"]
                    text: I18n.tr("Language", "system locale language dropdown label")
                    enableFuzzySearch: true
                    enabled: LocaleService.loaded && !LocaleService.busy
                    options: root._systemLocaleLabels
                    optionValues: root._systemLocaleCodes
                    currentValue: LocaleService.locale.LANG ?? ""
                    onValueChanged: value => root._setSystemLocale("LANG", value, systemLanguageRow)
                }

                Repeater {
                    model: [
                        {
                            "variable": "LC_TIME",
                            "label": I18n.tr("Time & dates", "locale category label, time and date formats")
                        },
                        {
                            "variable": "LC_NUMERIC",
                            "label": I18n.tr("Numbers", "locale category label, number formatting")
                        },
                        {
                            "variable": "LC_MONETARY",
                            "label": I18n.tr("Currency", "locale category label, currency formatting")
                        },
                        {
                            "variable": "LC_MEASUREMENT",
                            "label": I18n.tr("Measurement", "locale category label, measurement units")
                        },
                        {
                            "variable": "LC_PAPER",
                            "label": I18n.tr("Paper size", "locale category label, default paper size")
                        }
                    ]

                    SettingsDropdownRow {
                        id: categoryRow
                        required property var modelData

                        tab: "region"
                        tags: ["locale", "system", "lc", "format", modelData.variable.toLowerCase()]
                        text: modelData.label
                        enableFuzzySearch: true
                        enabled: LocaleService.loaded && !LocaleService.busy
                        emptyText: I18n.tr("Same as language", "locale category dropdown, no override of the language")
                        // Without a LANG there is nothing to be the same as, and localed cannot clear a category.
                        options: LocaleService.locale.LANG ? [emptyText].concat(root._categoryLocaleLabels) : root._categoryLocaleLabels
                        optionValues: LocaleService.locale.LANG ? [""].concat(root._categoryLocaleCodes) : root._categoryLocaleCodes
                        currentValue: LocaleService.locale[modelData.variable] ?? ""
                        onValueChanged: value => root._setSystemLocale(modelData.variable, value, categoryRow)
                    }
                }

                SettingsRow {
                    visible: !!LocaleService.locale.LANGUAGE
                    title: I18n.tr("Language priority", "settings row label, the LANGUAGE fallback list of the system locale")
                    trailingBadge: LocaleService.locale.LANGUAGE ?? ""
                }

                SettingsRow {
                    subtitle: I18n.tr("Applies to new sessions", "system locale note, changes take effect after logging in again")

                    DButton {
                        enabled: LocaleService.changedSinceLogin
                        text: I18n.tr("Log out")
                        onClicked: logoutConfirm.showWithOptions({
                            "title": I18n.tr("Log out now?", "logout confirmation title after a system locale change"),
                            "message": I18n.tr("All open applications will be closed. Save your work first.", "logout confirmation after a system locale change"),
                            "confirmText": I18n.tr("Log out"),
                            "cancelText": I18n.tr("Cancel"),
                            "danger": true,
                            "onConfirm": () => SessionService.logout(),
                            "onCancel": () => {}
                        })
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "region"
                tags: ["locale", "language", "format", "date", "time", "units"]
                settingKey: "shellFormat"
                title: I18n.tr("Shell format", "settings section title")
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
                    readonly property string shellOption: I18n.tr("Same as language", "locale category dropdown, no override of the language")

                    tab: "region"
                    tags: ["locale", "time", "date", "day", "month", "names"]
                    settingKey: "timeLocale"
                    text: I18n.tr("Day and month names", "region setting label, the locale used to write day and month names")
                    options: [root._systemDefaultLabel, shellOption].concat(Object.keys(I18n.presentLocales).map(root._localeDisplayName))
                    enableFuzzySearch: true
                    currentValue: {
                        if (SessionData.timeLocale === "shell")
                            return shellOption;
                        return root._localeDisplayName(SessionData.timeLocale) ?? root._systemDefaultLabel;
                    }
                    onValueChanged: value => {
                        SessionData.set("timeLocale", value === shellOption ? "shell" : root._codeForDisplayName(value));
                    }
                }

                SettingsDropdownRow {
                    readonly property string defaultOption: root._resolvedLabel(root._systemDefaultLabel, root._dayNames[Qt.locale().firstDayOfWeek % 7])

                    tab: "region"
                    tags: ["first", "day", "week", "calendar"]
                    settingKey: "firstDayOfWeek"
                    text: I18n.tr("First day of week")
                    options: [defaultOption].concat(root._dayNames)
                    currentValue: {
                        if (SettingsData.firstDayOfWeek < 0 || SettingsData.firstDayOfWeek >= 7)
                            return defaultOption;
                        return root._dayNames[SettingsData.weekStart];
                    }
                    onValueChanged: value => {
                        if (value === defaultOption) {
                            SettingsData.set("firstDayOfWeek", -1);
                            return;
                        }
                        SettingsData.set("firstDayOfWeek", root._dayNames.indexOf(value));
                    }
                }

                SettingsDateFormatRow {
                    tab: "region"
                    tags: ["date", "format", "calendar", "clock"]
                    settingKey: "regionDateFormat"
                    text: I18n.tr("Date format", "date format setting label")
                    format: SettingsData.regionDateFormat
                    placeholderText: "ddd, MMM d"
                    onFormatPicked: format => SettingsData.set("regionDateFormat", format)
                }

                SettingsDropdownRow {
                    tab: "region"
                    tags: ["time", "24hour", "12hour", "format", "locale", "clock"]
                    settingKey: "clockFormat"
                    text: I18n.tr("Time format", "time format setting label")
                    description: I18n.tr("Preview: %1", "date format setting description, %1 is the current date formatted").arg(new Date().toLocaleTimeString(I18n.locale(), SettingsData.getEffectiveTimeFormat()))
                    readonly property var _sample: new Date(2000, 0, 1, 13, 0, 0)
                    readonly property string _twelve: Qt.formatTime(_sample, "h:mm AP")
                    readonly property string _twentyFour: Qt.formatTime(_sample, "HH:mm")
                    readonly property string defaultOption: root._resolvedLabel(root._systemDefaultLabel, SettingsData.localeUses24Hour ? _twentyFour : _twelve)
                    options: [defaultOption, _twelve, _twentyFour]
                    currentValue: {
                        switch (SettingsData.clockFormat) {
                        case "12h":
                            return _twelve;
                        case "24h":
                            return _twentyFour;
                        default:
                            return defaultOption;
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
                    visible: !SettingsData.use24HourClock
                    tab: "region"
                    tags: ["time", "12hour", "format", "padding", "leading", "zero"]
                    settingKey: "padHours12Hour"
                    text: I18n.tr("Leading zero on hours")
                    checked: SettingsData.padHours12Hour
                    onToggled: checked => SettingsData.set("padHours12Hour", checked)
                }

                SettingsToggleRow {
                    visible: !SettingsData.use24HourClock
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
                    description: SettingsData.isManaged("temperatureUnit") ? I18n.tr("Managed by administrator policy", "settings note: the administrator lock policy sets this value") : ""
                    enabled: !SettingsData.isManaged("temperatureUnit")
                    options: [root._resolvedLabel(root._defaultLabel, Units.fahrenheit("auto", Qt.locale().measurementSystem) ? "°F" : "°C"), "°C", "°F"]
                    currentValue: options[units.indexOf(SettingsData.temperatureUnit)] ?? options[0]
                    onValueChanged: value => SettingsData.set("temperatureUnit", units[options.indexOf(value)] ?? "auto")
                }

                SettingsDropdownRow {
                    readonly property var units: ["auto", "kmh", "ms", "mph"]
                    readonly property var unitLabels: ["km/h", "m/s", "mph"]

                    tab: "region"
                    tags: ["wind", "speed", "units", "imperial", "metric", "weather", "mph"]
                    settingKey: "windSpeedUnit"
                    text: I18n.tr("Wind speed", "wind speed unit setting label")
                    options: [root._resolvedLabel(root._defaultLabel, unitLabels[units.indexOf(Units.windSpeedUnit("auto", Qt.locale().measurementSystem)) - 1])].concat(unitLabels)
                    currentValue: options[units.indexOf(SettingsData.windSpeedUnit)] ?? options[0]
                    onValueChanged: value => SettingsData.set("windSpeedUnit", units[options.indexOf(value)] ?? "auto")
                }
            }
        }
    }
}
