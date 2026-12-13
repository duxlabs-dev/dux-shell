pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common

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
    readonly property bool busy: pending > 0

    onRefCountChanged: syncSubscription()
    onAvailableChanged: syncSubscription()
    onTimezoneChanged: Date.timeZoneUpdated()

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
