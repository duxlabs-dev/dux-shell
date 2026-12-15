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

    SettingsDeferred {
        SettingsCard {
            settingKey: "userProfile"
            tags: ["user", "account", "profile", "avatar", "image", "ring", "border", "color"]

            SettingsRow {
                id: ownRow

                readonly property string name: (root.currentAccount ? root.currentAccount.gecos : UserInfoService.fullName) || UserInfoService.username
                readonly property string badgeText: root.currentAccount ? root.badges(root.currentAccount) : ""

                active: true
                paddingV: Theme.spacingXL
                clickable: root.currentAccount !== null
                Accessible.name: name
                Accessible.description: badgeText
                onClicked: keyboard => root.openUser(root.currentAccount, keyboard)

                // The row has no text of its own, so this fills its whole header
                Item {
                    width: ownRow.width - ownRow.paddingH * 2
                    implicitHeight: ownColumn.implicitHeight

                    Column {
                        id: ownColumn

                        // Leaves the chevron's room on both sides so the text stays centered
                        readonly property real textWidth: parent.width - (Theme.iconSize + SettingsMetrics.rowContentSpacing) * 2

                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: Theme.spacingXS

                        DCircularImage {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: SettingsMetrics.ownAvatarSize
                            height: width
                            ringWidth: Theme.avatarRingWidth
                            ringColor: Theme.avatarRingColor
                            imageSource: PortalService.profileImage
                            fallbackIcon: "material:person"
                        }

                        StyledText {
                            width: ownColumn.textWidth
                            topPadding: Theme.spacingS
                            text: ownRow.name
                            font.pixelSize: Theme.fontSizeXLarge
                            font.weight: Theme.fontWeightMedium
                            color: ownRow.contentColor
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                        }

                        StyledText {
                            width: ownColumn.textWidth
                            text: UserInfoService.username
                            font.pixelSize: Theme.fontSizeMedium
                            color: ownRow.supportingContentColor
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                        }

                        StyledText {
                            width: ownColumn.textWidth
                            visible: text !== ""
                            text: ownRow.badgeText
                            font.pixelSize: Theme.fontSizeSmall
                            color: ownRow.supportingContentColor
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                        }
                    }

                    DIcon {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        visible: ownRow.clickable
                        name: "chevron_right"
                        size: Theme.iconSize
                        color: ownRow.supportingContentColor
                        rotation: I18n.isRtl ? 180 : 0
                    }
                }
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
            settingKey: "usersList"
            tags: ["user", "account", "admin", "login"]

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

            SettingsRow {
                visible: UsersService.users.length === 0 && !UsersService.refreshing
                body: StyledText {
                    width: parent.width
                    text: I18n.tr("No human user accounts found.")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }
            }
        }
    }

    SettingsFabBar {
        shown: PolkitService.polkitAvailable

        DFab {
            text: I18n.tr("Add user", "button and settings page title, creates a new user account")
            iconName: "person_add"
            onClicked: root.parentModal?.navigateTo("user_create")
        }
    }
}
