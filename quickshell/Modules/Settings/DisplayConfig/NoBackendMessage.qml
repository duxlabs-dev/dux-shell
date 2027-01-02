import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets

SettingsCard {
    SettingsRow {
        iconName: "monitor"
        iconColor: Theme.surfaceVariantText
        title: I18n.tr("Arrangement")
        subtitle: I18n.tr("Display configuration is not available. WLR output management protocol not supported.")
    }
}
