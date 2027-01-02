import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets
import "../../../Common/settings/SettingsSpec.js" as Spec

Column {
    id: root

    property var page: null

    readonly property var barConfig: {
        SettingsData.barConfigs;
        return SettingsData.getBarConfig(page?.barId ?? "");
    }
    readonly property var barStore: ({
            "isDefault": keys => keys.every(key => (root.barConfig?.[key] ?? SettingsData.barConfigDefault(key)) === SettingsData.barConfigDefault(key)),
            "resetToDefault": keys => {
                // QV4 has no Object.fromEntries.
                const patch = {};
                for (const key of keys)
                    patch[key] = SettingsData.barConfigDefault(key);
                SettingsData.updateBarConfig(root.page.barId, patch);
            }
        })

    readonly property string defaultDirection: SettingsData.defaultBatteryDirection(page?.value("batteryStyle") ?? "", page?.vertical ?? false)
    readonly property string direction: page?.value("batteryDirection") ?? defaultDirection
    readonly property var directionStore: ({
            "isDefault": () => root.direction === root.defaultDirection,
            "resetToDefault": () => root.page.set("batteryDirection", root.defaultDirection)
        })

    width: parent?.width ?? 0
    spacing: Theme.spacingL

    readonly property bool popoutHasGauge: BatteryService.batteryAvailable || BatteryService.hasPeripherals

    Component.onCompleted: BatteryService.addRef()
    Component.onDestruction: BatteryService.removeRef()

    component BarToggle: SettingsToggleRow {
        required property string key

        width: parent.width
        paintBackground: false
        checked: root.page.value(key)
        onToggled: checked => root.page.set(key, checked)
    }

    SettingsCard {
        settingKey: "barWidgetBattery"

        SettingsButtonGroupRow {
            settingKey: "batteryColorMode"
            tags: ["battery", "color", "primary", "level", "low", "charging", "theme", "icon", "meter", "indicator", "accent", "green", "red"]
            text: I18n.tr("Color", "battery bar widget: how the battery is colored")
            visible: (BatteryService.batteryAvailable || BatteryService.hasPeripherals) && !root.page.dockHosted
            resetStore: root.barStore
            resetKeys: ["batteryColorMode"]
            model: [I18n.tr("Primary", "battery settings: color option, accent color, red when low, green while charging"), I18n.tr("Theme", "battery settings: theme accent indicator colors"), I18n.tr("Low and charging", "battery settings: red when low, green while charging"), I18n.tr("Level", "battery settings: charge level indicator colors")]
            values: Spec.BATTERY_COLORS
            value: root.barConfig?.batteryColorMode ?? SettingsData.barConfigDefault("batteryColorMode")
            fallbackValue: SettingsData.barConfigDefault("batteryColorMode")
            onValueSelected: selected => SettingsData.updateBarConfig(root.page.barId, {
                    "batteryColorMode": selected
                })
        }

        SettingsToggleRow {
            text: I18n.tr("Scroll wheel")
            visible: BrightnessService.brightnessAvailable
            checked: root.page.value("scrollEnabled")
            onToggled: checked => root.page.set("scrollEnabled", checked)
        }

        SettingsButtonGroupRow {
            resetStore: root.page
            resetKeys: ["batterySeparator"]
            text: I18n.tr("Separator", "battery bar widget: what sits between its entries")
            description: root.page.value("batterySeparator") === "separate" && !root.page.pillShown && !root.page.dockHosted ? SettingsReason.requires(I18n.tr("Background")) : ""
            model: [I18n.tr("Gap", "battery bar widget separator: plain space"), I18n.tr("Line", "battery bar widget separator: thin line"), I18n.tr("Dot", "battery bar widget separator: small dot"), I18n.tr("Separate", "battery bar widget separator: each entry gets its own background")]
            values: ["gap", "line", "dot", "separate"]
            value: root.page.value("batterySeparator")
            fallbackValue: SettingsData.widgetDefaults("battery").batterySeparator
            onValueSelected: selected => root.page.set("batterySeparator", selected)
        }

        SettingsNavRow {
            iconName: "battery_alert"
            title: I18n.tr("Low threshold")
            onClicked: keyboard => {
                SettingsSearchService.navigateToSection("batteryAlerts");
                root.page.parentModal?.navigateTo("battery", keyboard);
            }
        }
    }

    SettingsCard {
        settingKey: "barWidgetBatteryDevices"
        title: I18n.tr("Entries", "battery bar widget: ordered list of batteries and devices shown in the bar")

        BatteryDeviceEditor {
            settingKey: "barWidgetBatterySystem"
            saved: root.page.value("batteryDevices")
            devices: BatteryService.peripheralDevices
            onEntriesEdited: entries => root.page.set("batteryDevices", entries)

            systemDetails: Component { // search: BatteryService.batteryAvailable
                Column {
                    width: parent.width
                    spacing: Theme.spacingXS

                    BarToggle {
                        key: "showBatteryPercent"
                        text: I18n.tr("Show percentage")
                    }

                    BarToggle {
                        key: "showBatteryPercentOnlyOnBattery"
                        visible: root.page.value("showBatteryPercent")
                        text: I18n.tr("Only on battery")
                    }

                    BarToggle {
                        key: "showBatteryTime"
                        text: I18n.tr("Show remaining time")
                    }

                    BarToggle {
                        key: "showBatteryTimeOnlyOnBattery"
                        visible: root.page.value("showBatteryTime")
                        text: I18n.tr("Only on battery")
                    }

                    BarToggle {
                        key: "showBatteryPowerCharging"
                        text: I18n.tr("Show charge rate", "Battery bar widget setting: show how many watts are going into the battery while charging")
                    }

                    BarToggle {
                        key: "showBatteryPowerDischarging"
                        text: I18n.tr("Show discharge rate", "Battery bar widget setting: show how many watts the system is drawing from the battery")
                    }

                    SettingsButtonGroupRow {
                        width: parent.width
                        paintBackground: false
                        resetStore: root.page
                        resetKeys: ["batteryStyle"]
                        text: I18n.tr("Battery style")
                        model: [I18n.tr("Icon", "battery widget: system battery glyph"), I18n.tr("Solid", "island settings: filled battery meter style"), I18n.tr("Circle", "island settings: circular battery meter style"), I18n.tr("Duo", "battery meter style: open battery arc around the network glyph")]
                        values: ["icon", "solid", "circle", "duo"]
                        value: root.page.value("batteryStyle")
                        fallbackValue: SettingsData.widgetDefaults("battery").batteryStyle
                        onValueSelected: selected => root.page.set("batteryStyle", selected)
                    }

                    SettingsButtonGroupRow {
                        width: parent.width
                        visible: root.page.value("batteryStyle") !== "duo"
                        paintBackground: false
                        resetStore: root.directionStore
                        resetKeys: ["batteryDirection"]
                        text: I18n.tr("Direction", "battery bar widget: orientation of the battery glyph")
                        model: [I18n.tr("Horizontal", "battery bar widget direction"), I18n.tr("Vertical", "battery bar widget direction")]
                        values: ["horizontal", "vertical"]
                        value: root.direction
                        fallbackValue: root.defaultDirection
                        onValueSelected: selected => root.page.set("batteryDirection", selected)
                    }
                }
            }
        }
    }

    SettingsCard {
        iconName: "web_asset"
        title: I18n.tr("Popout", "battery settings: card title for the battery popout appearance")
        settingKey: "batteryPopout"
        tags: ["battery", "popout", "appearance", "style", "gauge", "line", "ring", "card", "power", "profile", "circle", "segments", "buttons"]
        visible: root.popoutHasGauge || PowerProfileWatcher.available

        SettingsButtonGroupRow {
            settingKey: "batteryPopoutStyle"
            tags: ["battery", "popout", "style", "gauge", "line", "ring", "card"]
            visible: root.popoutHasGauge
            text: I18n.tr("Style", "battery settings: style of the battery popout gauge")
            model: [I18n.tr("Line", "battery settings: popout gauge style option"), I18n.tr("Ring", "noun, battery widget ring gauge style option"), I18n.tr("Card", "battery settings: popout gauge style option, filled card")]
            values: Spec.BATTERY_POPOUT_STYLES
            value: SettingsData.batteryPopoutStyle
            onValueSelected: value => SettingsData.set("batteryPopoutStyle", value)
        }

        SettingsButtonGroupRow {
            settingKey: "batteryPopoutPowerStyle"
            tags: ["battery", "popout", "power", "profile", "style", "circle", "segments", "buttons"]
            visible: PowerProfileWatcher.available
            text: I18n.tr("Power profile")
            model: [I18n.tr("Circle", "battery settings: popout power profile style option"), I18n.tr("Segments", "battery settings: popout power profile style option")]
            values: Spec.BATTERY_POPOUT_POWER_STYLES
            value: SettingsData.batteryPopoutPowerStyle
            onValueSelected: value => SettingsData.set("batteryPopoutPowerStyle", value)
        }
    }
}
