import QtQuick
import Quickshell.Xkb 1.0
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/KeyUtils.js" as KeyUtils
import "../../Common/fcitx5Schema.js" as Fcitx5Schema

SettingsRow {
    id: root

    required property var row
    property var value
    property SettingsKeyListDialog keyEditor: null
    readonly property var keyList: Fcitx5Schema.keyList(value)

    signal valueEdited(var path, var value)
    signal subOpened(string addon, string title)

    title: row.label
    subtitle: row.tooltip
    clickable: row.kind === "bool" || row.kind === "sub"
    showChevron: row.kind === "sub"
    onClicked: {
        if (row.kind === "sub")
            subOpened(row.addon, row.label);
        else
            valueEdited(row.path, Fcitx5Schema.boolString(!Fcitx5Schema.boolValue(value)));
    }

    readonly property var controls: ({
            "bool": toggle,
            "enum": dropdown,
            "font": fontControls,
            "int": textField,
            "string": textField,
            "strings": listField,
            "key": keyControl,
            "keys": keyControl
        })

    Loader {
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: root.controls[root.row.kind] ?? null
    }

    Component {
        id: toggle

        DToggle {
            hideText: true
            text: root.title
            activeFocusOnTab: false
            Accessible.ignored: true
            checked: Fcitx5Schema.boolValue(root.value)
            onToggled: value => root.valueEdited(root.row.path, Fcitx5Schema.boolString(value))
        }
    }

    Component {
        id: dropdown

        DDropdown {
            readonly property string syncedValue: String(root.value ?? "")

            onSyncedValueChanged: currentValue = syncedValue
            backgroundColor: SettingsMetrics.controlSurface
            options: Fcitx5Schema.toArray(root.row.choices?.labels)
            optionValues: Fcitx5Schema.toArray(root.row.choices?.values)
            width: Math.min(dropdownWidth, root.width - SettingsMetrics.rowPaddingH * 2)
            Accessible.name: root.title
            onValueChanged: value => {
                if (value !== String(root.value ?? ""))
                    root.valueEdited(root.row.path, value);
            }
        }
    }

    Component {
        id: fontControls

        Fcitx5FontControls {
            value: root.value
            title: root.title
            onFontEdited: font => root.valueEdited(root.row.path, font)
        }
    }

    Component {
        id: textField

        DTextField {
            width: root.row.kind === "int" ? SettingsMetrics.fieldWidthS : SettingsMetrics.fieldWidthM
            text: String(root.value ?? "")
            validator: root.row.kind === "int" ? intValidator : null
            Accessible.name: root.title
            onEditingFinished: {
                if (text !== String(root.value ?? ""))
                    root.valueEdited(root.row.path, text);
            }
        }
    }

    Component {
        id: listField

        DTextField {
            width: SettingsMetrics.fieldWidthL
            text: Fcitx5Schema.joinList(root.value)
            Accessible.name: root.title
            onEditingFinished: {
                if (text !== Fcitx5Schema.joinList(root.value))
                    root.valueEdited(root.row.path, Fcitx5Schema.splitList(text));
            }
        }
    }

    function modifierKey(event) {
        const modifier = KeyUtils.modifierFromQtKey(event.key);
        // Qt can report key 0 for the second modifier of Alt+Shift.
        if (!modifier && event.key !== 0)
            return "";
        return Fcitx5Schema.modifierOnlyKey(modifier, event.nativeScanCode, event.modifiers & Qt.ShiftModifier);
    }

    function chordKey(event) {
        const mods = KeyUtils.modsFromEvent(event.modifiers);
        const token = KeyUtils.chordToken(event.key, event.modifiers, mods.filter(mod => mod !== "Shift"), event.nativeScanCode, "", "", Xkb);
        if (!token)
            return "";
        const key = Fcitx5Schema.fcitxKey(token, mods.includes("Shift"), Xkb);
        return row.modifierless || key.includes("+") ? key : "";
    }

    function modifierChordKey(heldKeys) {
        return row.modifierOnly ? Fcitx5Schema.modifierChord(heldKeys) : "";
    }

    Component {
        id: keyControl

        SettingsKeyList {
            id: list

            keys: root.keyList
            single: root.row.kind === "key"
            label: root.title
            keyNaming: ({
                    "modifier": root.modifierKey,
                    "chord": root.chordKey,
                    "modifierChord": root.modifierChordKey
                })
            keepsFormKeys: !root.row.modifierless
            onEditRequested: index => root.keyEditor?.edit(list, index)
            onKeysEdited: keys => root.valueEdited(root.row.path, root.row.kind === "keys" ? keys : (keys[0] ?? ""))
        }
    }

    IntValidator {
        id: intValidator
    }
}
