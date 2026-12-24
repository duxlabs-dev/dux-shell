pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's DMSNetworkService as a sandboxed plugin sees it, with the `network` state
// grant: whether there is a network, and which. Connecting and the saved networks are the
// shell's.
Singleton {
    readonly property var d: Bridge.shared.DMSNetworkService ?? ({})
    readonly property bool networkAvailable: d.networkAvailable ?? false
    readonly property bool wifiEnabled: d.wifiEnabled ?? false
    readonly property string currentWifiSSID: d.currentWifiSSID ?? ""
    readonly property bool vpnAvailable: d.vpnAvailable ?? false
    readonly property bool vpnConnected: d.vpnConnected ?? false
}
