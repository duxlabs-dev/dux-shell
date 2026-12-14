pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import "../../../Common/Coordinates.js" as Coordinates

Column {
    id: root

    property string name: ""
    property real latitude: 0
    property real longitude: 0
    readonly property bool hasCoordinates: Coordinates.isSet(latitude, longitude)
    property bool mapOpen: false
    // With overridable, the rows below the override toggle only show while it is on.
    property bool overridable: false
    property bool overridden: false
    property bool autoDetect: false
    readonly property bool manualShown: !overridable || overridden
    // While detecting automatically, the disabled coordinate fields show the detected location.
    readonly property bool shownHasCoordinates: autoDetect ? LocationService.valid : hasCoordinates
    readonly property string shownLatitude: !shownHasCoordinates ? "" : autoDetect ? Number(LocationService.latitude).toFixed(4) : String(latitude)
    readonly property string shownLongitude: !shownHasCoordinates ? "" : autoDetect ? Number(LocationService.longitude).toFixed(4) : String(longitude)
    property bool _holdsLocationRef: false

    readonly property bool validInput: latitudeField.text.trim() !== "" && longitudeField.text.trim() !== "" && Number.isFinite(Number(latitudeField.text)) && Number.isFinite(Number(longitudeField.text)) && Math.abs(Number(latitudeField.text)) <= 90 && Math.abs(Number(longitudeField.text)) <= 180
    readonly property bool edited: !autoDetect && (Number(latitudeField.text) !== latitude || Number(longitudeField.text) !== longitude)

    signal picked(string name, real latitude, real longitude)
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
        picked("", Number(latitudeField.text), Number(longitudeField.text));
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
        checked: root.autoDetect
        onToggled: checked => root.autoToggled(checked)
    }

    SettingsRow {
        visible: root.manualShown
        enabled: !root.autoDetect
        title: I18n.tr("Location search")
        body: DLocationSearch {
            width: parent.width
            currentLocation: root.name
            placeholderText: I18n.tr("New York, NY")
            onLocationSelected: (displayName, coordinates) => {
                const parsed = Coordinates.parse(coordinates);
                if (Coordinates.isSet(parsed.latitude, parsed.longitude))
                    root.picked(displayName, parsed.latitude, parsed.longitude);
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
                    latitude: root.validInput ? Number(latitudeField.text) : 0
                    longitude: root.validInput ? Number(longitudeField.text) : 0
                    hasSavedCoordinate: root.hasCoordinates
                    savedLatitude: root.latitude
                    savedLongitude: root.longitude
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
