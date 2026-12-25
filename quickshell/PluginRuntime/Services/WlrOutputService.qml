pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's WlrOutputService as a sandboxed plugin sees it: the outputs and their modes.
Singleton {
    id: root

    readonly property var d: Bridge.shared.WlrOutputService ?? ({})
    readonly property bool wlrOutputAvailable: d.wlrOutputAvailable ?? false
    readonly property var outputs: d.outputs ?? []

    signal stateChanged

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "shared.signal" && data.service === "WlrOutputService" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }

    function getOutput(name) {
        return outputs.find(output => output.name === name) ?? null;
    }
}
