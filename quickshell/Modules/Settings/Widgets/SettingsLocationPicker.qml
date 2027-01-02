pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import "../../../Common/Coordinates.js" as Coordinates

Column {
    id: root

    // {name, latitude, longitude}, or null when unset.
    property var location: null
    property bool mapOpen: false
    // With overridable, the rows below the override toggle only show while it is on.
    property bool overridable: false
    property bool overridden: false
    property bool autoDetect: false
    property bool autoDetectManaged: false
    readonly property bool manualShown: !overridable || overridden
    // While detecting automatically, the disabled coordinate fields show the detected location.
    readonly property var shownLocation: autoDetect ? LocationService.resolve({
        "auto": true
    }) : location
    readonly property string shownLatitude: !shownLocation ? "" : autoDetect ? shownLocation.latitude.toFixed(4) : String(shownLocation.latitude)
    readonly property string shownLongitude: !shownLocation ? "" : autoDetect ? shownLocation.longitude.toFixed(4) : String(shownLocation.longitude)
    property bool _holdsLocationRef: false

    readonly property var inputLocation: Coordinates.fromText(latitudeField.text, longitudeField.text)
    readonly property bool validInput: inputLocation !== null
    readonly property bool edited: !autoDetect && (Number(latitudeField.text) !== (location?.latitude ?? 0) || Number(longitudeField.text) !== (location?.longitude ?? 0))

    signal picked(var location)
    signal overrideToggled(bool checked)
    signal autoToggled(bool checked)

    width: parent?.width ?? 0
    spacing: SettingsMetrics.groupGap

    onShownLatitudeChanged: latitudeField.text = shownLatitude
    onShownLongitudeChanged: longitudeField.text = shownLongitude
    onVisibleChanged: syncLocationRef()
    onAutoDetectChanged: syncLocationRef()
    onManualShownChanged: syncLocationRef()
    Component.onCompleted: syncLocationRef()
    Component.onDestruction: {
        if (_holdsLocationRef)
            LocationService.refCount--;
    }

    // Detection only runs while someone wants it, so a visible auto picker holds a ref to have coordinates to show.
    function syncLocationRef() {
        const wanted = visible && manualShown && autoDetect;
        if (wanted === _holdsLocationRef)
            return;
        _holdsLocationRef = wanted;
        LocationService.refCount += wanted ? 1 : -1;
    }

    function reset() {
        latitudeField.text = shownLatitude;
        longitudeField.text = shownLongitude;
    }

    function apply() {
        if (!validInput || !edited)
            return;
        picked(inputLocation);
    }

    SettingsToggleRow {
        visible: root.overridable
        text: I18n.tr("Override location", "toggle, use a separate location instead of the one from Region")
        description: root.overridden ? "" : I18n.tr("Uses the location from Region", "location override toggle description while it is off")
        checked: root.overridden
        onToggled: checked => root.overrideToggled(checked)
    }

    SettingsToggleRow {
        visible: root.manualShown
        text: I18n.tr("Detect location automatically", "toggle, detect the location instead of entering one manually")
        description: root.autoDetectManaged ? I18n.tr("Managed by administrator policy", "settings note: the administrator lock policy sets this value") : ""
        enabled: !root.autoDetectManaged
        checked: root.autoDetect
        onToggled: checked => root.autoToggled(checked)
    }

    SettingsRow {
        visible: root.manualShown
        enabled: !root.autoDetect
        title: I18n.tr("Location search")
        body: DLocationSearch {
            width: parent.width
            currentLocation: root.location?.name ?? ""
            onLocationSelected: (displayName, coordinates) => {
                const location = Coordinates.parse(coordinates, displayName);
                if (location)
                    root.picked(location);
            }
        }
    }

    SettingsRow {
        visible: root.manualShown
        enabled: !root.autoDetect
        title: I18n.tr("Custom location")
        trailingOnTitleLine: true
        trailing: DButton {
            iconName: "map"
            text: root.mapOpen ? I18n.tr("Hide map", "button to collapse the location map picker") : I18n.tr("Pick on map", "button to open the location map picker")
            onClicked: root.mapOpen = !root.mapOpen
        }
        body: Column {
            width: parent.width
            spacing: Theme.spacingM

            Loader {
                width: parent.width
                height: active ? Math.max(220, Math.round(width / 2)) : 0
                active: root.mapOpen && !root.autoDetect
                visible: active
                onLoaded: {
                    if (root.validInput)
                        item.centerOn(item.latitude, item.longitude, item.defaultFocusZoom);
                }
                sourceComponent: LocationMapPicker {
                    hasCoordinate: root.validInput
                    latitude: root.inputLocation?.latitude ?? 0
                    longitude: root.inputLocation?.longitude ?? 0
                    hasSavedCoordinate: root.location !== null
                    savedLatitude: root.location?.latitude ?? 0
                    savedLongitude: root.location?.longitude ?? 0
                    onCoordinatePicked: (lat, lon) => {
                        latitudeField.text = lat.toFixed(4);
                        longitudeField.text = lon.toFixed(4);
                    }
                }
            }

            Row {
                width: parent.width
                spacing: Theme.spacingM

                DTextField {
                    id: latitudeField
                    outlined: true
                    leftIconName: "location_on"
                    width: (parent.width - parent.spacing) / 2
                    labelText: I18n.tr("Latitude", "weather location coordinate text field label")
                    text: root.shownLatitude
                    keyNavigationTab: longitudeField
                    onAccepted: root.apply()
                }

                DTextField {
                    id: longitudeField
                    outlined: true
                    leftIconName: "location_on"
                    width: (parent.width - parent.spacing) / 2
                    labelText: I18n.tr("Longitude", "weather location coordinate text field label")
                    text: root.shownLongitude
                    keyNavigationBacktab: latitudeField
                    onAccepted: root.apply()
                }
            }

            // Kept inside a row: a non-row child would stop the card from treating this column as a row container.
            SettingsFabBar {
                shown: root.visible && root.manualShown && root.edited

                DFab {
                    text: I18n.tr("Cancel", "button, discards custom weather coordinates")
                    iconName: "close"
                    colorRole: "secondaryContainer"
                    onClicked: root.reset()
                }

                DFab {
                    text: I18n.tr("Apply", "verb, button that saves custom weather coordinates")
                    iconName: "check"
                    colorRole: "primary"
                    enabled: root.validInput
                    onClicked: root.apply()
                }
            }
        }
    }
}
