pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../Common/Coordinates.js" as Coordinates

Singleton {
    id: root

    // The Region toggle is a session key, so a policy on useAutoLocation has to be applied here.
    readonly property bool regionAutoManaged: SettingsData.isManaged("useAutoLocation")

    // Each is {auto, location}; location is {name, latitude, longitude}, or null when unset.
    readonly property var region: ({
            "auto": regionAutoManaged ? SettingsData.useAutoLocation : SessionData.regionLocationAuto,
            "location": SessionData.regionLocation
        })
    readonly property var weather: SessionData.weatherLocationOverride ? ({
            "auto": SettingsData.useAutoLocation,
            "location": SessionData.weatherLocation
        }) : region
    readonly property var nightMode: SessionData.nightModeLocationOverride ? ({
            "auto": SessionData.nightModeUseIPLocation,
            "location": SessionData.nightModeLocation
        }) : region
    readonly property var themeMode: SessionData.themeModeLocationOverride ? ({
            "auto": SessionData.themeModeUseIPLocation,
            "location": SessionData.themeModeLocation
        }) : region
    readonly property var timezone: SessionData.timezoneLocationOverride ? ({
            "auto": SessionData.timezoneLocationAuto,
            "location": SessionData.timezoneLocation
        }) : region

    // Settings pages showing the detected location hold a ref.
    property int refCount: 0

    readonly property bool wantsLocation: (SettingsData.weatherEnabled && weather.auto) || (SessionData.timezoneAuto && timezone.auto) || refCount > 0
    readonly property bool locationAvailable: DMSService.isConnected && DMSService.capabilities.includes("location")
    readonly property bool valid: latitude !== 0 || longitude !== 0

    property var latitude: 0.0
    property var longitude: 0.0

    signal locationChanged(var data)

    onWantsLocationChanged: {
        if (wantsLocation) {
            ensureSubscription();
        } else if (DMSService.activeSubscriptions.includes("location")) {
            DMSService.removeSubscription("location");
        }
    }

    onLocationAvailableChanged: ensureSubscription()

    Component.onCompleted: ensureSubscription()

    Connections {
        target: DMSService

        function onConnectionStateChanged() {
            if (DMSService.isConnected)
                root.ensureSubscription();
        }

        function onLocationStateUpdate(data) {
            if (!root.wantsLocation)
                return;
            root.handleStateUpdate(data);
        }
    }

    function ensureSubscription() {
        if (!wantsLocation)
            return;
        if (!locationAvailable)
            return;
        if (DMSService.activeSubscriptions.includes("location"))
            return;
        if (DMSService.activeSubscriptions.includes("all"))
            return;

        DMSService.addSubscription("location");
        if (!valid)
            getState();
    }

    function handleStateUpdate(data) {
        const lat = data.latitude;
        const lon = data.longitude;
        if (lat === 0 && lon === 0)
            return;

        root.latitude = lat;
        root.longitude = lon;
        root.locationChanged(data);
    }

    function hasLocation(source) {
        return source.auto || source.location !== null;
    }

    function resolve(source) {
        return source.auto ? Coordinates.location("", latitude, longitude) : source.location;
    }

    // Pushes a location to a core service with the given method prefix, e.g. "wayland.gamma".
    // Returns false when there is nothing to push.
    function applyToBackend(prefix, source, onDone) {
        if (!hasLocation(source))
            return false;
        if (source.auto) {
            DMSService.sendRequest(prefix + ".setUseIPLocation", {
                "use": true
            }, response => onDone?.(response));
            return true;
        }
        DMSService.sendRequest(prefix + ".setUseIPLocation", {
            "use": false
        }, response => {
            if (response.error) {
                onDone?.(response);
                return;
            }
            DMSService.sendRequest(prefix + ".setLocation", {
                "latitude": source.location.latitude,
                "longitude": source.location.longitude
            }, response => onDone?.(response));
        });
        return true;
    }

    function getState() {
        if (!wantsLocation)
            return;
        if (!locationAvailable)
            return;

        DMSService.sendRequest("location.getState", null, response => {
            if (response.result)
                handleStateUpdate(response.result);
        });
    }
}
