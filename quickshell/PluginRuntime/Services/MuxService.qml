pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's MuxService as a sandboxed plugin sees it: which terminal the user has.
Singleton {
    id: root

    readonly property var d: Bridge.shared.MuxService ?? ({})
    readonly property string terminal: d.terminal || "ghostty"

    function getTerminalFlag(terminal) {
        return terminal === root.terminal && d.terminalFlag ? d.terminalFlag : ["-e"];
    }
}
