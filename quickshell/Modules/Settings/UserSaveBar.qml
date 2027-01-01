pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

SettingsFabBar {
    id: root

    property var parentModal: null
    property string username: ""
    property string pageId: ""
    // The form with the draft's fields, for a page that has one.
    property var fields: null
    property bool addUser: false

    readonly property bool pending: UsersService.hasDraft(username)

    function save() {
        if (UsersService.busy)
            return;
        const modal = parentModal;
        const name = username;
        UsersService.saveDraft(name, result => {
            if (result.cancelled)
                return;
            // The own avatar stays pending until the portal reports it.
            if (result.success) {
                if (!UsersService.hasDraft(name))
                    ToastService.showInfo(I18n.tr("Saved", "toast after a user account was saved"));
                return;
            }
            const here = root && modal?.currentPage === root.pageId && (root.pageId !== "user_detail" || SettingsUiState.selectedUsername === name);
            if (!here || !root.fields?.showsError(result.failedField))
                ToastService.showError(result.message);
            if (here && result.failedField)
                root.fields?.focusField(result.failedField);
        });
    }

    shown: pending || addUser

    DFab {
        visible: root.addUser && !root.pending
        text: I18n.tr("Add user", "button and settings page title, creates a new user account")
        iconName: "person_add"
        onClicked: root.parentModal?.navigateTo("user_create")
    }

    DFab {
        visible: !root.addUser || root.pending
        text: I18n.tr("Discard", "verb, button to discard pending changes")
        iconName: "undo"
        colorRole: "secondaryContainer"
        enabled: !UsersService.busy
        onClicked: UsersService.discardDraft(root.username)
    }

    DFab {
        visible: !root.addUser || root.pending
        text: I18n.tr("Save")
        iconName: "check"
        colorRole: "primary"
        busy: UsersService.busy
        enabled: !UsersService.busy
        onClicked: root.save()
    }
}
