pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's DisplayService as a sandboxed plugin sees it. The values are the shell's for a plugin
// with the `display` state grant, and these defaults for any other.
Singleton {
    id: root

    readonly property var d: Bridge.shared.DisplayService ?? ({})
    readonly property bool brightnessAvailable: d.brightnessAvailable ?? false
    readonly property int brightnessLevel: d.brightnessLevel ?? 0
    readonly property bool nightModeEnabled: d.nightModeEnabled ?? false

    function setBrightness(percentage, device, suppressOsd) {
        Bridge.act("DisplayService", "setBrightness", device === undefined ? [Number(percentage)] : [Number(percentage), String(device ?? ""), suppressOsd === true]);
    }

    function toggleNightMode() {
        Bridge.act("DisplayService", "toggleNightMode", []);
    }

    signal brightnessChanged(bool showOsd)
    signal deviceSwitched
}
