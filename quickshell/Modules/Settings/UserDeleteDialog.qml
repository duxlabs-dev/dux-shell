pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

SettingsDialogHost {
    id: root

    property string username: ""
    property bool keepHome: false

    signal confirmed(string username, bool keepHome)

    function show(name) {
        if (root.opened)
            return;
        root.username = name;
        root.keepHome = false;
        root.open();
    }

    sourceComponent: DDialog {
        id: dialog

        embedded: dialog.nativeWindow
        opened: dialog.nativeWindow
        maximumWidth: SettingsMetrics.formDialogWidth
        surfaceColor: Theme.hostSurface
        title: I18n.tr("Delete user")
        supportingText: root.keepHome ? I18n.tr("Delete \"%1\"?", "delete confirmation, %1 is a username").arg(root.username) : I18n.tr("Delete \"%1\" and remove the home directory? This cannot be undone.", "confirm dialog message, %1 is the username").arg(root.username)
        onAccepted: {
            const name = root.username;
            const keep = root.keepHome;
            root.hide();
            root.confirmed(name, keep);
        }
        onRejected: root.hide()
        onOpenedChanged: {
            if (dialog.opened)
                cancelButton.forceActiveFocus(Qt.TabFocusReason);
        }

        actions: [
            DButton {
                id: cancelButton
                text: I18n.tr("Cancel")
                variant: "text"
                onClicked: dialog.rejected()
            },
            DButton {
                text: I18n.tr("Delete")
                iconName: "delete"
                danger: true
                onClicked: dialog.accepted()
            }
        ]

        SettingsGroup {
            width: parent.width

            SettingsToggleRow {
                text: I18n.tr("Keep home directory", "delete user dialog option")
                checked: root.keepHome
                onToggled: checked => root.keepHome = checked
            }
        }
    }
}
