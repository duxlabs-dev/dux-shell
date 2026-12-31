import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets
import qs.DCommon.Widgets

Item {
    id: root

    readonly property real headerIconContainerSize: Math.round(Theme.iconSize * 2)

    function commit() {
        picker.apply();
    }

    // Text fields let these keys through, and the window would change page or end setup on them.
    Keys.onPressed: event => {
        switch (event.key) {
        case Qt.Key_Escape:
            root.Window.activeFocusItem.focus = false;
            event.accepted = true;
            break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Left:
        case Qt.Key_Right:
            event.accepted = true;
            break;
        }
    }

    Item {
        anchors.fill: parent
        anchors.leftMargin: Theme.spacingXL
        anchors.rightMargin: Theme.spacingXL
        anchors.topMargin: Theme.spacingL

        SettingsPage {
            contentMaxWidth: 640
            spacing: Theme.spacingL

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Theme.spacingM

                Rectangle {
                    width: root.headerIconContainerSize
                    height: root.headerIconContainerSize
                    radius: Math.round(root.headerIconContainerSize * 0.29)
                    color: Theme.primaryContainer
                    anchors.verticalCenter: parent.verticalCenter

                    DIcon {
                        anchors.centerIn: parent
                        name: "location_on"
                        size: Theme.iconSize + 4
                        color: Theme.accentOnPrimaryContainer
                    }
                }

                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacingXXS

                    StyledText {
                        text: I18n.tr("Where are you?", "greeter location page title")
                        font.pixelSize: Theme.fontSizeXLarge
                        color: Theme.surfaceText
                    }

                    StyledText {
                        text: I18n.tr("Used for weather, night mode, and timezones", "greeter location page subtitle, what the location is used for")
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.surfaceVariantText
                    }
                }
            }

            SettingsCard {
                SettingsLocationPicker {
                    id: picker
                    autoDetect: LocationService.region.auto
                    autoDetectManaged: LocationService.regionAutoManaged
                    location: SessionData.regionLocation
                    onAutoToggled: checked => SessionData.set("regionLocationAuto", checked)
                    onPicked: location => SessionData.set("regionLocation", location)
                }
            }
        }
    }
}
