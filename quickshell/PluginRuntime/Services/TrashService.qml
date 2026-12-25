pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's TrashService as a sandboxed plugin sees it. It counts while a dock shows the
// trash, as it does for a plugin inside of the shell.
Singleton {
    id: root

    readonly property var d: Bridge.shared.TrashService ?? ({})
    readonly property int count: d.count ?? 0
    readonly property bool isEmpty: count === 0

    function refreshCount() {
        Bridge.act("TrashService", "refreshCount", []);
    }

    // With the user's file manager, whichever a plugin names.
    function openTrash(options) {
        Bridge.act("TrashService", "openTrash", []);
    }

    function emptyTrash() {
        Bridge.act("TrashService", "emptyTrash", []);
    }
}
