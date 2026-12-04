import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Column {
    id: root

    property var page: null

    width: parent?.width ?? 0
    spacing: Theme.spacingL

    function addIgnoredNode() {
        const name = ignoreEditor.value.trim();
        if (!name || SettingsData.privacyIgnoredNodes.includes(name))
            return;
        SettingsData.set("privacyIgnoredNodes", SettingsData.privacyIgnoredNodes.concat([name]));
        ignoreEditor.value = "";
    }

    SettingsCard {
        title: I18n.tr("Always on icons")
        settingKey: "barWidgetPrivacy"

        SettingsToggleRow {
            iconName: "mic"
            text: I18n.tr("Microphone", "toggle for the microphone indicator icon")
            checked: root.page.value("privacyShowMicIcon")
            onToggled: checked => root.page.set("privacyShowMicIcon", checked)
        }

        SettingsToggleRow {
            iconName: "camera_video"
            text: I18n.tr("Camera", "toggle for the camera indicator icon")
            checked: root.page.value("privacyShowCameraIcon")
            onToggled: checked => root.page.set("privacyShowCameraIcon", checked)
        }

        SettingsToggleRow {
            iconName: "screen_share"
            text: I18n.tr("Screen sharing")
            checked: root.page.value("privacyShowScreenShareIcon")
            onToggled: checked => root.page.set("privacyShowScreenShareIcon", checked)
        }

        SettingsToggleRow {
            iconName: "connected_tv"
            text: I18n.tr("Remote access", "toggle for the remote access (SSH, VNC, RDP) indicator icon")
            checked: root.page.value("privacyShowRemoteIcon")
            onToggled: checked => root.page.set("privacyShowRemoteIcon", checked)
        }
    }

    SettingsCard {
        title: I18n.tr("Ignored streams", "privacy indicator settings card: PipeWire streams that never light the indicator")
        settingKey: "privacyIgnoredNodes"
        tags: ["pipewire", "microphone", "camera", "ignore", "exclude"]

        SettingsTextFieldRow {
            id: ignoreEditor
            leftIconName: "graphic_eq"
            text: I18n.tr("Stream name", "privacy indicator: field to add an ignored PipeWire stream")
            description: I18n.tr("Streams whose app or node name contains this text never light the indicator", "privacy indicator ignored streams field description")
            placeholderText: I18n.tr("e.g., rnnoise", "privacy indicator ignored stream placeholder, rnnoise is a noise suppression filter")
            onAccepted: root.addIgnoredNode()

            actions: [
                DIconButton {
                    variant: "filled"
                    iconName: "add"
                    Accessible.name: I18n.tr("Add")
                    enabled: ignoreEditor.value.trim() !== ""
                    onClicked: root.addIgnoredNode()
                }
            ]
        }

        Repeater {
            model: SettingsData.privacyIgnoredNodes

            delegate: SettingsRow {
                id: ignoredRow

                required property string modelData
                required property int index

                title: modelData
                iconName: "visibility_off"

                DActionButton {
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "delete"
                    iconColor: Theme.error
                    Accessible.name: I18n.tr("Remove")
                    onClicked: SettingsData.set("privacyIgnoredNodes", SettingsData.privacyIgnoredNodes.filter((name, i) => i !== ignoredRow.index))
                }
            }
        }
    }
}
