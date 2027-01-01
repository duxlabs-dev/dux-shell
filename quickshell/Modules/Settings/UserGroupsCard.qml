pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Services/UsersSaveScript.js" as UsersSaveScript

SettingsCard {
    id: root

    property string draftKey: ""
    readonly property bool creating: draftKey === ""
    property var parentModal: null

    readonly property var memberships: UsersService.draftValue(draftKey, "groups")
    readonly property bool changed: UsersService.draftChanged(draftKey, "groups")
    // Admin and greeter access are group memberships too, so they wait for the next login as well.
    readonly property bool membershipChanged: changed || UsersService.draftChanged(draftKey, "admin") || UsersService.draftChanged(draftKey, "greeter")

    function setMember(group, member) {
        const others = memberships.filter(g => g !== group);
        UsersService.setDraftValue(draftKey, "groups", member ? others.concat([group]) : others);
    }

    // Service groups ("_" names, primary groups of system accounts) are rarely picked by hand, so they only show when searched for.
    function pickerList(query) {
        const others = UsersService.users.filter(u => u.username !== draftKey);
        const shared = {};
        UsersService.groups.forEach(g => {
            if (others.some(u => u.gid === g.gid || g.members.indexOf(u.username) >= 0))
                shared[g.name] = true;
        });
        const found = UsersService.pickableGroups(draftKey).filter(g => query === "" ? g.charAt(0) !== "_" && !UsersService.isServiceGroup(g) : g.toLowerCase().indexOf(query) >= 0);
        return found.filter(g => shared[g]).concat(found.filter(g => !shared[g]));
    }

    title: I18n.tr("Groups", "user account form card title")

    headerActions: DActionButton {
        visible: root.changed
        iconName: "undo"
        tooltipText: I18n.tr("Discard", "undo an unsaved edit")
        Accessible.description: root.title
        onClicked: UsersService.revertDraftField(root.draftKey, "groups")
    }

    SettingsRow {
        visible: !root.creating
        iconName: "group"
        title: UsersService.primaryGroupOf(root.draftKey)
        trailingBadge: I18n.tr("Primary", "user primary group badge")
    }

    Repeater {
        model: ScriptModel {
            values: root.memberships
        }

        delegate: SettingsRow {
            id: groupRow

            required property string modelData

            iconName: "group"
            title: modelData

            DActionButton {
                visible: UsersSaveScript.isValidName(groupRow.modelData)
                iconName: "close"
                tooltipText: I18n.tr("Remove", "remove the group from the user")
                Accessible.description: groupRow.modelData
                onClicked: {
                    const refocus = activeFocus;
                    root.setMember(groupRow.modelData, false);
                    if (refocus)
                        addRow.forceActiveFocus();
                }
            }
        }
    }

    SettingsRow {
        id: addRow
        clickable: true
        iconName: "add"
        title: I18n.tr("Add", "adds a group to the user")
        onClicked: groupSheet.opened = true
    }

    SettingsNoteRow {
        visible: !root.creating && root.membershipChanged && UsersService.loggedInUsers.indexOf(root.draftKey) >= 0
        noteIconName: "info"
        tint: Theme.primary
        tintBackground: Theme.primaryHover
        text: I18n.tr("Applies after the next login", "note under changed group memberships of a logged-in user")
    }

    DBottomSheet {
        id: groupSheet

        readonly property string query: searchField.text.trim().toLowerCase()
        readonly property var matches: active ? root.pickerList(query) : []

        parent: root.parentModal?.dialogHostFor(root) ?? root
        title: root.title
        maximumWidth: root.width
        // A fixed height, so the search field stays put while the matches change.
        sheetHeight: height * SettingsMetrics.searchSheetHeightRatio
        surfaceColor: Theme.hostSurface
        initialFocusItem: searchField
        returnFocusItem: addRow
        onDismissRequested: opened = false
        onOpenedChanged: {
            if (opened)
                searchField.text = "";
        }

        Column {
            width: parent.width
            spacing: Theme.spacingM

            DSearchField {
                id: searchField
                width: parent.width
                placeholderText: I18n.tr("Search", "group picker search field")
            }

            SettingsGroup {
                width: parent.width

                Repeater {
                    model: ScriptModel {
                        values: groupSheet.matches
                    }

                    delegate: SettingsToggleRow {
                        id: pickRow

                        required property string modelData

                        iconName: "group"
                        text: modelData
                        checked: root.memberships.indexOf(modelData) >= 0
                        onToggled: member => root.setMember(pickRow.modelData, member)
                    }
                }

                SettingsRow {
                    visible: groupSheet.matches.length === 0
                    title: I18n.tr("No results", "group picker, no group matches the search")
                    titleColor: Theme.surfaceVariantText
                }
            }

            Item {
                width: parent.width
                height: closeButton.height

                DButton {
                    id: closeButton
                    anchors.right: parent.right
                    variant: "text"
                    text: I18n.tr("Close", "close the group picker")
                    onClicked: groupSheet.opened = false
                }
            }
        }
    }
}
