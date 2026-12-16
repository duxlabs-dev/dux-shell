import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import qs.Modules.Settings.DesktopWidgetSettings
import "../../../Common/DateFormats.js" as DateFormats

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

        readonly property var styles: ["region", "short", "long"]
        readonly property var styleLabels: [I18n.tr("Follow region", "date format option: use the Region page's date format"), I18n.tr("Short", "date format option"), I18n.tr("Long", "date format option")]
        readonly property DateFormatLabels labels: DateFormatLabels {}
        readonly property string format: root.cfg.format ?? (SettingsData.lockDateFormat ? "custom" : "long")
        readonly property string customFormat: root.cfg.customFormat || SettingsData.lockDateFormat
        property bool editingCustom: false
        readonly property bool showCustom: format === "custom" && (editingCustom || !customFormat || DateFormats.isCustom(customFormat))

        text: I18n.tr("Date format", "lock screen date widget dropdown")
        options: styleLabels.concat(labels.presets, [labels.custom])
        currentValue: {
            if (format !== "custom")
                return styleLabels[styles.indexOf(format)] ?? styleLabels[2];
            if (!customFormat)
                return labels.custom;
            if (showCustom)
                return I18n.tr("Custom", "date format option") + ": " + customFormat;
            return DateFormats.labelFor(customFormat, labels.presets, "", "");
        }
        onValueChanged: value => {
            editingCustom = value === labels.custom;
            if (editingCustom) {
                root.updateConfig("format", "custom");
                return;
            }
            const style = styles[styleLabels.indexOf(value)];
            if (style) {
                root.updateConfig("format", style);
                return;
            }
            const preset = DateFormats.formatFor(value, labels.presets, "");
            if (preset)
                SettingsData.updateDesktopWidgetInstanceConfig(root.instanceId, {
                    format: "custom",
                    customFormat: preset
                });
        }

        body: Loader {
            width: parent.width
            height: active ? implicitHeight : 0
            active: formatRow.showCustom
            visible: active

            sourceComponent: SettingsDateFormatEditor {
                format: formatRow.customFormat
                placeholderText: I18n.tr("Enter custom lock screen format (e.g., dddd, MMMM d)")
                onFormatPicked: format => {
                    formatRow.editingCustom = true;
                    root.updateConfig("customFormat", format);
                }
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
