import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import qs.Modules.Settings.DesktopWidgetSettings

DesktopWidgetInstanceSettings {
    id: root

    showAppearance: false

    SettingsToggleRow {
        text: I18n.tr("Show date")
        checked: root.instanceData?.enabled !== false
        onToggled: checked => SettingsData.updateDesktopWidgetInstance(root.instanceId, {
                enabled: checked
            })
    }

    SettingsDropdownRow {
        id: formatRow

        readonly property var formats: ["region", "short", "long", "custom"]
        readonly property string customOption: I18n.tr("Custom", "date format option") + "…"
        readonly property string format: root.cfg.format ?? (SettingsData.lockDateFormat ? "custom" : "long")
        readonly property string customFormat: root.cfg.customFormat || SettingsData.lockDateFormat

        text: I18n.tr("Date format", "lock screen date widget dropdown")
        options: [I18n.tr("Follow region", "date format option: use the Region page's date format"), I18n.tr("Short", "date format option"), I18n.tr("Long", "date format option"), customOption]
        currentValue: {
            if (format === "custom" && customFormat)
                return I18n.tr("Custom", "date format option") + ": " + customFormat;
            return options[formats.indexOf(format)] ?? options[2];
        }
        onValueChanged: value => root.updateConfig("format", formats[options.indexOf(value)] ?? "long")

        body: Loader {
            width: parent.width
            height: active ? implicitHeight : 0
            active: formatRow.format === "custom"
            visible: active

            sourceComponent: SettingsDateFormatEditor {
                format: formatRow.customFormat
                placeholderText: I18n.tr("Enter custom lock screen format (e.g., dddd, MMMM d)")
                onFormatPicked: format => root.updateConfig("customFormat", format)
            }
        }
    }

    SettingsColorPicker {
        showDefault: true
        colorMode: root.cfg.colorMode ?? "default"
        customColor: root.cfg.customColor ?? "#ffffff"
        onColorModeSelected: mode => root.updateConfig("colorMode", mode)
        onCustomColorSelected: selectedColor => root.updateConfig("customColor", selectedColor.toString())
    }
}
