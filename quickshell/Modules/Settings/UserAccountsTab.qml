pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Column {
    id: root

    property var parentModal: null

    readonly property var currentAccount: UsersService.users.find(u => UsersService.isCurrentUser(u.username)) ?? null
    readonly property var otherAccounts: UsersService.users.filter(u => !UsersService.isCurrentUser(u.username))

    function badges(user) {
        return [user.isAdmin ? I18n.tr("admin", "noun, lowercase badge on a user account with admin rights") : "", user.isGreeter ? I18n.tr("Greeter") : "", UsersService.accountsReadable && user.lockKnown && user.locked ? I18n.tr("Locked", "badge on a user account that cannot log in") : "", UsersService.hasDraft(user.username) ? I18n.tr("Unsaved changes") : ""].filter(Boolean).join(" · ");
    }

    function openUser(user, keyboard) {
        SettingsUiState.selectUser(user.username, user.gecos || user.username);
        parentModal?.navigateTo("user_detail", keyboard);
    }

    spacing: Theme.spacingL

    Component.onCompleted: UsersService.refresh()

    UserHeader {
        draftKey: UsersService.currentUser
        parentModal: root.parentModal
        settingKey: "userProfile"
        tags: ["user", "account", "admin", "login", "profile", "avatar", "image", "ring", "border", "color"]
        enabled: !UsersService.busy
    }

    SettingsNoteRow {
        visible: text !== ""
        text: UsersService.draftErrors[UsersService.currentUser] ?? ""
        noteIconName: "error"
        tint: Theme.error
        tintBackground: Theme.errorHover
    }

    SettingsDeferred {
        SettingsCard {
            SettingsRow {
                iconName: "account_circle"
                title: I18n.tr("Your account", "row on the users page that opens the signed-in user's own account")
                subtitle: root.currentAccount?.managedElsewhere ? "" : I18n.tr("Name, password, login, groups", "subtitle of the Your account row, what the account page holds")
                trailingBadge: UsersService.hasDraft(UsersService.currentUser) ? I18n.tr("Unsaved changes") : ""
                trailingBadgeColor: Theme.primary
                clickable: root.currentAccount !== null
                showChevron: clickable
                onClicked: keyboard => root.openUser(root.currentAccount, keyboard)
            }
        }
    }

    StyledText {
        width: parent.width
        visible: !PolkitService.polkitAvailable
        text: I18n.tr("Polkit integration is disabled. User management requires Polkit to elevate privileges.")
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.error
        wrapMode: Text.WordWrap
    }

    SettingsDeferred {
        when: PolkitService.polkitAvailable && (root.otherAccounts.length > 0 || UsersService.refreshing || UsersService.users.length === 0)

        SettingsCard {
            title: I18n.tr("Accounts", "settings page name for user accounts")
            iconName: "group"

            SettingsRow {
                visible: UsersService.refreshing
                title: I18n.tr("Refreshing...", "status row while the user list reloads")
            }

            Repeater {
                model: root.otherAccounts

                SettingsRow {
                    required property var modelData

                    settingKey: "userAccount_" + modelData.username
                    tags: ["user", "account", "admin", "login"]
                    iconName: "account_circle"
                    title: modelData.username
                    subtitle: [modelData.gecos || "", "UID " + modelData.uid].filter(Boolean).join(" · ")
                    trailingBadge: root.badges(modelData)
                    trailingBadgeColor: UsersService.hasDraft(modelData.username) ? Theme.primary : supportingContentColor
                    clickable: true
                    showChevron: true
                    onClicked: keyboard => root.openUser(modelData, keyboard)
                }
            }

            SettingsEmptyRow {
                visible: UsersService.users.length === 0 && !UsersService.refreshing
                text: I18n.tr("No human user accounts found.")
            }
        }
    }

    UserSaveBar {
        parentModal: root.parentModal
        username: UsersService.currentUser
        pageId: "user_accounts"
        addUser: PolkitService.polkitAvailable
    }
}
