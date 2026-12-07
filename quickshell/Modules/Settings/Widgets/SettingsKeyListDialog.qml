import QtQuick
import qs.Common

SettingsShortcutDialog {
    id: root

    property SettingsKeyList keyList: null
    property int keyIndex: -1

    function edit(list, index) {
        keyList = list;
        keyIndex = index;
        show(list.keys[index] ?? "");
    }

    title: keyIndex < 0 ? I18n.tr("Add shortcut", "keybind editor dialog title and button") : I18n.tr("Edit shortcut", "keybind editor dialog title")
    acceptText: keyIndex < 0 ? I18n.tr("Add") : I18n.tr("Save")
    supportingText: [keyList?.label ?? "", keyList?.hint ?? ""].filter(line => line !== "").join("\n")
    keyNaming: keyList?.keyNaming ?? null
    keepsFormKeys: keyList?.keepsFormKeys ?? true
    inhibitsShortcuts: keyList?.inhibitsShortcuts ?? true
    clearable: false
    onAccepted: key => {
        keyList?.commitKey(keyIndex, key);
        hide();
    }

    SettingsDialogFocusTrap {
        dialog: root.item
        active: root.opened
    }
}
