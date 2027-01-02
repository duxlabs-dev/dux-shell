pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets
import qs.Services
import qs.DCommon.Widgets

Item {
    id: networkEthernetTab

    property var parentModal

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    Component.onCompleted: {
        NetworkService.addRef();
    }

    Component.onDestruction: {
        NetworkService.removeRef();
    }

    function deviceStateText(state) {
        switch (state) {
        case "activated":
            return I18n.tr("Connected");
        case "disconnected":
            return I18n.tr("Disconnected");
        case "unavailable":
            return I18n.tr("Unavailable");
        default:
            return state || I18n.tr("Unknown");
        }
    }

    function deviceDetailFields(dev) {
        const fields = [];
        if (dev.ip)
            fields.push({
                label: "IP",
                value: dev.ip
            });
        if (dev.speed && dev.speed > 0)
            fields.push({
                label: I18n.tr("Speed", "noun, ethernet link speed detail label"),
                value: dev.speed + " Mbps"
            });
        if (dev.hwAddress)
            fields.push({
                label: "MAC",
                value: dev.hwAddress
            });
        if (dev.driver)
            fields.push({
                label: I18n.tr("Driver"),
                value: dev.driver
            });
        fields.push({
            label: I18n.tr("State"),
            value: dev.state || I18n.tr("Unknown")
        });

        return fields;
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                id: root

                property string expandedEthDevice: ""

                settingKey: "networkEthernet"
                tags: ["ethernet", "wired", "network", "adapters", "connection"]

                width: parent.width

                SettingsRow {
                    title: I18n.tr("Ethernet")
                    subtitle: {
                        const devices = NetworkService.ethernetDevices;
                        const connected = devices.filter(d => d.connected).length;
                        if (devices.length === 0)
                            return I18n.tr("No adapters");
                        if (connected === 0)
                            return devices.length === 1 ? I18n.tr("%1 adapter, none connected", "singular, ethernet summary, %1 is 1").arg(devices.length) : I18n.tr("%1 adapters, none connected", "plural, ethernet summary, %1 is a count").arg(devices.length);
                        return I18n.tr("%1 connected", "network adapter summary, %1 is a count of connected adapters").arg(connected);
                    }
                    subtitleColor: NetworkService.ethernetConnected ? Theme.primary : Theme.surfaceVariantText
                }

                Repeater {
                    model: NetworkService.ethernetDevices

                    delegate: Column {
                        id: ethernetDelegate
                        required property var modelData

                        readonly property bool isConnected: modelData.connected || false
                        readonly property bool isExpanded: isConnected && root.expandedEthDevice === modelData.name

                        width: parent?.width ?? 0
                        spacing: SettingsMetrics.groupGap

                        SettingsRow {
                            iconName: "lan"
                            title: ethernetDelegate.modelData.name || I18n.tr("Unknown")
                            subtitle: [networkEthernetTab.deviceStateText(ethernetDelegate.modelData.state), ethernetDelegate.modelData.ip].filter(Boolean).join(" • ")
                            active: ethernetDelegate.isConnected

                            DActionButton {
                                iconName: ethernetDelegate.isExpanded ? "expand_less" : "expand_more"
                                Accessible.name: ethernetDelegate.isExpanded ? I18n.tr("Collapse") : I18n.tr("Expand")
                                visible: ethernetDelegate.isConnected
                                onClicked: {
                                    if (ethernetDelegate.isExpanded) {
                                        root.expandedEthDevice = "";
                                        return;
                                    }
                                    root.expandedEthDevice = ethernetDelegate.modelData.name;
                                    NetworkService.fetchWiredNetworkInfo(ethernetDelegate.modelData.connectionUuid || NetworkService.ethernetConnectionUuid);
                                }
                            }

                            DActionButton {
                                iconName: "edit"
                                Accessible.name: I18n.tr("Edit")
                                visible: ethernetDelegate.isConnected && NetworkService.connectionEditorSupported && !!ethernetDelegate.modelData.connectionUuid
                                onClicked: {
                                    const uuid = ethernetDelegate.modelData.connectionUuid;
                                    const profile = NetworkService.wiredConnections.find(c => c.uuid === uuid);
                                    SettingsUiState.selectConnection(uuid, profile?.id || ethernetDelegate.modelData.name, "");
                                    networkEthernetTab.parentModal?.navigateTo("network_connection");
                                }
                            }

                            DActionButton {
                                iconName: "link"
                                tooltipText: I18n.tr("Connect")
                                visible: !ethernetDelegate.isConnected && ethernetDelegate.modelData.state !== "unmanaged" && NetworkService.ethernetDeviceConnectSupported
                                onClicked: NetworkService.connectEthernetDevice(ethernetDelegate.modelData.name)
                            }

                            DActionButton {
                                iconName: "link_off"
                                stateColor: Theme.error
                                tooltipText: I18n.tr("Disconnect")
                                // systemd-networkd can't disconnect a device
                                visible: ethernetDelegate.isConnected && !NetworkService.backend.includes("networkd")
                                onClicked: NetworkService.disconnectEthernetDevice(ethernetDelegate.modelData.name)
                            }
                        }

                        SettingsRow {
                            visible: ethernetDelegate.isExpanded
                            body: Column {
                                width: parent.width
                                spacing: Theme.spacingS

                                Flow {
                                    width: parent.width
                                    spacing: Theme.spacingXS

                                    Repeater {
                                        model: ethernetDelegate.isExpanded ? networkEthernetTab.deviceDetailFields(ethernetDelegate.modelData) : []

                                        delegate: DDetailChip {
                                            required property var modelData

                                            label: modelData.label
                                            value: modelData.value
                                        }
                                    }
                                }

                                DSpinner {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    size: Theme.iconSizeMedium
                                    visible: NetworkService.networkWiredInfoLoading
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: !NetworkService.connectionEditorSupported && NetworkService.wiredConnections.length > 0

            SettingsCard {
                title: I18n.tr("Saved configurations")

                Repeater {
                    model: NetworkService.wiredConnections

                    delegate: SettingsRow {
                        required property var modelData

                        iconName: "lan"
                        title: modelData.id || I18n.tr("Unknown")
                        subtitle: modelData.isActive ? I18n.tr("Active") : ""
                        active: modelData.isActive
                        clickable: !modelData.isActive
                        onClicked: NetworkService.connectToSpecificWiredConfig(modelData.uuid)
                    }
                }
            }
        }

        NetworkConnectionsNavRow {
            parentModal: networkEthernetTab.parentModal
        }
    }
}
