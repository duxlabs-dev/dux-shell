pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../Common/Coordinates.js" as Coordinates

Singleton {
    id: root
    readonly property var log: Log.scoped("ThemeAutoService")

    property bool active: false
    readonly property bool backendAvailable: DMSService.isConnected && DMSService.capabilities.includes("theme.auto")

    onActiveChanged: {
        if (active) {
            DMSService.addSubscription("theme.auto");
            return;
        }
        if (DMSService.activeSubscriptions.includes("theme.auto"))
            DMSService.removeSubscription("theme.auto");
    }

    Component.onCompleted: {
        if (typeof SessionData !== "undefined" && SessionData.themeModeAutoEnabled) {
            start();
        }
    }

    Connections {
        target: SessionData

        function onThemeModeAutoEnabledChanged() {
            if (SessionData.themeModeAutoEnabled) {
                root.start();
            } else {
                root.stop();
            }
        }
    }

    Connections {
        target: SessionData
        enabled: root.active

        function onThemeModeAutoModeChanged() {
            root.evaluate();
            root.syncTimeSchedule();
            root.syncLocationSchedule();
        }

        function onThemeModeStartHourChanged() {
            root.resyncSchedule();
        }

        function onThemeModeStartMinuteChanged() {
            root.resyncSchedule();
        }

        function onThemeModeEndHourChanged() {
            root.resyncSchedule();
        }

        function onThemeModeEndMinuteChanged() {
            root.resyncSchedule();
        }
    }

    Connections {
        target: LocationService
        enabled: root.active

        function onThemeModeChanged() {
            Qt.callLater(root.resyncLocation);
        }
    }

    function resyncSchedule() {
        evaluate();
        syncTimeSchedule();
    }

    function resyncLocation() {
        if (SessionData.themeModeAutoMode !== "location")
            return;
        evaluate();
        syncLocationSchedule();
    }

    Connections {
        target: DMSService

        function onThemeAutoStateUpdate(data) {
            if (!SessionData.themeModeAutoEnabled) {
                return;
            }
            root.applyBackendState(data);
        }

        function onConnectionStateChanged() {
            if (DMSService.isConnected && SessionData.themeModeAutoMode === "time") {
                root.syncTimeSchedule();
            }

            if (DMSService.isConnected && SessionData.themeModeAutoMode === "location") {
                root.syncLocationSchedule();
            }

            if (root.backendAvailable && SessionData.themeModeAutoEnabled) {
                DMSService.sendRequest("theme.auto.getState", null, response => {
                    if (response && response.result) {
                        root.applyBackendState(response.result);
                    }
                });
            }

            if (!SessionData.themeModeAutoEnabled) {
                return;
            }

            if (DMSService.isConnected && SessionData.themeModeAutoMode === "location") {
                if (!LocationService.hasLocation(LocationService.themeMode)) {
                    root.log.warn("Theme automation: No location configured");
                    return;
                }
                if (root.active)
                    root.evaluate();
            }
        }
    }

    Connections {
        target: SessionService
        enabled: SessionData.themeModeAutoEnabled

        function onSessionUnlocked() {
            root.refresh();
        }

        function onSessionResumed() {
            root.refresh();
        }
    }

    function refresh() {
        if (!backendAvailable) {
            evaluate();
            return;
        }
        DMSService.sendRequest("theme.auto.trigger", {});
    }

    function applyBackendState(state) {
        if (!state || state.pending) {
            return;
        }
        if (state.config && state.config.mode && state.config.mode !== SessionData.themeModeAutoMode) {
            return;
        }
        if (typeof SessionData !== "undefined" && state.nextTransition !== undefined) {
            SessionData.themeModeNextTransition = state.nextTransition || "";
        }
        if (state.isLight !== undefined && Theme.isLightMode !== state.isLight) {
            Theme.setLightMode(state.isLight, true, true);
        }
    }

    function syncTimeSchedule() {
        if (typeof SessionData === "undefined" || typeof DMSService === "undefined") {
            return;
        }

        if (!DMSService.isConnected) {
            return;
        }

        const timeModeActive = SessionData.themeModeAutoEnabled && SessionData.themeModeAutoMode === "time";

        if (!timeModeActive) {
            return;
        }

        DMSService.sendRequest("theme.auto.setMode", {
            "mode": "time"
        });

        DMSService.sendRequest("theme.auto.setSchedule", {
            "startHour": SessionData.themeModeStartHour,
            "startMinute": SessionData.themeModeStartMinute,
            "endHour": SessionData.themeModeEndHour,
            "endMinute": SessionData.themeModeEndMinute
        }, response => {
            if (response && response.error) {
                log.error("Theme automation: Failed to sync time schedule:", response.error);
            }
        });

        DMSService.sendRequest("theme.auto.setEnabled", {
            "enabled": true
        });
        DMSService.sendRequest("theme.auto.trigger", {});
    }

    function syncLocationSchedule() {
        if (typeof SessionData === "undefined" || typeof DMSService === "undefined") {
            return;
        }

        if (!DMSService.isConnected) {
            return;
        }

        const locationModeActive = SessionData.themeModeAutoEnabled && SessionData.themeModeAutoMode === "location";

        if (!locationModeActive) {
            return;
        }

        const enable = () => DMSService.sendRequest("theme.auto.setEnabled", {
                "enabled": true
            }, () => DMSService.sendRequest("theme.auto.trigger", {}));

        DMSService.sendRequest("theme.auto.setMode", {
            "mode": "location"
        }, () => {
            const sent = LocationService.applyToBackend("theme.auto", LocationService.themeMode, response => {
                if (response.error)
                    log.error("Theme automation: Failed to sync location:", response.error);
                enable();
            });
            if (sent)
                return;
            DMSService.sendRequest("theme.auto.setUseIPLocation", {
                "use": false
            }, enable);
        });
    }

    function evaluate() {
        if (typeof SessionData === "undefined" || !SessionData.themeModeAutoEnabled) {
            return;
        }

        if (backendAvailable) {
            DMSService.sendRequest("theme.auto.getState", null, response => {
                if (response && response.result) {
                    applyBackendState(response.result);
                }
            });
            return;
        }

        const mode = SessionData.themeModeAutoMode;

        if (mode === "location") {
            evaluateLocation();
        } else {
            evaluateTime();
        }
    }

    function evaluateLocation() {
        const location = LocationService.themeMode;
        if (!location.auto && Coordinates.isSet(location.latitude, location.longitude)) {
            const shouldBeLight = calculateIsDaytime(location.latitude, location.longitude);
            if (Theme.isLightMode !== shouldBeLight) {
                Theme.setLightMode(shouldBeLight, true, true);
            }
            return;
        }

        if (root.active) {
            if (location.auto) {
                log.warn("Theme automation: Waiting for IP location from backend");
            } else {
                log.warn("Theme automation: Location mode requires coordinates");
            }
        }
    }

    function evaluateTime() {
        const startHour = SessionData.themeModeStartHour;
        const startMinute = SessionData.themeModeStartMinute;
        const endHour = SessionData.themeModeEndHour;
        const endMinute = SessionData.themeModeEndMinute;

        const now = new Date();
        const currentMinutes = now.getHours() * 60 + now.getMinutes();
        const startMinutes = startHour * 60 + startMinute;
        const endMinutes = endHour * 60 + endMinute;

        let shouldBeLight;
        if (startMinutes < endMinutes) {
            shouldBeLight = currentMinutes < startMinutes || currentMinutes >= endMinutes;
        } else {
            shouldBeLight = currentMinutes >= endMinutes && currentMinutes < startMinutes;
        }

        if (Theme.isLightMode !== shouldBeLight) {
            Theme.setLightMode(shouldBeLight, true, true);
        }
    }

    function calculateIsDaytime(lat, lng) {
        const now = new Date();
        const start = new Date(now.getFullYear(), 0, 0);
        const diff = now - start;
        const dayOfYear = Math.floor(diff / 86400000);
        const latRad = lat * Math.PI / 180;

        const declination = 23.45 * Math.sin((360 / 365) * (dayOfYear - 81) * Math.PI / 180);
        const declinationRad = declination * Math.PI / 180;

        const cosHourAngle = -Math.tan(latRad) * Math.tan(declinationRad);

        if (cosHourAngle > 1) {
            return false;
        }
        if (cosHourAngle < -1) {
            return true;
        }

        const hourAngle = Math.acos(cosHourAngle);
        const hourAngleDeg = hourAngle * 180 / Math.PI;

        const sunriseHour = 12 - hourAngleDeg / 15;
        const sunsetHour = 12 + hourAngleDeg / 15;

        const timeZoneOffset = now.getTimezoneOffset() / 60;
        const localSunrise = sunriseHour - lng / 15 - timeZoneOffset;
        const localSunset = sunsetHour - lng / 15 - timeZoneOffset;

        const currentHour = now.getHours() + now.getMinutes() / 60;

        const normalizeSunrise = ((localSunrise % 24) + 24) % 24;
        const normalizeSunset = ((localSunset % 24) + 24) % 24;

        return currentHour >= normalizeSunrise && currentHour < normalizeSunset;
    }

    function start() {
        root.active = true;

        syncTimeSchedule();
        syncLocationSchedule();

        if (!LocationService.hasLocation(LocationService.themeMode) && SessionData.themeModeAutoMode === "location")
            return;
        evaluate();
    }

    function stop() {
        root.active = false;
        if (typeof DMSService !== "undefined" && DMSService.isConnected) {
            DMSService.sendRequest("theme.auto.setEnabled", {
                "enabled": false
            });
        }
    }
}
