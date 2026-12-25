pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's BatteryService as a sandboxed plugin sees it. The values are the shell's for a plugin
// with the `battery` state grant, and these defaults for any other.
Singleton {
    id: root

    readonly property var d: Bridge.shared.BatteryService ?? ({})
    readonly property bool batteryAvailable: d.batteryAvailable ?? false
    readonly property real batteryLevel: d.batteryLevel ?? 0
    readonly property real displayBatteryLevel: d.displayBatteryLevel ?? batteryLevel
    readonly property bool isCharging: d.isCharging ?? false
    readonly property bool isPluggedIn: d.isPluggedIn ?? true
    readonly property bool isLowBattery: d.isLowBattery ?? false
    readonly property bool isCriticalBattery: d.isCriticalBattery ?? false
    readonly property string batteryStatus: d.batteryStatus ?? ""
    readonly property string batteryHealth: d.batteryHealth ?? ""
    readonly property real changeRate: d.changeRate ?? 0
    readonly property real signedChangeRate: d.signedChangeRate ?? 0
    readonly property real batteryCapacity: d.batteryCapacity ?? 0
    readonly property real batteryEnergy: d.batteryEnergy ?? 0
    readonly property string displayBatteryLevelText: d.displayBatteryLevelText ?? displayBatteryLevel.toString()
    readonly property var peripheralDevices: d.peripheralDevices ?? []
    readonly property var bluetoothDevices: d.bluetoothDevices ?? []
    property int refCount: 0

    // The shell looks for the batteries of what is connected while a plugin holds a reference.
    function addRef() {
        refCount++;
        Bridge.act("BatteryService", "addRef", []);
    }

    function removeRef() {
        refCount = Math.max(0, refCount - 1);
        Bridge.act("BatteryService", "removeRef", []);
    }

    // Worked out by the shell's own, which knows the battery.
    function formatTimeRemaining() {
        return d.timeRemaining ?? "Unknown";
    }

    function getBatteryIcon() {
        return d.batteryIcon ?? "power";
    }

    function formatPowerRate(compact) {
        return (compact ? d.powerRateCompact : d.powerRate) ?? "";
    }
}
