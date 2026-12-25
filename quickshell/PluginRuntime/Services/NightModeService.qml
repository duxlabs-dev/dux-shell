pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's NightModeService as a sandboxed plugin sees it: whether night mode is on.
Singleton {
    id: root

    readonly property var d: Bridge.shared.NightModeService ?? ({})
    readonly property bool nightModeEnabled: d.nightModeEnabled ?? false
    readonly property bool gammaIsDay: d.gammaIsDay ?? true
}
