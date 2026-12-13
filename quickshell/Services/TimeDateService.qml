pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import "../Common/Coordinates.js" as Coordinates
import "../Common/TimezoneAuto.js" as TimezoneAuto

Singleton {
    id: root
    readonly property var log: Log.scoped("TimeDateService")

    readonly property bool available: DMSService.isConnected && DMSService.capabilities.includes("timedate")

    property int refCount: 0

    property string timezone: ""
    property bool ntp: false
    property bool canNtp: false
    property bool ntpSynchronized: false
    property var timezones: []
    property int pending: 0
    property string autoAttempt: ""
    property bool autoFailed: false
    // Location fixes jitter, so a lookup only runs once the rounded coordinates move.
    property string lookupKey: ""
    property string lookupZone: ""
    readonly property bool busy: pending > 0

    onRefCountChanged: syncSubscription()
    onAvailableChanged: {
        syncSubscription();
        syncAutoTimezone(true);
    }
    onTimezoneChanged: Date.timeZoneUpdated()

    Component.onCompleted: syncAutoTimezone()

    function syncSubscription() {
        const subscribed = DMSService.activeSubscriptions.includes("timedate");
        const wanted = refCount > 0 && available;
        if (wanted && !subscribed) {
            DMSService.addSubscription("timedate");
            getState();
            return;
        }
        if (wanted || !subscribed)
            return;
        DMSService.removeSubscription("timedate");
        timezones = [];
    }

    Connections {
        target: SessionData

        function onTimezoneAutoChanged() {
            root.autoAttempt = "";
            root.autoFailed = false;
            root.lookupKey = "";
            root.syncAutoTimezone();
        }
    }

    Connections {
        target: LocationService

        function onTimezoneChanged() {
            root.syncAutoTimezone();
        }

        function onLocationChanged() {
            if (LocationService.timezone.auto)
                root.syncAutoTimezone();
        }
    }

    Connections {
        target: DMSService

        function onTimedateStateUpdate(data) {
            root.updateState(data);
        }
    }

    function updateState(data) {
        timezone = data.timezone || "";
        ntp = data.ntp || false;
        canNtp = data.canNtp || false;
        ntpSynchronized = data.ntpSynchronized || false;
    }

    function getState() {
        if (!available)
            return;
        DMSService.sendRequest("timedate.getState", null, response => {
            if (response.result)
                root.updateState(response.result);
        });
    }

    function loadTimezones() {
        if (!available || timezones.length > 0)
            return;
        DMSService.sendRequest("timedate.listTimezones", null, response => {
            if (response.error) {
                root.log.warn("timedate.listTimezones failed: " + response.error);
                return;
            }
            root.timezones = response.result || [];
        });
    }

    // reapply also re-sends the zone already looked up for these coordinates.
    function syncAutoTimezone(reapply) {
        if (!SessionData.timezoneAuto || !available)
            return;
        const location = LocationService.timezone;
        const latitude = Number(location.auto ? LocationService.latitude : location.latitude);
        const longitude = Number(location.auto ? LocationService.longitude : location.longitude);
        if (!Coordinates.isSet(latitude, longitude))
            return;
        const key = latitude.toFixed(1) + "," + longitude.toFixed(1);
        if (key === lookupKey) {
            if (reapply && lookupZone)
                applyAutoTimezone(lookupZone);
            return;
        }
        lookupKey = key;
        lookupZone = "";
        Proc.runCommand("timezone-auto", [Proc.dmsBin, "tz", String(latitude), String(longitude)], (output, exitCode) => {
            if (key !== root.lookupKey)
                return;
            if (exitCode !== 0) {
                root.log.warn("timezone lookup failed: " + output.trim());
                return;
            }
            root.lookupZone = output.trim();
            root.applyAutoTimezone(root.lookupZone);
        }, Timing.second);
    }

    function applyAutoTimezone(zone) {
        DMSService.sendRequest("timedate.getState", null, response => {
            if (!response.result || !SessionData.timezoneAuto)
                return;
            root.updateState(response.result);
            if (zone === root.timezone)
                root.autoFailed = false;
            const target = TimezoneAuto.pick(zone, root.timezone, root.autoAttempt);
            if (!target)
                return;
            root.autoAttempt = target;
            DMSService.sendRequest("timedate.setTimezone", {
                "timezone": target,
                "interactive": false
            }, result => {
                root.autoFailed = !!result.error;
                if (result.error)
                    root.log.warn("automatic time zone change failed: " + result.error);
                root.getState();
            });
        });
    }

    function setTimezone(tz) {
        sendAction("timedate.setTimezone", {
            "timezone": tz
        });
    }

    function setTime(date) {
        sendAction("timedate.setTime", {
            "usec": date.getTime() * 1000
        });
    }

    function setNtp(enabled) {
        sendAction("timedate.setNTP", {
            "enabled": enabled
        });
    }

    function sendAction(method, params) {
        pending++;
        // wait for 5 minutes, same as polkit prompt expiry time
        DMSService.sendRequest(method, params, response => {
            pending--;
            if (!response.error)
                return;
            root.log.warn(method + " failed: " + response.error);
            ToastService.showError(I18n.tr("Could not change date and time settings", "toast title when a system time zone or NTP change is rejected"), response.error);
            root.getState();
        }, 300000);
    }
}
