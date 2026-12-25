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
    readonly property bool automationAvailable: d.automationAvailable ?? false
    readonly property bool gammaControlAvailable: d.gammaControlAvailable ?? false
    readonly property int gammaCurrentTemp: d.gammaCurrentTemp ?? 0
    readonly property bool gammaIsDay: d.gammaIsDay ?? true
    readonly property string gammaNextTransition: d.gammaNextTransition ?? ""
    readonly property string gammaSunriseTime: d.gammaSunriseTime ?? ""
    readonly property string gammaSunsetTime: d.gammaSunsetTime ?? ""

    function setBrightness(percentage, device, suppressOsd) {
        Bridge.act("DisplayService", "setBrightness", device === undefined ? [Number(percentage)] : [Number(percentage), String(device ?? ""), suppressOsd === true]);
    }

    function toggleNightMode() {
        Bridge.act("DisplayService", "toggleNightMode", []);
    }

    signal brightnessChanged(bool showOsd)
    signal deviceSwitched
}
