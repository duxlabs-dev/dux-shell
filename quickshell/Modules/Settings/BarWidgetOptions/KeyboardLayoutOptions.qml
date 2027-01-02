import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets
import qs.DCommon.Widgets

Column {
    id: root

    property var page: null
    property string newOverrideRaw: ""
    property string newOverrideLabel: ""

    readonly property var overrides: root.page.value("keyboardLayoutNameLabelOverrides") ?? ({})
    readonly property var overridesModel: Object.keys(overrides).sort().map(raw => ({
                "raw": raw,
                "label": overrides[raw]
            }))
    // Vertical bars draw a short code, which only Hyprland's compact name changes.
    readonly property bool compactApplies: !root.page.vertical || CompositorService.isHyprland

    width: parent?.width ?? 0
    spacing: Theme.spacingL

    function addOverride() {
        const raw = newOverrideRaw.trim();
        const label = newOverrideLabel.trim();
        if (!raw || !label)
            return;
        const updated = Object.assign({}, overrides);
        updated[raw] = label;
        root.page.set("keyboardLayoutNameLabelOverrides", updated);
        root.newOverrideRaw = "";
        root.newOverrideLabel = "";
    }

    function removeOverride(raw) {
        const updated = Object.assign({}, overrides);
        delete updated[raw];
        root.page.set("keyboardLayoutNameLabelOverrides", updated);
    }

    SettingsCard {
        settingKey: "barWidgetKeyboardLayout"

        SettingsToggleRow {
            visible: root.compactApplies
            text: I18n.tr("Compact mode")
            checked: root.page.value("keyboardLayoutNameCompactMode")
            onToggled: checked => root.page.set("keyboardLayoutNameCompactMode", checked)
        }

        SettingsToggleRow {
            text: I18n.tr("Show icon")
            checked: root.page.value("keyboardLayoutNameShowIcon")
            onToggled: checked => root.page.set("keyboardLayoutNameShowIcon", checked)
        }
    }

    SettingsCard {
        settingKey: "barWidgetKeyboardLayoutOverrides"
        tags: ["keyboard", "layout", "label", "override", "rename"]
        iconName: "translate"
        title: I18n.tr("Label overrides", "card title, keyboard layout label override list")
        description: I18n.tr("Replace a displayed layout label with custom text, e.g. \"am-phonetic-alt\" → \"am\"", "explains the keyboard layout label override list")

        SettingsFieldRow {
            SettingsField {
                id: rawField
                labelText: I18n.tr("Displayed label", "keyboard layout override, the label currently shown")
                text: root.newOverrideRaw
                onTextChanged: root.newOverrideRaw = text
                onAccepted: root.addOverride()
            }

            SettingsField {
                id: customField
                labelText: I18n.tr("Custom label", "keyboard layout override, the replacement label")
                text: root.newOverrideLabel
                onTextChanged: root.newOverrideLabel = text
                onAccepted: root.addOverride()

                actions: DButton {
                    iconName: "add"
                    text: I18n.tr("Add")
                    enabled: root.newOverrideRaw.trim().length > 0 && root.newOverrideLabel.trim().length > 0
                    onClicked: root.addOverride()
                }
            }
        }

        Repeater {
            model: root.overridesModel

            delegate: SettingsRow {
                id: overrideRow
                required property var modelData

                title: modelData.raw + "  →  " + modelData.label

                DActionButton {
                    iconName: "delete"
                    Accessible.name: I18n.tr("Remove")
                    iconColor: Theme.error
                    onClicked: root.removeOverride(overrideRow.modelData.raw)
                }
            }
        }

        SettingsRow {
            visible: root.overridesModel.length === 0
            subtitle: I18n.tr("No label overrides", "empty state, keyboard layout label override list")
        }
    }
}
