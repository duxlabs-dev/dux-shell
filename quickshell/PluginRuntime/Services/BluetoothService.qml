pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's BluetoothService as a sandboxed plugin sees it: the adapter and the devices it
// knows, as data. What changes them are the commands of a plugin with the permission for it.
Singleton {
    id: root

    readonly property var d: Bridge.shared.BluetoothService ?? ({})
    readonly property bool available: d.available ?? false
    readonly property bool enabled: d.enabled ?? false
    readonly property bool discovering: d.discovering ?? false
    readonly property bool connected: d.connected ?? false
    readonly property QtObject devices: QtObject {
        readonly property var values: root.d.known ?? []
    }
    readonly property var adapter: available ? adapterObject : null
    readonly property var pairedDevices: devices.values.filter(device => device.paired || device.trusted)
    readonly property var allDevicesWithBattery: devices.values.filter(device => device.batteryAvailable && device.battery > 0)

    QtObject {
        id: adapterObject

        readonly property bool enabled: root.enabled
        readonly property bool discovering: root.discovering
        readonly property var devices: root.devices
    }
}
