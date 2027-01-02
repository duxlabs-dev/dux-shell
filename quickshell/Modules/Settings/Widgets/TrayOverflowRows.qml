import QtQuick
import qs.Common

Column {
    id: root

    required property var page
    property string blockedReason: ""
    readonly property bool autoOverflow: page.value("trayAutoOverflow")
    // Rows inside a column miss the card's search highlight unless they take it from the group
    readonly property var group: parent?.parent
    readonly property bool lit: group?.highlighted ?? false

    width: parent?.width ?? 0
    spacing: SettingsMetrics.groupGap

    SettingsToggleRow {
        highlighted: root.lit
        text: I18n.tr("Auto overflow")
        disabledReason: root.blockedReason
        checked: root.autoOverflow
        onToggled: checked => root.page.set("trayAutoOverflow", checked)
    }

    SettingsSliderRow {
        highlighted: root.lit
        visible: root.autoOverflow
        disabledReason: root.blockedReason
        resetStore: root.page
        resetKeys: ["trayMaxVisibleItems"]
        text: I18n.tr("Max visible")
        unit: ""
        minimumLabel: I18n.tr("Auto")
        value: root.page.value("trayMaxVisibleItems")
        minimum: 0
        maximum: 20
        onSliderValueChanged: newValue => root.page.set("trayMaxVisibleItems", newValue)
    }
}
