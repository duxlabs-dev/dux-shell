import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/TimezoneData.js" as TimezoneData
import "../../Common/DateFormats.js" as DateFormats
import "../../Common/Coordinates.js" as Coordinates

Item {
    id: root

    property var parentModal: null
    property bool pageActive: false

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

    Component.onCompleted: TimeDateService.refCount++
    Component.onDestruction: TimeDateService.refCount--

    readonly property bool timedateAvailable: TimeDateService.available
    onTimedateAvailableChanged: TimeDateService.loadTimezones()

    property bool pickerOpen: false

    readonly property var _timezoneLocation: LocationService.timezone
    readonly property bool timezoneLocationSet: _timezoneLocation.auto ? LocationService.valid : Coordinates.isSet(_timezoneLocation.latitude, _timezoneLocation.longitude)

    Loader {
        parent: root.parentModal?.dialogHostFor(root) ?? root
        anchors.fill: parent
        z: 100
        active: root.pickerOpen
        onLoaded: item.show(new Date())

        sourceComponent: SettingsDatePicker {
            dayNames: DateFormats.dayNames(I18n.locale())
            weekStart: SettingsData.weekStart
            onRejected: root.pickerOpen = false
            onApplied: value => {
                TimeDateService.setTime(value);
                root.pickerOpen = false;
            }
        }
    }

    Timer {
        interval: Timing.pollFast
        repeat: true
        running: root.pageActive && TimeDateService.ntp && !TimeDateService.ntpSynchronized
        onTriggered: TimeDateService.getState()
    }

    SystemClock {
        id: clock
        precision: SettingsData.showSeconds ? SystemClock.Seconds : SystemClock.Minutes
        enabled: root.pageActive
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
                                text: clock.date.toLocaleTimeString(I18n.locale(), SettingsData.getEffectiveTimeFormat(clock.date))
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
                title: I18n.tr("System", "settings section title for system clock settings")
                settingKey: "timeSystem"
                iconName: "dns"
                visible: TimeDateService.available

                SettingsToggleRow {
                    visible: TimeDateService.canNtp
                    tab: "time"
                    tags: ["time", "ntp", "sync", "automatic", "network"]
                    settingKey: "ntp"
                    text: I18n.tr("Set time automatically", "toggle, sync the system clock with a time server (NTP)")
                    // The kernel keeps reporting synced for a while after NTP stops, so the status only means something while it is on.
                    description: !TimeDateService.ntp ? "" : TimeDateService.ntpSynchronized ? I18n.tr("Synced with time server", "NTP status, system clock is synchronized with a time server") : I18n.tr("Not synced", "NTP status, system clock is not synchronized with a time server")
                    checked: TimeDateService.ntp
                    enabled: !TimeDateService.busy
                    onToggled: checked => TimeDateService.setNtp(checked)
                }

                SettingsToggleRow {
                    tab: "time"
                    tags: ["time", "timezone", "zone", "automatic", "location", "travel"]
                    settingKey: "timezoneAuto"
                    text: I18n.tr("Set time zone automatically", "toggle, update the system time zone from the location")
                    description: {
                        if (!SessionData.timezoneAuto)
                            return I18n.tr("Picks the time zone from your location", "automatic time zone toggle description while it is off");
                        if (!root.timezoneLocationSet)
                            return I18n.tr("No location set", "automatic time zone status when no location is configured");
                        return TimeDateService.autoFailed ? I18n.tr("Could not change the time zone automatically", "automatic time zone status when the system refused the change") : "";
                    }
                    checked: SessionData.timezoneAuto
                    onToggled: checked => SessionData.set("timezoneAuto", checked)
                }

                SettingsLocationPicker {
                    visible: SessionData.timezoneAuto
                    overridable: true
                    overridden: SessionData.timezoneLocationOverride
                    autoDetect: SessionData.timezoneLocationAuto
                    name: SessionData.timezoneLocationName
                    latitude: SessionData.timezoneLatitude
                    longitude: SessionData.timezoneLongitude
                    onOverrideToggled: checked => SessionData.set("timezoneLocationOverride", checked)
                    onAutoToggled: checked => SessionData.set("timezoneLocationAuto", checked)
                    onPicked: (name, lat, lon) => SessionData.setTimezoneLocation(name, lat, lon)
                }

                SettingsDropdownRow {
                    tab: "time"
                    tags: ["time", "timezone", "zone", "region", "city"]
                    settingKey: "timezone"
                    text: I18n.tr("Time zone", "settings row label, system time zone")
                    enableFuzzySearch: true
                    description: SessionData.timezoneAuto ? I18n.tr("Turn off automatic time zone to change manually", "time zone row note while the automatic time zone is on") : ""
                    enabled: !TimeDateService.busy && !SessionData.timezoneAuto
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
                    title: I18n.tr("Set date and time manually", "settings row title, opens the manual date and time picker")
                    subtitle: TimeDateService.ntp ? I18n.tr("Turn off automatic time to change manually", "manual date and time row note while NTP sync is on") : ""
                    clickable: true
                    enabled: !TimeDateService.ntp && !TimeDateService.busy
                    onClicked: root.pickerOpen = true
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "time"
                tags: ["format", "date", "time", "region", "locale"]
                settingKey: "timeFormats"

                SettingsNavRow {
                    iconName: "globe"
                    title: I18n.tr("Region", "settings page name for language, formats and location")
                    hint: SettingsTabs.page("region")?.hint ?? ""
                    onClicked: keyboard => root.parentModal?.navigateTo("region", keyboard)
                }
            }
        }
    }
}
