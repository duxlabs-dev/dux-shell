pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's NotificationService as a sandboxed plugin sees it, once the user let it read the
// notifications: what they say, without their pictures and actions.
Singleton {
    id: root

    readonly property var d: Bridge.shared.NotificationService ?? ({})
    readonly property var historyList: d.historyList ?? []
    readonly property var allWrappers: d.shown ?? []

    function dismissNotification(wrapper) {
        if (wrapper?.id)
            Bridge.act("NotificationService", "dismiss", [String(wrapper.id)]);
    }
}
