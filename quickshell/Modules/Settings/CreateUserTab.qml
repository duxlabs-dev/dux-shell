pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null

    readonly property string username: UsersService.draftValue("", "username")
    readonly property string password: UsersService.draftValue("", "password")
    readonly property bool canCreate: !UsersService.busy && UsersService.isValidUsername(username) && !UsersService.userExists(username) && password.length > 0 && password === UsersService.draftValue("", "confirm")

    readonly property string note: UsersService.draftErrors[""] ?? ""

    function create() {
        const modal = parentModal;
        UsersService.saveDraft("", result => {
            if (result.cancelled)
                return;
            const here = root && modal?.currentPage === "user_create";
            if (result.createdUsername && !result.success) {
                if (!here)
                    return;
                SettingsUiState.selectUser(result.createdUsername, result.createdUsername);
                modal.navigateTo("user_detail");
                return;
            }
            if (result.success) {
                ToastService.showInfo(result.message);
                if (here)
                    modal.goBack();
                return;
            }
            if (!here || !form.showsError(result.failedField))
                ToastService.showError(result.message);
            if (here && result.failedField)
                form.focusField(result.failedField);
        });
    }

    Component.onCompleted: {
        UsersService.refresh();
        UsersService.loadDetails();
    }

    SettingsPage {
        SettingsRow {
            visible: !PolkitService.polkitAvailable
            subtitle: I18n.tr("Polkit integration is disabled. User management requires Polkit to elevate privileges.")
            subtitleColor: Theme.error
        }

        SettingsNoteRow {
            visible: PolkitService.polkitAvailable && root.note !== ""
            text: root.note
            noteIconName: "error"
            tint: Theme.error
            tintBackground: Theme.errorHover
        }

        UserAccountForm {
            id: form
            draftKey: ""
            parentModal: root.parentModal
            visible: PolkitService.polkitAvailable
        }

        SettingsFabBar {
            shown: PolkitService.polkitAvailable

            DFab {
                text: I18n.tr("Add user", "button and settings page title, creates a new user account")
                iconName: "person_add"
                busy: UsersService.busy
                enabled: root.canCreate
                onClicked: root.create()
            }
        }
    }
}
