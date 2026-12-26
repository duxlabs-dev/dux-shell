import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/TimezoneData.js" as TimezoneData
import "../../Common/SkyPath.js" as SkyPath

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

    readonly property bool wantsDetectedLocation: pageActive && LocationService.timezone.auto
    property bool _holdsLocationRef: false

    function syncLocationRef(wanted) {
        if (wanted === _holdsLocationRef)
            return;
        _holdsLocationRef = wanted;
        LocationService.refCount += wanted ? 1 : -1;
    }

    onWantsDetectedLocationChanged: syncLocationRef(wantsDetectedLocation)

    Component.onCompleted: {
        TimeDateService.refCount++;
        syncLocationRef(wantsDetectedLocation);
    }
    Component.onDestruction: {
        TimeDateService.refCount--;
        syncLocationRef(false);
    }

    readonly property var homeLocation: LocationService.resolve(LocationService.timezone)
    readonly property var sunLocation: homeLocation ?? SkyPath.zoneLocation(zoneTable.text(), zone)

    FileView {
        id: zoneTable
        path: (Quickshell.env("TZDIR") || "/usr/share/zoneinfo") + "/zone.tab"
        blockLoading: true
    }

    readonly property string systemZone: TimeDateService.timezone
    property string zone: ""
    // The JS time zone has to be reset before anything recomputes dates for the new zone.
    onSystemZoneChanged: {
        Date.timeZoneUpdated();
        zone = systemZone;
    }
    readonly property int minuteStamp: clock.date.getTime() / 60000

    function hourText(date) {
        const hours = SettingsData.use24HourClock ? date.getHours() : date.getHours() % 12 || 12;
        return SettingsData.use24HourClock || SettingsData.padHours12Hour ? String(hours).padStart(2, "0") : String(hours);
    }

    function dateLine(date) {
        const day = date.toLocaleDateString(I18n.locale(), Locale.LongFormat);
        if (SettingsData.use24HourClock || !SettingsData.showAmPm)
            return day;
        return date.toLocaleTimeString(I18n.locale(), "AP") + "  " + day;
    }

    readonly property bool timedateAvailable: TimeDateService.available
    onTimedateAvailableChanged: TimeDateService.loadTimezones()

    property bool pickerOpen: false

    readonly property bool timezoneLocationSet: LocationService.resolve(LocationService.timezone) !== null

    Loader {
        parent: root.parentModal?.dialogHostFor(root) ?? root
        anchors.fill: parent
        z: 100
        active: root.pickerOpen
        onLoaded: item.show(new Date())

        sourceComponent: SettingsDatePicker {
            dayNames: Array.from({
                length: 7
            }, (_, i) => I18n.locale().dayName((SettingsData.weekStart + i) % 7 || 7, Locale.ShortFormat))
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
        enabled: root.pageActive && !TimeDateService.clockResetting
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
                    body: Column {
                        width: parent.width
                        spacing: Theme.spacingM

                        Row {
                            width: parent.width
                            spacing: Theme.spacingL

                            DAnalogClock {
                                id: dial
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.buttonHeightM * 2
                                height: width
                                hours: clock.date.getHours()
                                minutes: clock.date.getMinutes()
                                seconds: clock.date.getSeconds()
                                showSeconds: SettingsData.showSeconds
                                color: Theme.primary
                                backgroundColor: Theme.surfaceContainerHighest
                                facePadding: 0
                            }

                            Column {
                                id: timeColumn
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - dial.width - zoneColumn.width - parent.spacing * 2
                                spacing: Theme.spacingXS

                                DClockFace {
                                    // Sized to the digits, since the face centers them in its width.
                                    width: Math.min(timeColumn.width, Math.ceil(height / inkRatio * (SettingsData.showSeconds ? fullAdvance : rowAdvance)))
                                    height: Theme.buttonHeightM
                                    hours: root.hourText(clock.date)
                                    minutes: String(clock.date.getMinutes()).padStart(2, "0")
                                    seconds: SettingsData.showSeconds ? String(clock.date.getSeconds()).padStart(2, "0") : ""
                                    color: Theme.surfaceText
                                    minutesColor: Theme.primary
                                }

                                StyledText {
                                    width: parent.width
                                    text: root.dateLine(clock.date)
                                    font.pixelSize: Theme.fontSizeMedium
                                    color: Theme.surfaceVariantText
                                    elide: Text.ElideRight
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

                        SettingsSkyView {
                            width: parent.width
                            visible: root.sunLocation !== null
                            location: root.sunLocation
                            now: root.minuteStamp * 60000
                            zone: root.zone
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
                    location: SessionData.timezoneLocation
                    onOverrideToggled: checked => SessionData.set("timezoneLocationOverride", checked)
                    onAutoToggled: checked => SessionData.set("timezoneLocationAuto", checked)
                    onPicked: location => SessionData.set("timezoneLocation", location)
                }

                SettingsDropdownRow {
                    id: timezoneRow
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
                            TimeDateService.setTimezone(id, () => timezoneRow.resync());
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
