pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets
import qs.Services
import qs.DCommon.Widgets

Item {
    id: networkCellularTab

    property var parentModal

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    Component.onCompleted: NetworkService.addRef()
    Component.onDestruction: NetworkService.removeRef()

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                id: root

                settingKey: "networkCellular"
                tags: ["cellular", "mobile", "modem", "wwan", "lte", "gsm", "cdma", "network"]
                width: parent.width

                SettingsToggleRow {
                    text: I18n.tr("Cellular")
                    description: {
                        if (!NetworkService.cellularHardwareEnabled)
                            return I18n.tr("Unavailable");
                        if (NetworkService.cellularToggling)
                            return NetworkService.cellularEnabled ? I18n.tr("Disabling cellular...") : I18n.tr("Enabling cellular...");
                        if (!NetworkService.cellularEnabled)
                            return I18n.tr("Disabled");
                        const devices = NetworkService.cellularDevices || [];
                        const connected = devices.filter(d => d.connected).length;
                        if (devices.length === 0)
                            return I18n.tr("No devices found");
                        if (connected === 0)
                            return I18n.tr("Disconnected");
                        return I18n.tr("%1 connected").arg(connected);
                    }
                    checked: NetworkService.cellularEnabled
                    enabled: NetworkService.cellularHardwareEnabled
                    toggling: NetworkService.cellularToggling
                    onToggled: NetworkService.toggleCellularRadio()
                }

                Repeater {
                    model: NetworkService.cellularEnabled ? (NetworkService.cellularDevices || []) : []

                    delegate: SettingsRow {
                        id: modemRow
                        required property var modelData

                        function toggleConnection() {
                            if (active) {
                                NetworkService.disconnectCellularDevice(modelData.name);
                                return;
                            }
                            NetworkService.connectCellular();
                        }

                        iconName: "network_cell"
                        title: modelData.name || I18n.tr("Unknown")
                        subtitle: [modelData.state || I18n.tr("Unknown"), modelData.ip].filter(Boolean).join(" • ")
                        active: modelData.connected || false
                        clickable: true
                        onClicked: toggleConnection()

                        DActionButton {
                            iconName: modemRow.active ? "link_off" : "link"
                            stateColor: modemRow.active ? Theme.error : Theme.primary
                            tooltipText: modemRow.active ? I18n.tr("Disconnect") : I18n.tr("Connect")
                            onClicked: modemRow.toggleConnection()
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: NetworkService.cellularEnabled && (NetworkService.cellularConnections?.length ?? 0) > 0 // search: NetworkService.cellularEnabled

            SettingsCard {
                title: I18n.tr("Saved configurations")
                iconName: "sim_card"
                settingKey: "networkCellularProfiles"
                tags: ["cellular", "mobile", "profile", "apn", "sim"]
                width: parent.width

                Repeater {
                    model: NetworkService.cellularConnections || []

                    delegate: SettingsRow {
                        id: profileRow
                        required property var modelData

                        iconName: "sim_card"
                        title: modelData.id || I18n.tr("Unknown")
                        subtitle: active ? I18n.tr("Connected") : (modelData.type || I18n.tr("Available"))
                        active: modelData.isActive || false
                        clickable: !active
                        onClicked: NetworkService.connectToSpecificCellularConfig(modelData.uuid)

                        DActionButton {
                            iconName: "edit"
                            Accessible.name: I18n.tr("Edit")
                            visible: NetworkService.connectionEditorSupported
                            onClicked: {
                                SettingsUiState.selectConnection(profileRow.modelData.uuid, profileRow.modelData.id, "");
                                networkCellularTab.parentModal?.navigateTo("network_connection");
                            }
                        }

                        DActionButton {
                            iconName: profileRow.active ? "link_off" : "link"
                            tooltipText: profileRow.active ? I18n.tr("Disconnect") : I18n.tr("Connect")
                            stateColor: profileRow.active ? Theme.error : Theme.primary
                            onClicked: {
                                if (profileRow.active) {
                                    NetworkService.toggleNetworkConnection("cellular");
                                    return;
                                }
                                NetworkService.connectToSpecificCellularConfig(profileRow.modelData.uuid);
                            }
                        }
                    }
                }
            }
        }

        NetworkConnectionsNavRow {
            parentModal: networkCellularTab.parentModal
        }
    }
}
