pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's IslandActivityService as a sandboxed plugin sees it: what it shows in the island
// under its own id, for as long as its worker runs. Not the renderers, which are the shell's.
Singleton {
    id: root

    function publish(source, id, payload) {
        if (!(source in Bridge.plugins))
            return false;
        Bridge.act("IslandActivityService", "publish", [String(source), String(id ?? ""), JSON.parse(JSON.stringify(payload ?? {}))]);
        return true;
    }

    function remove(source, id) {
        if (!(source in Bridge.plugins))
            return false;
        Bridge.act("IslandActivityService", "remove", [String(source), String(id ?? "")]);
        return true;
    }

    function clearSource(source) {
        if (source in Bridge.plugins)
            Bridge.act("IslandActivityService", "clearSource", [String(source)]);
    }
}
