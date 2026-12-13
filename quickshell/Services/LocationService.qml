pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../Common/Coordinates.js" as Coordinates

Singleton {
    id: root

    // Each is {auto, latitude, longitude, name}; latitude and longitude are 0 when unset.
    readonly property var region: ({
            "auto": SessionData.regionLocationAuto,
            "latitude": SessionData.regionLatitude,
            "longitude": SessionData.regionLongitude,
            "name": SessionData.regionLocationName
        })
    readonly property var weather: SessionData.weatherLocationOverride ? Object.assign({
        "auto": SettingsData.useAutoLocation,
        "name": SettingsData.weatherLocation
    }, Coordinates.parse(SettingsData.weatherCoordinates)) : region
    readonly property var nightMode: SessionData.nightModeLocationOverride ? ({
            "auto": SessionData.nightModeUseIPLocation,
            "latitude": SessionData.latitude,
            "longitude": SessionData.longitude,
            "name": SessionData.nightModeLocationName
        }) : region
    readonly property var themeMode: SessionData.themeModeLocationOverride ? ({
                "auto": SessionData.themeModeUseIPLocation,
                "latitude": SessionData.themeModeLatitude,
                "longitude": SessionData.themeModeLongitude,
                "name": SessionData.themeModeLocationName
            }) : region

    readonly property var timezone: SessionData.timezoneLocationOverride ? ({
                "auto": SessionData.timezoneLocationAuto,
                "latitude": SessionData.timezoneLatitude,
                "longitude": SessionData.timezoneLongitude,
                "name": SessionData.timezoneLocationName
            }) : region

    // Settings pages showing the detected location hold a ref.
    property int refCount: 0

    readonly property bool wantsLocation: (SettingsData.weatherEnabled && weather.auto) || (SessionData.timezoneAuto && timezone.auto) || refCount > 0
    readonly property bool locationAvailable: DMSService.isConnected && DMSService.capabilities.includes("location")
    readonly property bool valid: Coordinates.isSet(latitude, longitude)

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

    function hasLocation(location) {
        return location.auto || Coordinates.isSet(location.latitude, location.longitude);
    }

    // Pushes a location to a core service with the given method prefix, e.g. "wayland.gamma".
    // Returns false when there is nothing to push.
    function applyToBackend(prefix, location, onDone) {
        if (!hasLocation(location))
            return false;
        if (location.auto) {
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
                "latitude": location.latitude,
                "longitude": location.longitude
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
