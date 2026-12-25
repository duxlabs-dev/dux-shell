pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's MangoService as a sandboxed plugin sees it: mango's windows and outputs.
Singleton {
    id: root

    readonly property var d: Bridge.shared.MangoService ?? ({})
    readonly property bool available: d.available ?? false
    readonly property string socketPath: d.socketPath ?? ""
    readonly property var windows: d.windows ?? []
    readonly property var outputs: d.outputs ?? ({})
    readonly property string activeOutput: d.activeOutput ?? ""
    readonly property int tagCount: d.tagCount ?? 9
    readonly property string currentKeyboardLayout: d.currentKeyboardLayout ?? ""

    signal stateChanged

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "shared.signal" && data.service === "MangoService" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }

    function getOutputState(outputName) {
        return outputs[outputName] ?? null;
    }

    // Of what mango can be told, hiding and focusing one window. The answer is in mango's words.
    function dispatch(command, callback) {
        Bridge.act("MangoService", "dispatch", [String(command ?? "")], (result, error) => callback?.(JSON.stringify({
                success: !error,
                error: error || undefined
            })));
    }
}
