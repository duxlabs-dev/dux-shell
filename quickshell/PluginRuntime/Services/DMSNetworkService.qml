pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's DMSNetworkService as a sandboxed plugin sees it, with the `network` state
// grant: whether there is a network, and which, and the VPNs the user has set up. Connecting to
// one is asked of the user. The saved networks are the shell's.
Singleton {
    id: root

    readonly property var d: Bridge.shared.DMSNetworkService ?? ({})
    readonly property bool networkAvailable: d.networkAvailable ?? false
    readonly property bool wifiEnabled: d.wifiEnabled ?? false
    readonly property string currentWifiSSID: d.currentWifiSSID ?? ""
    readonly property bool vpnAvailable: d.vpnAvailable ?? false
    readonly property bool vpnConnected: d.vpnConnected ?? false
    readonly property var vpnProfiles: d.vpnProfiles ?? []
    readonly property var vpnActive: d.vpnActive ?? []
    readonly property var activeNames: d.activeNames ?? []
    readonly property var activeUuids: d.activeUuids ?? []
    readonly property bool vpnIsBusy: d.vpnIsBusy ?? false
    readonly property string connectingVpnUuid: d.connectingVpnUuid ?? ""
    readonly property bool vpnConnecting: connectingVpnUuid !== ""
    readonly property string lastConnectedVpnUuid: d.lastConnectedVpnUuid ?? ""
    readonly property string vpnError: d.vpnError ?? ""
    readonly property string vpnErrorUuid: d.vpnErrorUuid ?? ""
    // The shell has the network's state for itself.
    property int refCount: 0

    function vpnStateForUuid(uuid) {
        return vpnActive.find(vpn => vpn.uuid === uuid)?.state ?? "";
    }

    function isVpnConnectingUuid(uuid) {
        return !!uuid && uuid === connectingVpnUuid;
    }

    function isActiveVpnUuid(uuid) {
        return activeUuids.indexOf(uuid) !== -1;
    }

    function connectVpn(uuidOrName, singleActive = false) {
        Bridge.act("DMSNetworkService", "connectVpn", [String(uuidOrName ?? ""), singleActive === true]);
    }

    function disconnectVpn(uuidOrName) {
        Bridge.act("DMSNetworkService", "disconnectVpn", [String(uuidOrName ?? "")]);
    }

    function disconnectAllVpns() {
        Bridge.act("DMSNetworkService", "disconnectAllVpns", []);
    }
}
