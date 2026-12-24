pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's NetworkService as a sandboxed plugin sees it. The values are the shell's for a plugin
// with the `network` state grant, and these defaults for any other.
Singleton {
    id: root

    readonly property var d: Bridge.shared.NetworkService ?? ({})
    readonly property bool networkAvailable: d.networkAvailable ?? false
    readonly property string networkStatus: d.networkStatus ?? "disconnected"
    readonly property bool ethernetConnected: d.ethernetConnected ?? false
    readonly property string ethernetIP: d.ethernetIP ?? ""
    readonly property bool wifiConnected: d.wifiConnected ?? false
    readonly property bool wifiEnabled: d.wifiEnabled ?? false
    readonly property string wifiIP: d.wifiIP ?? ""
    readonly property string currentWifiSSID: d.currentWifiSSID ?? ""
    readonly property int wifiSignalStrength: d.wifiSignalStrength ?? 0
    readonly property string wifiSignalIcon: d.wifiSignalIcon ?? "wifi_off"
    readonly property bool cellularConnected: d.cellularConnected ?? false
    readonly property string connectivity: d.connectivity ?? "unknown"
    readonly property bool wifiAvailable: d.wifiAvailable ?? false
    readonly property string wifiInterface: d.wifiInterface ?? ""
    readonly property bool wifiToggling: d.wifiToggling ?? false
    readonly property bool isWifiConnecting: d.isWifiConnecting ?? false
}
