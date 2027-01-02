pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets
import qs.Services
import qs.DCommon.Widgets

Item {
    id: networkStatusTab

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    Component.onCompleted: {
        NetworkService.addRef();
    }

    Component.onDestruction: {
        NetworkService.removeRef();
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                id: root

                settingKey: "networkStatus"
                tags: ["status", "network", "connectivity", "internet"]

                width: parent.width

                SettingsRow {
                    title: I18n.tr("Backend")
                    trailingBadge: NetworkService.backend || I18n.tr("Unknown")
                }

                SettingsRow {
                    title: I18n.tr("Status")
                    trailingBadge: {
                        switch (NetworkService.networkStatus) {
                        case "ethernet":
                            return I18n.tr("Ethernet");
                        case "wifi":
                            return I18n.tr("Wi-Fi", "wireless network, page and section title");
                        case "cellular":
                            return I18n.tr("Cellular");
                        case "disconnected":
                            return I18n.tr("Disconnected");
                        default:
                            return NetworkService.networkStatus || I18n.tr("Unknown");
                        }
                    }

                    DBadge {
                        color: {
                            switch (NetworkService.networkStatus) {
                            case "ethernet":
                            case "wifi":
                            case "cellular":
                                return Theme.success;
                            case "disconnected":
                                return Theme.error;
                            default:
                                return Theme.warning;
                            }
                        }
                    }
                }

                SettingsRow {
                    visible: NetworkService.primaryConnection.length > 0
                    title: I18n.tr("Primary", "primary network connection label", true)
                    trailingBadge: NetworkService.primaryConnection
                }

                SettingsRow {
                    visible: NetworkService.connectivitySupported && NetworkService.connectivityCheckEnabled
                    title: I18n.tr("Internet")
                    trailingBadge: NetworkService.connectivity === "portal" ? "" : connectivityText
                    trailingBadgeColor: NetworkService.connectivity === "limited" ? Theme.warning : supportingContentColor

                    readonly property string connectivityText: {
                        switch (NetworkService.connectivity) {
                        case "full":
                            return I18n.tr("Connected");
                        case "limited":
                            return I18n.tr("Limited connectivity", "connected to a network without internet access");
                        case "none":
                            return I18n.tr("Disconnected");
                        default:
                            return I18n.tr("Unknown");
                        }
                    }

                    DButton {
                        visible: NetworkService.connectivity === "portal"
                        text: I18n.tr("Log in to network", "captive portal: open the login page")
                        iconName: "login"
                        onClicked: NetworkService.openCaptivePortal()
                    }

                    DActionButton {
                        iconName: "refresh"
                        Accessible.name: I18n.tr("Refresh", "verb, button that reloads a list or status")
                        onClicked: NetworkService.checkConnectivity()
                    }
                }

                SettingsRow {
                    visible: NetworkService.backend === "networkmanager" && [NetworkService.ethernetDevices, NetworkService.wifiDevices, NetworkService.cellularDevices].filter(d => (d?.length ?? 0) > 0).length > 1
                    title: I18n.tr("Preference", "noun, which network connection type is preferred")

                    DButtonGroup {
                        id: preferenceButtons
                        arrowKeysSelect: false
                        readonly property var preferenceValues: {
                            const values = ["auto"];
                            if ((NetworkService.ethernetDevices?.length ?? 0) > 0)
                                values.push("ethernet");
                            if ((NetworkService.wifiDevices?.length ?? 0) > 0)
                                values.push("wifi");
                            if ((NetworkService.cellularDevices?.length ?? 0) > 0)
                                values.push("cellular");
                            const stored = NetworkService.userPreference;
                            if (stored && !values.includes(stored))
                                values.push(stored);
                            return values;
                        }
                        readonly property var labelsByValue: ({
                                "auto": I18n.tr("Auto"),
                                "ethernet": I18n.tr("Ethernet"),
                                "wifi": I18n.tr("Wi-Fi", "wireless network, page and section title"),
                                "cellular": I18n.tr("Cellular")
                            })

                        model: preferenceValues.map(v => labelsByValue[v] || v)
                        currentIndex: Math.max(0, preferenceValues.indexOf(NetworkService.userPreference))
                        onSelectionChanged: (index, selected) => {
                            if (!selected)
                                return;
                            NetworkService.setNetworkPreference(preferenceValues[index] || "auto");
                        }
                    }
                }

                SettingsToggleRow {
                    settingKey: "networkConnectivityCheck"
                    tags: ["connectivity", "captive portal", "portal", "internet", "login"]
                    text: I18n.tr("Connectivity checking", "NetworkManager periodically checks internet access and captive portals")
                    visible: NetworkService.connectivitySupported && NetworkService.connectivityCheckAvailable
                    checked: NetworkService.connectivityCheckEnabled
                    onToggled: checked => NetworkService.setConnectivityCheckEnabled(checked)
                }
            }
        }
    }
}
