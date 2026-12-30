pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Column {
    id: root

    property string draftKey: ""
    readonly property bool creating: draftKey === ""
    readonly property bool managedElsewhere: !creating && UsersService.isManagedElsewhere(draftKey)
    property var parentModal: null

    readonly property string discardText: I18n.tr("Discard", "undo an unsaved edit")

    function value(field) {
        return UsersService.draftValue(draftKey, field);
    }

    function changed(field) {
        return UsersService.draftChanged(draftKey, field);
    }

    function edit(field, newValue) {
        if (newValue !== value(field))
            UsersService.setDraftValue(draftKey, field, newValue);
    }

    // The account database separates fields with ":" and the name from the rest of its field with ",".
    function clean(field, text) {
        return field === "gecos" ? text.replace(/[,:\x00-\x1f\x7f]/g, "") : text;
    }

    function revert(field) {
        UsersService.revertDraftField(draftKey, field);
    }

    function openPassword() {
        UsersService.setDraftValue(draftKey, "password", "");
        passwordRow.focusField();
    }

    // Whether the form shows this failure under its field, so the page needn't repeat it.
    function showsError(field) {
        if (field === "username")
            return usernameRow.visible && usernameRow.isError;
        if (field === "password")
            return passwordRow.visible && passwordRow.isError;
        return field === "confirm" && confirmRow.visible && confirmRow.mismatch;
    }

    function focusField(field) {
        const rows = {
            "avatar": header,
            "username": usernameRow,
            "gecos": nameRow,
            "admin": typeRow,
            "password": passwordRow,
            "confirm": confirmRow,
            "shell": shellRow,
            "greeter": greeterRow,
            "locked": lockedRow,
            "groups": groupsCard
        };
        const row = rows[field];
        if (!row?.visible)
            return;
        for (let p = row.parent; p; p = p.parent) {
            if (p.isSettingsPage === true) {
                p.revealRow(row);
                break;
            }
        }
        if (typeof row.focusField === "function")
            row.focusField();
    }

    width: parent?.width ?? 0
    spacing: SettingsMetrics.cardGap
    // A save drops the typed password once it ran, so nothing is edited while one runs.
    enabled: !UsersService.busy

    // Inline components don't see this file's ids, so each instance passes the form in.
    component DraftTextRow: SettingsTextFieldRow {
        id: textRow

        required property UserAccountForm form
        required property string field
        property bool undoable: true
        property bool trimmed: false

        value: form.value(field)
        resetIconName: "undo"
        resetText: form.discardText
        modified: undoable && form.changed(field)
        onValueEdited: typed => {
            const cleaned = textRow.form.clean(textRow.field, typed);
            textRow.form.edit(textRow.field, textRow.trimmed ? cleaned.trim() : cleaned);
            if (cleaned !== typed)
                textRow.value = Qt.binding(() => textRow.form.value(textRow.field));
        }
        onResetRequested: {
            form.revert(field);
            focusField();
        }
    }

    component DraftToggleRow: SettingsToggleRow {
        id: toggleRow

        required property UserAccountForm form
        required property string field

        checked: form.value(field) === true
        resetIconName: "undo"
        resetText: form.discardText
        resetByKeys: false
        modified: form.changed(field)
        onResetRequested: form.revert(field)
        onToggled: checked => toggleRow.form.edit(toggleRow.field, checked)
    }

    component DraftDropdownRow: SettingsDropdownRow {
        id: dropdownRow

        required property UserAccountForm form
        required property string field

        currentValue: form.value(field)
        resetIconName: "undo"
        resetText: form.discardText
        resetByKeys: false
        modified: form.changed(field)
        onResetRequested: form.revert(field)
        onValueChanged: selected => dropdownRow.form.edit(dropdownRow.field, selected)
    }

    component DraftButtonGroupRow: SettingsButtonGroupRow {
        id: buttonGroupRow

        required property UserAccountForm form
        required property string field

        value: form.value(field)
        resetIconName: "undo"
        resetText: form.discardText
        resetByKeys: false
        modified: form.changed(field)
        onResetRequested: form.revert(field)
        onValueSelected: selected => buttonGroupRow.form.edit(buttonGroupRow.field, selected)
    }

    component DraftRow: SettingsRow {
        required property UserAccountForm form
        required property string field

        resetIconName: "undo"
        resetText: form.discardText
        resetByKeys: false
        modified: form.changed(field)
        onResetRequested: form.revert(field)
    }

    UserHeader {
        id: header

        draftKey: root.draftKey
        parentModal: root.parentModal
    }

    SettingsCard {
        title: I18n.tr("Profile", "noun, user account settings card title, profile image")
        iconName: "account_circle"
        settingKey: root.creating ? "createUser" : ""

        SettingsNoteRow {
            visible: root.managedElsewhere
            text: I18n.tr("Managed by another service", "user account page note, the account comes from systemd-homed, LDAP or similar and can't be edited here")
            noteIconName: "lock"
        }

        DraftTextRow {
            id: usernameRow
            form: root

            readonly property bool invalid: value.length > 0 && !UsersService.isValidUsername(value)
            readonly property bool taken: value.length > 0 && !invalid && UsersService.userExists(value)

            visible: root.creating
            field: "username"
            undoable: false
            trimmed: true
            leftIconName: "person"
            text: I18n.tr("Username", "user account form field")
            placeholderText: I18n.tr("e.g. alice", "username field placeholder")
            isError: invalid || taken
            supportingText: invalid ? I18n.tr("Username must start with a lowercase letter or underscore and contain only lowercase letters, digits, hyphens, or underscores.", "invalid username error") : taken ? I18n.tr("A user with that name already exists.", "username taken error") : ""
        }

        DraftTextRow {
            id: nameRow
            form: root
            field: "gecos"
            visible: !root.managedElsewhere
            leftIconName: "badge"
            text: I18n.tr("Name", "user account form field, full name")
        }

        DraftButtonGroupRow {
            id: typeRow
            form: root
            field: "admin"

            readonly property bool blocked: !root.creating && !root.changed("admin") && UsersService.isOnlyAdmin(root.draftKey)

            visible: !root.managedElsewhere
            settingKey: root.creating ? "createUserAdmin" : ""
            tags: ["user", "admin", "administrator", "sudo", "wheel"]
            text: I18n.tr("Account type", "user account form row, standard user or administrator")
            description: blocked ? I18n.tr("Cannot remove the only administrator", "user account type row, blocked") : ""
            enabled: !blocked
            model: [I18n.tr("Standard", "user account type"), I18n.tr("Administrator", "user account type")]
            values: [false, true]
        }
    }

    SettingsCard {
        visible: !root.managedElsewhere
        title: I18n.tr("Login", "user account form card title")

        SettingsRow {
            id: passwordHeader

            readonly property bool open: root.changed("password")

            visible: !root.creating
            title: I18n.tr("Password", "user account form field")
            resetIconName: "undo"
            resetText: root.discardText
            resetByKeys: false
            modified: open
            onResetRequested: {
                root.revert("password");
                changePasswordButton.forceActiveFocus(Qt.TabFocusReason);
            }

            DButton {
                id: changePasswordButton
                visible: !passwordHeader.open
                text: I18n.tr("Change password", "user account form button, shows the new password fields")
                variant: "tonal"
                onClicked: root.openPassword()
            }
        }

        DraftTextRow {
            id: passwordRow
            form: root

            readonly property bool fieldError: !root.creating && UsersService.draftErrorField(root.draftKey) === "password"

            visible: root.creating || root.changed("password")
            undoable: root.creating
            field: "password"
            leftIconName: "lock"
            text: I18n.tr("Password", "user account form field")
            echoMode: TextInput.Password
            showPasswordToggle: true
            isError: fieldError
            supportingText: fieldError ? (UsersService.draftErrors[root.draftKey] ?? "") : ""
        }

        DraftTextRow {
            id: confirmRow
            form: root

            readonly property bool mismatch: value.length > 0 && value !== passwordRow.value

            visible: passwordRow.visible
            field: "confirm"
            undoable: false
            leftIconName: "lock"
            text: I18n.tr("Confirm password", "user account form field")
            echoMode: TextInput.Password
            showPasswordToggle: true
            isError: mismatch
            supportingText: mismatch ? I18n.tr("Passwords do not match.", "password confirmation error") : ""
        }

        DraftDropdownRow {
            id: shellRow
            form: root
            field: "shell"
            text: I18n.tr("Shell", "user login shell")
            options: UsersService.shellOptions(root.draftKey)
        }

        DraftToggleRow {
            id: greeterRow
            form: root
            field: "greeter"
            settingKey: root.creating ? "createUserGreeter" : ""
            tags: ["user", "greeter", "login", "sync"]
            text: I18n.tr("Allow greeter login access", "user account form toggle")
            description: I18n.tr("Adds them to the %1 group so they can run %2", "create user greeter toggle description, %1 is a group name, %2 a command").arg(UsersService.greeterGroup).arg("dms-greeter sync --profile")
        }

        DraftToggleRow {
            id: lockedRow
            form: root

            readonly property string blockedReason: UsersService.lockBlockedReason(root.draftKey)

            visible: !root.creating && UsersService.isLockKnown(root.draftKey)
            field: "locked"
            text: I18n.tr("Locked", "user account form toggle, the account cannot log in")
            description: blockedReason
            enabled: blockedReason === "" || root.changed("locked")
        }
    }

    UserGroupsCard {
        id: groupsCard
        visible: !root.managedElsewhere
        draftKey: root.draftKey
        parentModal: root.parentModal
    }
}
