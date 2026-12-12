import QtQuick
import qs.Common
import qs.DCommon.Widgets

Column {
    id: root

    property string format: ""
    property string placeholderText: ""

    signal formatPicked(string format)

    width: parent?.width ?? 0
    spacing: Theme.spacingS

    DTextField {
        width: parent.width
        outlined: true
        leftIconName: "calendar_today"
        labelText: I18n.tr("Format", "noun, time or date format setting label")
        placeholderText: root.placeholderText
        text: root.format
        onEditingFinished: {
            if (text && text !== root.format)
                root.formatPicked(text);
        }
    }

    SettingsDateFormatLegend {}
}
