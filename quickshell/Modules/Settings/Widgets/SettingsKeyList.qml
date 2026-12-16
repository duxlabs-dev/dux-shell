pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

Column {
    id: root

    property var keys: []
    property bool single: false
    property bool removable: true
    property string label: ""
    property string hint: ""
    property var keyNaming: null
    property bool keepsFormKeys: true
    property bool inhibitsShortcuts: true

    signal editRequested(int index)
    signal keysEdited(var keys)

    function commitKey(index, key) {
        if (key === "")
            return;
        const edited = index < 0 ? keys.concat(key) : keys.map((existing, i) => i === index ? key : existing);
        keysEdited(edited.filter((existing, i) => edited.indexOf(existing) === i));
    }

    spacing: Theme.spacingXS

    Repeater {
        model: root.keys

        delegate: Row {
            id: keyLine

            required property string modelData
            required property int index

            anchors.right: parent?.right
            spacing: Theme.spacingS

            DKeyCombo {
                combo: keyLine.modelData
                keyColor: SettingsMetrics.controlColor
                anchors.verticalCenter: parent.verticalCenter
            }

            DActionButton {
                iconName: "edit"
                Accessible.name: I18n.tr("Edit")
                Accessible.description: root.label + ", " + keyLine.modelData
                anchors.verticalCenter: parent.verticalCenter
                onClicked: root.editRequested(keyLine.index)
            }

            DActionButton {
                visible: root.removable
                iconName: "delete"
                iconColor: Theme.error
                Accessible.name: I18n.tr("Delete")
                Accessible.description: root.label + ", " + keyLine.modelData
                anchors.verticalCenter: parent.verticalCenter
                onClicked: root.keysEdited(root.keys.filter((_, i) => i !== keyLine.index))
            }

            Item {
                width: addButton.width
                height: addButton.height
                visible: !root.single
                anchors.verticalCenter: parent.verticalCenter

                DActionButton {
                    id: addButton
                    visible: keyLine.index === root.keys.length - 1
                    iconName: "add"
                    Accessible.name: I18n.tr("Add")
                    Accessible.description: root.label
                    onClicked: root.editRequested(-1)
                }
            }
        }
    }

    Row {
        visible: root.keys.length === 0
        anchors.right: parent.right
        spacing: Theme.spacingS

        StyledText {
            text: I18n.tr("Not bound")
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.surfaceVariantText
            anchors.verticalCenter: parent.verticalCenter
        }

        DActionButton {
            iconName: "add"
            Accessible.name: I18n.tr("Add")
            Accessible.description: root.label
            anchors.verticalCenter: parent.verticalCenter
            onClicked: root.editRequested(-1)
        }
    }
}
