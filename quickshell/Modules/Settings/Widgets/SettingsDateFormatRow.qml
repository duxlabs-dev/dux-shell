import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "../../../Common/DateFormats.js" as DateFormats

SettingsDropdownRow {
    id: root

    property string format: ""
    property string defaultLabel: I18n.tr("System default", "date format option")
    // What an empty format shows in the preview; a Locale.FormatType or a format string.
    property var defaultFormat: "ddd d"
    property string placeholderText: ""
    property bool editingCustom: false
    readonly property bool showCustom: editingCustom || DateFormats.isCustom(format)
    readonly property string preview: I18n.tr("Preview: %1", "date format setting description, %1 is the current date formatted").arg(new Date().toLocaleDateString(I18n.locale(), format || defaultFormat))
    readonly property string customOption: I18n.tr("Custom", "date format option") + "…"
    readonly property var presetLabels: [I18n.tr("Day date", "date format option"), I18n.tr("Day month date", "date format option"), I18n.tr("Month date", "date format option"), I18n.tr("Numeric (M/D)", "date format option"), I18n.tr("Numeric (D/M)", "date format option"), I18n.tr("Full with year", "date format option"), I18n.tr("ISO date", "date format option"), I18n.tr("Full day & month", "date format option")]

    signal formatPicked(string format)

    description: preview
    options: [defaultLabel].concat(presetLabels, [customOption])
    currentValue: DateFormats.labelFor(format, presetLabels, defaultLabel, I18n.tr("Custom"))
    onValueChanged: value => {
        root.editingCustom = value === root.customOption;
        if (root.editingCustom)
            return;
        const picked = DateFormats.formatFor(value, root.presetLabels, root.defaultLabel);
        if (picked !== undefined)
            root.formatPicked(picked);
    }

    body: Loader {
        width: parent.width
        height: active ? implicitHeight : 0
        active: root.showCustom
        visible: active

        sourceComponent: Column {
            width: parent?.width ?? 0
            spacing: Theme.spacingS

            DTextField {
                width: parent.width
                outlined: true
                leftIconName: "calendar_today"
                labelText: I18n.tr("Format")
                placeholderText: root.placeholderText
                text: root.format
                onTextChanged: {
                    if (text && text !== root.format)
                        root.formatPicked(text);
                }
            }

            SettingsDateFormatLegend {}
        }
    }
}
