pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's TailscaleService as a sandboxed plugin sees it: whether this machine is on its
// tailnet, and under which address.
Singleton {
    id: root

    readonly property var d: Bridge.shared.TailscaleService ?? ({})
    readonly property bool available: d.available ?? false
    readonly property bool connected: d.connected ?? false
    readonly property var selfNode: d.selfNode ?? null

    // What this worker holds. The shell measures for as long as it is more than none.
    property int refCount: 0
    property bool _held: false

    onRefCountChanged: {
        if (_held === refCount > 0)
            return;
        _held = refCount > 0;
        Bridge.act("TailscaleService", _held ? "hold" : "letGo", []);
    }
}
