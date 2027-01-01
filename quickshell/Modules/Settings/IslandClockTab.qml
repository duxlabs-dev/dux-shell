import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null

    readonly property IslandSettingsStore store: IslandSettingsStore {
        barId: SettingsUiState.selectedBarId
    }

    BarSelectionState {
        id: bar
    }

    SettingsPage {
        SettingsCard {
            tab: "island_clock"
            settingKey: "islandClock"
            iconName: "schedule"
            title: I18n.tr("Clock", "island settings: pinned clock row in the home layout")
            tags: ["island", "home", "compact", "clock", "time", "date", "format"]

            SettingsButtonGroupRow {
                tab: "island_clock"
                settingKey: "islandHomeClockDisplay"
                tags: ["island", "home", "compact", "clock", "time", "date"]
                resetStore: root.store
                resetKeys: ["islandHomeClockDisplay"]
                text: I18n.tr("Clock style", "island settings: clock display mode row")
                model: [I18n.tr("Time", "island settings: clock shows time only"), I18n.tr("Date", "island settings: clock shows date only"), I18n.tr("Both", "island settings: clock shows time and date")]
                values: ["time", "date", "both"]
                value: root.store.setting("islandHomeClockDisplay")
                fallbackValue: "both"
                onValueSelected: value => root.store.apply("islandHomeClockDisplay", value)
            }

            SettingsDateFormatRow {
                tab: "island_clock"
                settingKey: "islandHomeClockDateFormat"
                tags: ["island", "clock", "date", "format"]
                resetStore: root.store
                resetKeys: ["islandHomeClockDateFormat"]
                visible: SettingsData.islandClockDisplay(bar.selectedBarConfig) !== "time"
                text: I18n.tr("Date format", "date format setting label")
                format: root.store.setting("islandHomeClockDateFormat") ?? ""
                defaultLabel: I18n.tr("Default", "date format option")
                defaultFormat: SettingsData.getEffectiveDateFormat()
                placeholderText: "ddd MMM d"
                onFormatPicked: format => root.store.apply("islandHomeClockDateFormat", format)
            }

            SettingsNavRow {
                iconName: "globe"
                title: I18n.tr("Region", "settings page name for language, formats and location")
                hint: SettingsTabs.page("region")?.hint ?? ""
                onClicked: keyboard => root.parentModal?.navigateTo("region", keyboard)
            }
        }
    }
}
