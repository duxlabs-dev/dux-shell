import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets

Column {
    id: root

    property var page: null

    width: parent?.width ?? 0
    spacing: Theme.spacingL

    SettingsCard {
        settingKey: "barWidgetInputMethod"

        SettingsToggleRow {
            text: I18n.tr("Show name")
            checked: root.page.value("inputMethodNameShowName")
            onToggled: checked => root.page.set("inputMethodNameShowName", checked)
        }

        SettingsToggleRow {
            visible: root.page.value("inputMethodNameShowName")
            text: I18n.tr("Short name", "input method bar widget: show e.g. us-intl instead of the full name")
            checked: root.page.value("inputMethodNameShortMode")
            onToggled: checked => root.page.set("inputMethodNameShortMode", checked)
        }

        SettingsToggleRow {
            text: I18n.tr("Show icon")
            checked: root.page.value("inputMethodNameShowIcon")
            onToggled: checked => root.page.set("inputMethodNameShowIcon", checked)
        }
    }
}
