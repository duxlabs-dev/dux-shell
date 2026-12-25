pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's SystemUpdateService as a sandboxed plugin sees it: how many updates there are
// and whether the shell is at them.
Singleton {
    id: root

    readonly property var d: Bridge.shared.SystemUpdateService ?? ({})
    readonly property bool sysupdateAvailable: d.sysupdateAvailable ?? false
    readonly property bool isChecking: d.isChecking ?? false
    readonly property bool isUpgrading: d.isUpgrading ?? false
    readonly property int updateCount: d.updateCount ?? 0
}
