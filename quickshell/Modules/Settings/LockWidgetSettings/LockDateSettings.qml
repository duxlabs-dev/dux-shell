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

        readonly property var formats: ["region", "short", "long"]
        readonly property DateFormatLabels labels: DateFormatLabels {}
        readonly property string customOption: labels.custom
        property bool editingCustom: false

        text: I18n.tr("Date format", "lock screen date widget dropdown")
        options: [I18n.tr("Follow region", "date format option: use the Region page's date format"), I18n.tr("Short", "date format option"), I18n.tr("Long", "date format option"), customOption]
        currentValue: {
            if (SettingsData.lockDateFormat)
                return I18n.tr("Custom", "date format option") + ": " + SettingsData.lockDateFormat;
            return options[formats.indexOf(root.cfg.format ?? "long")] ?? options[2];
        }
        onValueChanged: value => {
            editingCustom = value === customOption;
            if (editingCustom)
                return;
            // lockDateFormat wins over the instance format, so leaving Custom clears it.
            SettingsData.set("lockDateFormat", "");
            root.updateConfig("format", formats[options.indexOf(value)] ?? "long");
        }

        body: Loader {
            width: parent.width
            height: active ? implicitHeight : 0
            active: formatRow.editingCustom || SettingsData.lockDateFormat !== ""
            visible: active

            sourceComponent: SettingsDateFormatEditor {
                format: SettingsData.lockDateFormat
                placeholderText: I18n.tr("Enter custom lock screen format (e.g., dddd, MMMM d)")
                onFormatPicked: format => SettingsData.set("lockDateFormat", format)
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
