import QtQuick
import qs.Common
import qs.DCommon.Widgets

FocusScope {
    id: root

    property var pluginService: null

    implicitHeight: settingsColumn.implicitHeight
    height: implicitHeight

    Column {
        id: settingsColumn
        anchors.fill: parent
        anchors.margins: 16
        spacing: Theme.spacingL

        Text {
            text: "Quick Notes Settings"
            font.pixelSize: 18
            font.weight: Theme.fontWeightMedium
            color: Theme.surfaceText
        }

        Text {
            text: "Demonstrates the plugin state API — notes are stored in a separate state file (quickNotesExample_state.json) rather than plugin_settings.json."
            font.pixelSize: 14
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
            width: parent.width - 32
        }

        Rectangle {
            width: parent.width - 32
            height: 1
            color: Theme.outlineVariant
        }

        Column {
            spacing: Theme.spacingM
            width: parent.width - 32

            Text {
                text: "Trigger Configuration"
                font.pixelSize: 16
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceText
            }

            Row {
                spacing: Theme.spacingM
                anchors.left: parent.left
                anchors.right: parent.right

                Text {
                    text: "Trigger:"
                    font.pixelSize: 14
                    color: Theme.surfaceText
                    anchors.verticalCenter: parent.verticalCenter
                }

                DTextField {
                    id: triggerField
                    width: 100
                    height: 40
                    text: loadSettings("trigger", "n")
                    placeholderText: "n"

                    onTextEdited: {
                        saveSettings("trigger", text.trim() || "n");
                    }
                }
            }
        }

        Rectangle {
            width: parent.width - 32
            height: 1
            color: Theme.outlineVariant
        }

        Column {
            spacing: Theme.spacingM
            width: parent.width - 32

            Text {
                text: "Storage"
                font.pixelSize: 16
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceText
            }

            Row {
                spacing: Theme.spacingM

                Text {
                    text: "Max notes:"
                    font.pixelSize: 14
                    color: Theme.surfaceText
                    anchors.verticalCenter: parent.verticalCenter
                }

                DTextField {
                    id: maxNotesField
                    width: 80
                    height: 40
                    text: loadSettings("maxNotes", 50).toString()
                    placeholderText: "50"

                    onTextEdited: {
                        const val = parseInt(text);
                        if (!isNaN(val) && val > 0)
                            saveSettings("maxNotes", val);
                    }
                }
            }

            Text {
                text: {
                    const count = loadState("notes", []).length;
                    return "Currently storing " + count + " note(s)";
                }
                font.pixelSize: 12
                color: Theme.surfaceVariantText
            }

            Rectangle {
                width: clearRow.implicitWidth + 24
                height: clearRow.implicitHeight + 16
                radius: 8
                color: clearMouseArea.containsMouse ? Theme.withAlpha(Theme.error, 0.25) : Theme.withAlpha(Theme.error, 0.19)

                Row {
                    id: clearRow
                    anchors.centerIn: parent
                    spacing: Theme.spacingS

                    Text {
                        text: "🗑"
                        font.pixelSize: 14
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: "Clear all notes"
                        font.pixelSize: 14
                        color: Theme.error
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                MouseArea {
                    id: clearMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (pluginService) {
                            pluginService.clearPluginState("quickNotesExample");
                        }
                    }
                }
            }
        }

        Rectangle {
            width: parent.width - 32
            height: 1
            color: Theme.outlineVariant
        }

        Column {
            spacing: Theme.spacingS
            width: parent.width - 32

            Text {
                text: "API Usage (for plugin developers):"
                font.pixelSize: 14
                font.weight: Theme.fontWeightMedium
                color: Theme.surfaceText
            }

            Column {
                spacing: Theme.spacingXS
                leftPadding: 16
                bottomPadding: 24

                Text {
                    text: "• pluginService.savePluginState(id, key, value)"
                    font.pixelSize: 12
                    color: Theme.surfaceVariantText
                    font.family: "monospace"
                }

                Text {
                    text: "  Writes to ~/.local/state/.../id_state.json"
                    font.pixelSize: 11
                    color: Theme.surfaceVariantText
                }

                Text {
                    text: "• pluginService.loadPluginState(id, key, default)"
                    font.pixelSize: 12
                    color: Theme.surfaceVariantText
                    font.family: "monospace"
                }

                Text {
                    text: "  Reads from the per-plugin state file"
                    font.pixelSize: 11
                    color: Theme.surfaceVariantText
                }

                Text {
                    text: "• pluginService.clearPluginState(id)"
                    font.pixelSize: 12
                    color: Theme.surfaceVariantText
                    font.family: "monospace"
                }

                Text {
                    text: "  Clears all state for a plugin"
                    font.pixelSize: 11
                    color: Theme.surfaceVariantText
                }

                Text {
                    text: "• pluginService.removePluginStateKey(id, key)"
                    font.pixelSize: 12
                    color: Theme.surfaceVariantText
                    font.family: "monospace"
                }

                Text {
                    text: "  Removes a single key from plugin state"
                    font.pixelSize: 11
                    color: Theme.surfaceVariantText
                }
            }
        }
    }

    function saveSettings(key, value) {
        if (pluginService)
            pluginService.savePluginData("quickNotesExample", key, value);
    }

    function loadSettings(key, defaultValue) {
        if (pluginService)
            return pluginService.loadPluginData("quickNotesExample", key, defaultValue);
        return defaultValue;
    }

    function loadState(key, defaultValue) {
        if (pluginService)
            return pluginService.loadPluginState("quickNotesExample", key, defaultValue);
        return defaultValue;
    }
}
