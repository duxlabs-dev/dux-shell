pragma ComponentBehavior: Bound

import QtQuick
import qs.Modals.DLauncherV2

EmbeddedLauncherFace {
    id: root

    required property var controller

    hostOpen: root.controller.launcherSessionActive
    maxHeight: root.controller.launcherMaxHeight

    onCloseRequested: root.controller.requestCollapse()
    onContentImplicitHeightChanged: height => root.controller.setDestinationContentHeight("launcher", height)
    onActiveFocusChanged: root.controller.launcherInputFocused = activeFocus
    Component.onDestruction: root.controller.launcherInputFocused = false

    Connections {
        target: root.controller

        // Synchronous so the results are ready before the first morph frame.
        function onSessionStarted(activityId) {
            if (activityId !== "launcher")
                return;
            const pendingQuery = root.controller.launcherPendingQuery;
            const pendingMode = root.controller.launcherPendingMode;
            // Used once: the face stays loaded between opens.
            root.controller.launcherPendingQuery = "";
            root.controller.launcherPendingMode = "";
            root.initializeSession(pendingQuery, pendingMode);
        }
    }
}
