import QtQuick
import qs.Common

// One label per DateFormats.PRESETS entry; translations stay in QML so the extractor sees them.
QtObject {
    readonly property var presets: [I18n.tr("Day date", "date format option"), I18n.tr("Day month date", "date format option"), I18n.tr("Month date", "date format option"), I18n.tr("Numeric (M/D)", "date format option"), I18n.tr("Numeric (D/M)", "date format option"), I18n.tr("Full with year", "date format option"), I18n.tr("ISO date", "date format option"), I18n.tr("Full day & month", "date format option")]
    readonly property string custom: I18n.tr("Custom", "date format option") + "…"
}
