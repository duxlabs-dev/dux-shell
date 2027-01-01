import QtQuick
import qs.Common
import qs.DCommon.Widgets

SettingsRow {
    id: root

    property string text: ""
    property string description: ""
    property alias value: field.text
    property alias labelText: field.labelText
    property alias alwaysFloatLabel: field.alwaysFloatLabel
    property alias leftIconName: field.leftIconName
    property alias isError: field.isError
    property string supportingText: description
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

    // The floating label sits on the box edge, so the row centers the box and lets the label reach into its padding
    body: Item {
        width: parent.width
        height: fieldRow.height - field.containerTop

        Row {
            id: fieldRow

            y: -field.containerTop
            width: parent.width
            spacing: Theme.spacingS

            DTextField {
                id: field
                outlined: true
                labelText: root.text
                supportingText: !root.enabled && root.disabledReason !== "" ? root.disabledReason : root.supportingText
                width: parent.width - (actionRow.visible ? actionRow.width + parent.spacing : 0)
                rightAccessoryWidth: resetButton.visible ? resetButton.width + Theme.spacingXS : 0
                Accessible.name: root.text || root.placeholderText
                Accessible.description: !root.enabled && root.disabledReason !== "" ? root.disabledReason : root.description
                onTextEdited: root.valueEdited(text)
                onEditingFinished: root.editingFinished(text)
                onAccepted: root.accepted(text)

                DActionButton {
                    id: resetButton
                    anchors.right: parent.right
                    anchors.rightMargin: Theme.spacingXS
                    y: field.containerTop + (field.containerHeight - height) / 2
                    buttonSize: field.accessorySize
                    iconName: root.resetIconName
                    iconSize: Theme.iconSize
                    iconColor: Theme.surfaceVariantText
                    tooltipText: root.resetText
                    Accessible.name: root.resetText
                    visible: root.modified
                    enabled: root.enabled
                    onClicked: root.resetRequested()
                }
            }

            Row {
                id: actionRow
                y: field.containerTop + (field.containerHeight - height) / 2
                spacing: Theme.spacingS
                visible: children.length > 0
            }
        }
    }
}
