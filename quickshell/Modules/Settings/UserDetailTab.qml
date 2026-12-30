pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null

    readonly property string username: SettingsUiState.selectedUsername
    readonly property var user: UsersService.users.find(u => u.username === root.username) ?? null
    readonly property string deleteBlockedReason: {
        if (UsersService.isCurrentUser(username))
            return I18n.tr("Cannot delete your own account", "user management error");
        if (UsersService.isOnlyAdmin(username))
            return I18n.tr("Cannot delete the only administrator", "user management error");
        return "";
    }
    readonly property string error: form.showsError(UsersService.draftErrorField(username)) ? "" : (UsersService.draftErrors[username] ?? "")
    property bool ready: false

    readonly property bool shouldLeave: ready && (username === "" || (!UsersService.refreshing && user === null))

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    onShouldLeaveChanged: {
        if (shouldLeave && parentModal?.currentPage === "user_detail")
            parentModal.goBack();
    }

    Component.onCompleted: {
        UsersService.clearDeleteError(username);
        UsersService.loadDetails();
        if (UsersService.users.length === 0)
            UsersService.refresh();
        ready = true;
    }

    Binding {
        target: SettingsUiState
        property: "selectedUserTitle"
        value: UsersService.draftValue(root.username, "gecos") || root.username
        when: root.user !== null
        restoreMode: Binding.RestoreNone
    }

    function confirmDelete(name, keepHome) {
        const modal = parentModal;
        UsersService.deleteUser(name, keepHome, result => {
            if (!result.success) {
                if (!result.cancelled)
                    ToastService.showError(result.message);
                return;
            }
            ToastService.showInfo(result.message);
            if (modal?.currentPage === "user_detail" && SettingsUiState.selectedUsername === name)
                modal.goBack();
        });
    }

    SettingsPage {
        SettingsRow {
            visible: !PolkitService.polkitAvailable
            subtitle: I18n.tr("Polkit integration is disabled. User management requires Polkit to elevate privileges.")
            subtitleColor: Theme.error
        }

        SettingsNoteRow {
            visible: root.error !== ""
            text: root.error
            noteIconName: "error"
            tint: Theme.error
            tintBackground: Theme.errorHover
        }

        UserAccountForm {
            id: form
            draftKey: root.username
            parentModal: root.parentModal
        }

        SettingsCard {
            visible: root.user !== null && !form.managedElsewhere
            title: I18n.tr("Details", "user account page card title")

            SettingsRow {
                visible: UsersService.loginStateKnown
                title: I18n.tr("Logged in", "user account detail row")
                trailingBadge: UsersService.loggedInUsers.indexOf(root.username) >= 0 ? I18n.tr("Yes", "the user is logged in") : I18n.tr("No", "the user is not logged in")
            }

            SettingsRow {
                title: "UID"
                trailingBadge: root.user ? String(root.user.uid) : ""
            }

            SettingsRow {
                title: I18n.tr("Home directory", "user account detail row")
                trailingBadge: root.user?.home ?? ""
            }
        }

        SettingsCard {
            visible: root.user !== null && !form.managedElsewhere

            SettingsRow {
                readonly property bool blocked: root.deleteBlockedReason !== ""

                iconName: "delete"
                iconColor: blocked ? Theme.surfaceVariantText : Theme.error
                title: I18n.tr("Delete user", "user account page action")
                titleColor: blocked ? contentColor : Theme.error
                subtitle: root.deleteBlockedReason
                clickable: true
                enabled: !blocked && !UsersService.busy
                onClicked: {
                    if (!UsersService.busy && UsersService.canDelete(root.username))
                        deleteDialog.show(root.username);
                }
            }
        }

        UserSaveBar {
            parentModal: root.parentModal
            username: root.username
            pageId: "user_detail"
            fields: form
        }
    }

    UserDeleteDialog {
        id: deleteDialog

        parent: root.parentModal?.dialogHostFor(root) ?? root
        onConfirmed: (name, keepHome) => root.confirmDelete(name, keepHome)
    }
}
