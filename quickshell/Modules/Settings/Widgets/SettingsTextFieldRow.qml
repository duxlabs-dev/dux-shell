import QtQuick
import qs.Common
import qs.DCommon.Widgets

SettingsFieldRow {
    id: root

    property string text: ""
    property string description: ""
    property alias value: field.text
    property alias labelText: field.labelText
    property alias alwaysFloatLabel: field.alwaysFloatLabel
    property alias leftIconName: field.leftIconName
    property alias isError: field.isError
    property string supportingText: description
    property alias errorText: field.errorText
    property alias placeholderText: field.placeholderText
    property alias validator: field.validator
    property alias maximumLength: field.maximumLength
    property alias echoMode: field.echoMode
    property alias showPasswordToggle: field.showPasswordToggle
    property alias actions: actionRow.data
    property string disabledReason: ""

    function focusField() {
        field.forceActiveFocus();
    }

    signal valueEdited(string value)
    signal editingFinished(string value)
    signal accepted(string value)

    enabled: disabledReason === ""
    title: ""
    subtitle: ""
    resetInHeader: false
    resetByKeys: false
    onResetRequested: {
        resetStore.resetToDefault(resetKeys);
        if (resetStore !== SettingsData || resetKeys.length !== 1)
            return;
        field.text = String(SettingsData[resetKeys[0]] ?? "");
    }

    SettingsField {
        id: field

        labelText: root.text
        supportingText: !root.enabled && root.disabledReason !== "" ? root.disabledReason : root.supportingText
        Accessible.name: root.text || root.placeholderText
        Accessible.description: !root.enabled && root.disabledReason !== "" ? root.disabledReason : root.description
        onTextEdited: root.valueEdited(text)
        onEditingFinished: root.editingFinished(text)
        onAccepted: root.accepted(text)

        actions: [
            DActionButton {
                anchors.verticalCenter: parent.verticalCenter
                buttonSize: field.accessorySize
                iconName: root.resetIconName
                iconSize: Theme.iconSize
                iconColor: Theme.surfaceVariantText
                tooltipText: root.resetText
                Accessible.name: root.resetText
                visible: root.modified
                enabled: root.enabled
                onClicked: root.resetRequested()
            },
            Row {
                id: actionRow

                spacing: Theme.spacingS
                visible: children.length > 0
            }
        ]
    }
}
