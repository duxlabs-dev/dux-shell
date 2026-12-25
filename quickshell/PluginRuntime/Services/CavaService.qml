pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's CavaService as a sandboxed plugin sees it: how loud six bands of what is played
// are, while something of the plugin's holds a reference.
Singleton {
    id: root

    readonly property var d: Bridge.shared.CavaService ?? ({})
    readonly property var values: d.values ?? [0, 0, 0, 0, 0, 0]
    readonly property bool cavaAvailable: d.cavaAvailable ?? false

    // What this worker holds. The shell measures for as long as it is more than none.
    property int refCount: 0
    property bool _held: false

    onRefCountChanged: {
        if (_held === refCount > 0)
            return;
        _held = refCount > 0;
        Bridge.act("CavaService", _held ? "hold" : "letGo", []);
    }
}
