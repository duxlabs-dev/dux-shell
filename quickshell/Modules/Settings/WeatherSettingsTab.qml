import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/Coordinates.js" as Coordinates

Item {
    id: root

    property var parentModal: null
    readonly property var coordinates: Coordinates.parse(SettingsData.weatherCoordinates)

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
            }
        }

        SettingsCard {
            title: I18n.tr("Location")
            tab: "weather"
            settingKey: "weatherLocation"
            tags: ["weather", "location", "city", "coordinates"]

            SettingsLocationPicker {
                overridable: true
                overridden: SessionData.weatherLocationOverride
                autoDetect: SettingsData.useAutoLocation
                onOverrideToggled: checked => SessionData.set("weatherLocationOverride", checked)
                onAutoToggled: checked => SettingsData.set("useAutoLocation", checked)
                name: SettingsData.weatherLocation
                latitude: root.coordinates.latitude
                longitude: root.coordinates.longitude
                onPicked: (name, lat, lon) => SettingsData.setWeatherLocation(name, lat + "," + lon)
            }

            SettingsNavRow {
                iconName: "globe"
                title: I18n.tr("Region", "settings page name for language, formats and location")
                hint: SettingsTabs.page("region")?.hint ?? ""
                onClicked: keyboard => root.parentModal?.navigateTo("region", keyboard)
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
    }
}
