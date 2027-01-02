import QtQuick
import qs.Common
import qs.DCommon.Widgets

SettingsDialogHost {
    id: root

    property string title: I18n.tr("Rename")
    property string supportingText: ""
    property string labelText: I18n.tr("Name")
    property string leftIconName: "edit"
    property Component aboveField: null
    property Component belowField: null
    property string text: ""

    signal accepted(string name)

    function show(initialText) {
        if (opened)
            return;
        text = initialText ?? "";
        open();
    }

    sourceComponent: DDialog {
        id: dialog

        embedded: nativeWindow
        opened: nativeWindow
        maximumWidth: SettingsMetrics.formDialogWidth
        surfaceColor: Theme.hostSurface
        title: root.title
        supportingText: root.supportingText
        acceptEnabled: root.text.trim() !== ""
        onAccepted: root.accepted(root.text.trim())
        onRejected: root.hide()
        onOpenedChanged: {
            if (!opened)
                return;
            nameInput.text = root.text;
            forceActiveFocus();
            nameInput.forceActiveFocus();
            nameInput.selectAll();
        }

        actions: [
            DButton {
                text: I18n.tr("Cancel")
                variant: "text"
                onClicked: dialog.rejected()
            },
            DButton {
                text: I18n.tr("Save")
                iconName: "check"
                enabled: dialog.acceptEnabled
                onClicked: dialog.accepted()
            }
        ]

        Loader {
            width: parent.width
            visible: status === Loader.Ready && item.visible
            sourceComponent: root.aboveField
        }

        DTextField {
            id: nameInput
            leftIconName: root.leftIconName
            labelText: root.labelText
            width: parent.width
            backgroundColor: Theme.hostChipSurface
            showClearButton: true
            onTextChanged: root.text = text
        }

        Loader {
            width: parent.width
            visible: status === Loader.Ready && item.visible
            sourceComponent: root.belowField
        }
    }
}
