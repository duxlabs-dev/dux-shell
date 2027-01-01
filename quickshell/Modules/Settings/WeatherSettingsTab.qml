import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null
    property bool mapOpen: false
    readonly property var coordinates: SettingsData.weatherCoordinates.split(",")
    readonly property bool hasSavedCoordinates: coordinates.length >= 2 && coordinates[0].trim() !== "" && coordinates[1].trim() !== "" && Number.isFinite(Number(coordinates[0])) && Number.isFinite(Number(coordinates[1]))
    readonly property bool validCoordinates: latitudeField.text.trim() !== "" && longitudeField.text.trim() !== "" && Number.isFinite(Number(latitudeField.text)) && Number.isFinite(Number(longitudeField.text)) && Math.abs(Number(latitudeField.text)) <= 90 && Math.abs(Number(longitudeField.text)) <= 180
    readonly property bool coordinatesEdited: Number(latitudeField.text) !== Number(coordinates[0]) || Number(longitudeField.text) !== Number(coordinates[1])

    function saveCoordinates() {
        if (!validCoordinates || !coordinatesEdited)
            return;
        SettingsData.setWeatherLocation("", Number(latitudeField.text) + "," + Number(longitudeField.text));
    }

    function resetCoordinates() {
        latitudeField.text = coordinates[0]?.trim() ?? "";
        longitudeField.text = coordinates[1]?.trim() ?? "";
    }

    Connections {
        target: SettingsData
        function onWeatherCoordinatesChanged() {
            latitudeField.text = root.coordinates[0]?.trim() ?? "";
            longitudeField.text = root.coordinates[1]?.trim() ?? "";
        }
    }

    SettingsPage {
        SettingsDeferred {
            SettingsCard {
                title: I18n.tr("General")
                tab: "weather"
                settingKey: "weather"

                SettingsToggleRow {
                    tab: "weather"
                    settingKey: "weatherEnabled"
                    tags: ["weather", "enable", "forecast"]
                    text: I18n.tr("Weather")
                    checked: SettingsData.weatherEnabled
                    onToggled: checked => SettingsData.set("weatherEnabled", checked)
                }

                SettingsToggleRow {
                    tab: "weather"
                    settingKey: "useFahrenheit"
                    tags: ["weather", "imperial", "fahrenheit", "celsius", "units", "mph"]
                    text: I18n.tr("Imperial units")
                    checked: SettingsData.useFahrenheit
                    onToggled: checked => SettingsData.set("useFahrenheit", checked)
                }

                SettingsToggleRow {
                    enabled: !SettingsData.useFahrenheit
                    tab: "weather"
                    settingKey: "windSpeedUnit"
                    tags: ["weather", "wind", "speed", "units", "metric"]
                    text: I18n.tr("Wind speed in m/s")
                    checked: SettingsData.windSpeedUnit === "ms"
                    onToggled: checked => SettingsData.set("windSpeedUnit", checked ? "ms" : "kmh")
                }
            }
        }

        SettingsCard {
            title: I18n.tr("Location")
            tab: "weather"
            settingKey: "weatherLocation"
            tags: ["weather", "location", "city", "coordinates"]

            SettingsToggleRow {
                tab: "weather"
                settingKey: "useAutoLocation"
                tags: ["weather", "location", "auto", "gps", "ip"]
                text: I18n.tr("Auto location")
                checked: SettingsData.useAutoLocation
                onToggled: checked => SettingsData.set("useAutoLocation", checked)
            }

            SettingsRow {
                enabled: !SettingsData.useAutoLocation
                title: I18n.tr("Location search")
                body: DLocationSearch {
                    width: parent.width
                    currentLocation: SettingsData.weatherLocation
                    placeholderText: I18n.tr("New York, NY")
                    onLocationSelected: (displayName, coordinates) => SettingsData.setWeatherLocation(displayName, coordinates)
                }
            }

            SettingsRow {
                enabled: !SettingsData.useAutoLocation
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
                        id: mapPickerLoader
                        width: parent.width
                        height: active ? Math.max(220, Math.round(width / 2)) : 0
                        active: root.mapOpen
                        visible: active
                        onLoaded: {
                            if (root.validCoordinates)
                                item.centerOn(item.latitude, item.longitude, item.defaultFocusZoom);
                        }
                        sourceComponent: LocationMapPicker {
                            hasCoordinate: root.validCoordinates
                            latitude: root.validCoordinates ? Number(latitudeField.text) : 0
                            longitude: root.validCoordinates ? Number(longitudeField.text) : 0
                            hasSavedCoordinate: root.hasSavedCoordinates
                            savedLatitude: root.hasSavedCoordinates ? Number(root.coordinates[0]) : 0
                            savedLongitude: root.hasSavedCoordinates ? Number(root.coordinates[1]) : 0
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
                            text: root.coordinates[0]?.trim() ?? ""
                            keyNavigationTab: longitudeField
                            onAccepted: root.saveCoordinates()
                        }

                        DTextField {
                            id: longitudeField
                            outlined: true
                            leftIconName: "location_on"
                            width: (parent.width - parent.spacing) / 2
                            labelText: I18n.tr("Longitude", "weather location coordinate text field label")
                            text: root.coordinates[1]?.trim() ?? ""
                            keyNavigationBacktab: latitudeField
                            onAccepted: root.saveCoordinates()
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: SettingsData.weatherEnabled
            SettingsCard {
                title: I18n.tr("Weather providers", "Weather data source priority settings")
                tab: "weather"
                settingKey: "weatherProviders"
                tags: ["weather", "provider", "source", "fallback", "priority", "order", "open-meteo", "met norway"]

                headerActions: DActionButton {
                    iconName: "restart_alt"
                    tooltipText: I18n.tr("Reset to default")
                    enabled: !SettingsData.isDefault(["weatherProviders"])
                    onClicked: SettingsData.resetToDefault(["weatherProviders"])
                }

                SettingsRow {
                    title: I18n.tr("Drag to reorder")
                    subtitle: I18n.tr("The next enabled provider is used when one fails.", "weather providers fallback hint")
                }

                SettingsReorderList {
                    id: weatherProviderList
                    model: WeatherService.providerOrder.split(",")
                    onReordered: indices => WeatherService.reorderProviders(indices)

                    delegate: SettingsReorderRow {
                        id: providerRow
                        required property string modelData
                        readonly property var provider: WeatherService.providers.find(provider => provider.id === modelData)
                        reorderList: weatherProviderList
                        title: provider?.text ?? ""
                        clickable: true
                        onClicked: WeatherService.setProviderEnabled(modelData, !provider?.enabled)

                        DToggle {
                            hideText: true
                            Accessible.name: providerRow.title
                            checked: providerRow.provider?.enabled ?? false
                            onToggled: checked => WeatherService.setProviderEnabled(providerRow.modelData, checked)
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: SettingsData.weatherEnabled
            SettingsCard {
                title: I18n.tr("Display")
                tab: "weather"
                settingKey: "weatherDisplay"

                SettingsToggleRow {
                    readonly property var lockStatus: SettingsData.lockWidgetInstance("lockStatus")

                    tab: "weather"
                    settingKey: "lockStatusWeather"
                    tags: ["weather", "lock", "screen"]
                    visible: lockStatus !== null
                    text: I18n.tr("Lock screen")
                    checked: lockStatus?.config?.showWeather ?? true
                    onToggled: checked => SettingsData.updateDesktopWidgetInstanceConfig(lockStatus.id, {
                            showWeather: checked
                        })
                }

                SettingsNavRow {
                    title: I18n.tr("Dashboard")
                    iconName: "space_dashboard"
                    onClicked: keyboard => root.parentModal?.navigateTo("dank_dash", keyboard)
                }

                SettingsNavRow {
                    title: I18n.tr("Bar widgets")
                    iconName: "widgets"
                    onClicked: keyboard => root.parentModal?.navigateTo("dankbar_widgets", keyboard)
                }
            }
        }

        SettingsFabBar {
            shown: !SettingsData.useAutoLocation && root.coordinatesEdited

            DFab {
                text: I18n.tr("Cancel")
                iconName: "close"
                colorRole: "secondaryContainer"
                onClicked: root.resetCoordinates()
            }

            DFab {
                text: I18n.tr("Apply", "verb, button that saves custom weather coordinates")
                iconName: "check"
                colorRole: "primary"
                enabled: root.validCoordinates
                onClicked: root.saveCoordinates()
            }
        }
    }
}
