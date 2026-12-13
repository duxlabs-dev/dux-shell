import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null

    SettingsPage {
        SettingsCard {
            tab: "theme"
            tags: ["font", "fonts", "family", "text", "typography", "monospace"]
            title: I18n.tr("Typography", "settings card title for font options")
            settingKey: "typography"
            iconName: "text_fields"

            SettingsRow {
                body: Column {
                    width: parent.width
                    spacing: Theme.spacingXS

                    StyledText {
                        width: parent.width
                        text: "Aa Bb Cc 123"
                        font.family: Theme.resolvedFontFamily(SettingsData.fontFamily)
                        font.pixelSize: Theme.fontSizeXXLarge
                        color: Theme.surfaceText
                        elide: Text.ElideRight
                    }

                    StyledText {
                        width: parent.width
                        text: "Display Aa Bb Cc"
                        fontToken: "display"
                        font.pixelSize: Theme.fontSizeXLarge
                        color: Theme.surfaceText
                        elide: Text.ElideRight
                    }

                    StyledText {
                        width: parent.width
                        text: I18n.tr("The quick brown fox jumps over the lazy dog")
                        font.family: Theme.resolvedFontFamily(SettingsData.fontFamily)
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.surfaceText
                        elide: Text.ElideRight
                    }

                    StyledText {
                        width: parent.width
                        text: "monospace { code: 0x1F; }"
                        font.family: Theme.resolvedMonoFontFamily(SettingsData.monoFontFamily)
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        elide: Text.ElideRight
                    }
                }
            }

            SettingsFontDropdownRow {
                tab: "theme"
                tags: ["font", "fonts", "family", "normal", "text"]
                settingKey: "fontFamily"
                text: I18n.tr("Family", "font family dropdown label")
                maxPopupHeight: 400
                currentFont: SettingsData.fontFamily
                onFontSelected: family => SettingsData.set("fontFamily", family || Theme.defaultFontFamily)
            }

            SettingsSliderRow {
                tab: "theme"
                tags: ["font", "weight", "bold", "light"]
                settingKey: "fontWeight"
                text: I18n.tr("Weight", "font weight slider label")
                minimum: Font.Thin
                maximum: Font.Black
                step: 100
                showStops: true
                unit: ""
                value: SettingsData.fontWeight
                onSliderValueChanged: newValue => SettingsData.set("fontWeight", newValue)
            }

            SettingsSliderRow {
                tab: "theme"
                tags: ["font", "scale", "size", "zoom"]
                settingKey: "fontScale"
                text: I18n.tr("Scale", "noun, font scale slider and display scale setting label")
                minimum: 75
                maximum: 150
                value: Math.round(SettingsData.fontScale * 100)
                onSliderValueChanged: newValue => SettingsData.set("fontScale", newValue / 100)
            }
            SettingsFontDropdownRow {
                tab: "theme"
                tags: ["font", "monospace", "code", "terminal", "process"]
                settingKey: "monoFontFamily"
                text: I18n.tr("Monospace family")
                maxPopupHeight: 400
                defaultFamily: Theme.defaultMonoFontFamily
                defaultPreviewFamily: Theme.resolvedMonoFontFamily(defaultFamily)
                currentFont: SettingsData.monoFontFamily
                onFontSelected: family => SettingsData.set("monoFontFamily", family || Theme.defaultMonoFontFamily)
            }

            SettingsFontDropdownRow {
                tab: "theme"
                tags: ["font", "display", "stylistic", "serif", "title", "headline"]
                settingKey: "displayFontFamily"
                text: I18n.tr("Display family")
                maxPopupHeight: 400
                defaultFamily: Theme.defaultDisplayFontFamily
                currentFont: SettingsData.displayFontFamily
                onFontSelected: family => SettingsData.set("displayFontFamily", family || Theme.defaultDisplayFontFamily)
            }
        }
    }
}
