import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "../../../Common/DateFormats.js" as DateFormats

SettingsDropdownRow {
    id: root

    property string format: ""
    property string defaultLabel: I18n.tr("System default", "date format option")
    // What an empty format shows in the preview; a Locale.FormatType or a format string.
    property var defaultFormat: DateFormats.DEFAULT_DATE
    property string placeholderText: ""
    property bool editingCustom: false
    readonly property bool showCustom: editingCustom || DateFormats.isCustom(format)
    readonly property string preview: I18n.tr("Preview: %1", "date format setting description, %1 is the current date formatted").arg(new Date().toLocaleDateString(I18n.locale(), format || defaultFormat))
    readonly property DateFormatLabels labels: DateFormatLabels {}
    readonly property string customOption: labels.custom
    readonly property var presetLabels: labels.presets

    signal formatPicked(string format)

    onFormatChanged: {
        if (!format)
            editingCustom = false;
    }

    description: preview
    options: [defaultLabel].concat(presetLabels, [customOption])
    currentValue: DateFormats.labelFor(format, presetLabels, defaultLabel, I18n.tr("Custom", "date format option"))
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

        sourceComponent: SettingsDateFormatEditor {
            format: root.format
            placeholderText: root.placeholderText
            onFormatPicked: format => {
                root.editingCustom = true;
                root.formatPicked(format);
            }
        }
    }
}
