import QtQuick
import qs.Common
import qs.DCommon.Widgets

Column {
    id: root

    width: parent?.width ?? 0
    spacing: Theme.spacingXS

    StyledText {
        text: I18n.tr("Format legend")
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.primary
        font.weight: Theme.fontWeightMedium
    }

    Grid {
        id: formatLegend

        readonly property string day: I18n.tr("Day", "date format legend, calendar day")
        readonly property string month: I18n.tr("Month", "date format legend, calendar month")
        readonly property string year: I18n.tr("Year", "date format legend, calendar year")
        readonly property string thisYear: new Date().getFullYear().toString()
        readonly property var entries: [["d", day, "1-31"], ["dd", day, "01-31"], ["ddd", day, I18n.locale().dayName(1, Locale.ShortFormat)], ["dddd", day, I18n.locale().dayName(1, Locale.LongFormat)], ["M", month, "1-12"], ["MM", month, "01-12"], ["MMM", month, I18n.locale().monthName(0, Locale.ShortFormat)], ["MMMM", month, I18n.locale().monthName(0, Locale.LongFormat)], ["yy", year, thisYear.slice(-2)], ["yyyy", year, thisYear]]

        width: parent.width
        columns: 2
        rows: 5
        flow: Grid.TopToBottom
        columnSpacing: Theme.spacingL
        rowSpacing: Theme.spacingXXS

        Repeater {
            model: formatLegend.entries

            StyledText {
                required property var modelData

                width: (formatLegend.width - formatLegend.columnSpacing) / 2
                text: "• %1 - %2 (%3)".arg(modelData[0]).arg(modelData[1]).arg(modelData[2])
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }
        }
    }
}
