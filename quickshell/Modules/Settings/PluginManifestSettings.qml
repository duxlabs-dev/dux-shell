pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modals.FileBrowser
import qs.Modules.Settings.Widgets
import "../../Common/PluginManifestSettings.js" as ManifestSettings

// Plugin settings that plugin.json declares as data: the shell draws the rows and stores the
// values, and no code of the plugin runs here. Goes straight into a SettingsCard, so its rows
// group with the card's own.
Repeater {
    id: root

    required property string pluginId
    readonly property var specs: PluginService.availablePlugins[pluginId]?.manifestSettings ?? []
    property var values: ({})

    function reload() {
        values = ManifestSettings.resolve(specs, SettingsData.getPluginSettingsForPlugin(pluginId));
    }

    function save(key, value) {
        if (values[key] === value)
            return;
        PluginService.savePluginData(pluginId, key, value);
    }

    function tr(text) {
        return text ? I18n.trFor(pluginId, text) : "";
    }

    onSpecsChanged: reload()
    Component.onCompleted: reload()

    readonly property Connections dataWatcher: Connections {
        target: PluginService

        function onPluginDataChanged(changedId) {
            if (changedId === root.pluginId)
                root.reload();
        }
    }

    model: specs

    // A row whose condition does not hold is gone, not greyed out.
    delegate: Loader {
        id: row

        required property var modelData
        readonly property var spec: modelData

        width: parent?.width ?? 0
        active: ManifestSettings.visible(modelData, root.values)
        visible: active
        sourceComponent: {
            switch (modelData.type) {
            case "toggle":
                return root.toggleRow;
            case "choice":
                return root.choiceRow;
            case "number":
                return root.numberRow;
            case "color":
                return root.colorRow;
            case "file":
            case "folder":
                return root.pathRow;
            }
            return root.stringRow;
        }
    }

    readonly property Component toggleRow: Component {

        SettingsToggleRow {
            readonly property var spec: parent.spec
            groupItem: parent
            width: parent.width
            text: root.tr(spec.text)
            description: root.tr(spec.description)
            checked: root.values[spec.key] === true
            onToggled: checked => root.save(spec.key, checked)
        }
    }

    readonly property Component choiceRow: Component {

        SettingsDropdownRow {
            readonly property var spec: parent.spec
            groupItem: parent
            width: parent.width
            readonly property var labels: spec.choices.map(choice => root.tr(choice.text))
            text: root.tr(spec.text)
            description: root.tr(spec.description)
            options: labels
            currentValue: labels[spec.choices.findIndex(choice => choice.value === root.values[spec.key])] ?? ""
            onValueChanged: value => {
                const index = labels.indexOf(value);
                if (index >= 0)
                    root.save(spec.key, spec.choices[index].value);
            }
        }
    }

    readonly property Component numberRow: Component {

        SettingsSliderRow {
            readonly property var spec: parent.spec
            groupItem: parent
            width: parent.width
            text: root.tr(spec.text)
            description: root.tr(spec.description)
            minimum: spec.min
            maximum: spec.max
            step: spec.step
            unit: spec.unit
            value: root.values[spec.key] ?? spec.def
            onSliderDragFinished: finalValue => root.save(spec.key, finalValue)
        }
    }

    readonly property Component stringRow: Component {

        SettingsTextFieldRow {
            readonly property var spec: parent.spec
            groupItem: parent
            width: parent.width
            readonly property string stored: root.values[spec.key] ?? ""
            text: root.tr(spec.text)
            description: root.tr(spec.description)
            placeholderText: spec.placeholder ?? ""
            maximumLength: 4096
            onStoredChanged: {
                if (value !== stored)
                    value = stored;
            }
            Component.onCompleted: value = stored
            onEditingFinished: text => root.save(spec.key, text)
        }
    }

    readonly property Component pathRow: Component {

        SettingsTextFieldRow {
            id: field

            readonly property var spec: parent.spec
            groupItem: parent
            width: parent.width
            readonly property string stored: root.values[spec.key] ?? ""
            text: root.tr(spec.text)
            description: root.tr(spec.description)
            maximumLength: 4096
            onStoredChanged: {
                if (value !== stored)
                    value = stored;
            }
            Component.onCompleted: value = stored
            onEditingFinished: text => root.save(spec.key, text)

            actions: DIconButton {
                iconName: field.spec.type === "folder" ? "folder_open" : "file_open"
                onClicked: browser.open()

                FileBrowserSurfaceModal {
                    id: browser
                    browserTitle: field.text
                    browserType: "generic"
                    folderMode: field.spec.type === "folder"
                    onFileSelected: path => root.save(field.spec.key, path)
                }
            }
        }
    }

    readonly property Component colorRow: Component {

        SettingsRow {
            id: swatchRow

            readonly property var spec: parent.spec
            groupItem: parent
            width: parent.width
            readonly property string stored: root.values[spec.key] ?? ""
            title: root.tr(spec.text)
            subtitle: root.tr(spec.description)
            clickable: true
            onClicked: {
                PopoutService.colorPickerModal.selectedColor = stored || Theme.primary;
                PopoutService.colorPickerModal.pickerTitle = title;
                PopoutService.colorPickerModal.onColorSelectedCallback = selected => root.save(spec.key, selected.toString());
                PopoutService.colorPickerModal.show(true);
            }

            Rectangle {
                width: Theme.iconSizeLarge
                height: Theme.iconSizeLarge
                radius: width / 2
                color: swatchRow.stored || Theme.primary
                border.color: Theme.outlineVariant
                border.width: Theme.outlineWidth
            }
        }
    }
}
