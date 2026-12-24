pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Runtime

// The shell's BlurService as a sandboxed plugin sees it: whether what is behind the shell's
// windows is blurred, which the shell's own widgets look at. A worker blurs nothing itself.
Singleton {
    readonly property bool available: Bridge.shared.BlurService?.available ?? false
    readonly property bool enabled: available && SettingsData.blurEnabled
}
