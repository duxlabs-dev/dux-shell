import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    // The commands run only when the dynamic theme is generated from an image
    readonly property string blockedReason: {
        if (SettingsReason.matugen !== "")
            return SettingsReason.matugen;
        if (Theme.currentTheme !== Theme.dynamic || Theme.currentThemeCategory === "registry")
            return SettingsReason.requires(I18n.tr("Dynamic", "dynamic theme name"));
        return Theme.wallpaperIsImage ? "" : I18n.tr("Requires an image wallpaper", "reason shown when there is no image to take theme colors from");
    }

    Component.onCompleted: {
        if (!PaletteInjectService.loaded)
            PaletteInjectService.load();
    }

    SettingsPage {
        id: mainColumn

        SettingsNoteRow {
            visible: root.blockedReason !== ""
            text: root.blockedReason
        }

        SettingsDeferred {
            when: Theme.matugenAvailable

            SettingsCard {
                width: parent.width
                iconName: "colorize"
                settingKey: "paletteInject"
                description: I18n.tr("Run an external command on each wallpaper change and merge its JSON palette into %1 under a namespace, so templates can use e.g. %2. The command receives the wallpaper as %3 and the mode as %4.", "injected palettes settings description, %1 is matugen, %2 a template placeholder, %3 and %4 placeholder and variable pairs").arg("matugen").arg("{{name.color0}}").arg("{image} / $DMS_WALLPAPER").arg("{mode} / $DMS_MODE")
                tags: ["palette", "matugen", "inject", "namespace", "command", "template", "color"]

                SettingsRow {
                    visible: PaletteInjectService.palettes.length === 0
                    subtitle: I18n.tr("No palettes configured. Use + to add one.", "injected palettes empty state")
                }

                Repeater {
                    model: PaletteInjectService.palettes

                    delegate: Column {
                        id: paletteItem
                        required property var modelData
                        required property int index

                        width: parent?.width ?? 0
                        spacing: SettingsMetrics.groupGap

                        SettingsRow {
                            title: paletteItem.modelData.namespace || I18n.tr("Palette %1", "palette heading, %1 is the palette number").arg(paletteItem.index + 1)

                            DToggle {
                                hideText: true
                                checked: paletteItem.modelData.enabled !== false
                                onToggled: checked => PaletteInjectService.updatePalette(paletteItem.index, "enabled", checked)
                            }

                            DActionButton {
                                iconName: "delete"
                                iconColor: Theme.error
                                Accessible.name: I18n.tr("Remove")
                                onClicked: PaletteInjectService.removePalette(paletteItem.index)
                            }
                        }

                        SettingsFieldRow {
                            SettingsField {
                                leftIconName: "label"
                                labelText: I18n.tr("Name")
                                placeholderText: I18n.tr("Palette name", "injected palette name field placeholder, also the matugen namespace")
                                text: paletteItem.modelData.namespace || ""
                                onEditingFinished: PaletteInjectService.updatePalette(paletteItem.index, "namespace", text)
                            }
                        }

                        SettingsFieldRow {
                            SettingsField {
                                leftIconName: "terminal"
                                labelText: I18n.tr("Command")
                                text: paletteItem.modelData.command || ""
                                onEditingFinished: PaletteInjectService.updatePalette(paletteItem.index, "command", text)
                            }
                        }

                        SettingsFieldRow {
                            SettingsField {
                                leftIconName: "data_array"
                                labelText: I18n.tr("Arguments", "injected palette command arguments field label")
                                supportingText: I18n.tr("Space-separated; {image} and {mode} are substituted", "injected palette arguments field hint, {image} and {mode} stay as is")
                                text: PaletteInjectService.argsText(paletteItem.modelData)
                                onEditingFinished: PaletteInjectService.updatePalette(paletteItem.index, "args", PaletteInjectService.argsFromText(text))
                            }
                        }

                        SettingsFieldRow {
                            SettingsField {
                                leftIconName: "description"
                                labelText: I18n.tr("JSON output path", "injected palette field label, file the command writes its palette to")
                                supportingText: I18n.tr("File the command writes; leave empty to read stdout", "injected palette JSON output path hint")
                                text: paletteItem.modelData.output_file || ""
                                onEditingFinished: PaletteInjectService.updatePalette(paletteItem.index, "output_file", text)
                            }
                        }
                    }
                }
            }
        }

        SettingsFabBar {
            shown: Theme.matugenAvailable

            DFab {
                text: I18n.tr("Add palette", "injected palettes add button")
                iconName: "add"
                onClicked: PaletteInjectService.addPalette()
            }
        }
    }
}
