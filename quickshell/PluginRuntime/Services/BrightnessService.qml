pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's BrightnessService as a sandboxed plugin sees it: the displays and lights whose
// brightness it sets, and the calls that set it.
Singleton {
    id: root

    readonly property var d: Bridge.shared.BrightnessService ?? ({})
    readonly property bool brightnessAvailable: d.brightnessAvailable ?? false
    readonly property int brightnessLevel: d.brightnessLevel ?? 0
    readonly property string currentDevice: d.currentDevice ?? ""
    readonly property var devices: d.devices ?? []
    readonly property var deviceBrightness: d.deviceBrightness ?? ({})
    readonly property int brightnessVersion: d.brightnessVersion ?? 0

    signal brightnessChanged(bool showOsd, var deviceIds)
    signal deviceSwitched

    onBrightnessVersionChanged: brightnessChanged(false, [])
    onCurrentDeviceChanged: deviceSwitched()

    function getDeviceBrightness(deviceName) {
        return deviceBrightness[deviceName] ?? 50;
    }

    function isInternalPanelName(name) {
        return /^(eDP|LVDS|DSI)/i.test(name);
    }

    function brightnessMinimum(deviceInfo) {
        return d.ranges?.[deviceInfo?.id]?.[0] ?? 1;
    }

    function brightnessMaximum(deviceInfo) {
        return d.ranges?.[deviceInfo?.id]?.[1] ?? 100;
    }

    function setBrightness(percentage, device, suppressOsd) {
        Bridge.act("BrightnessService", "setBrightness", [Number(percentage), String(device ?? ""), suppressOsd === true]);
    }

    function rescanDevices() {
        Bridge.act("BrightnessService", "rescanDevices", []);
    }
}
