pragma ComponentBehavior: Bound

import QtQuick
import qs.Common

FocusScope {
    id: root

    required property var launcherController
    property var transientSurfaceTracker: null
    property var effectiveScreen: null
    property real screenWidth: effectiveScreen?.width ?? 1920
    property real screenHeight: effectiveScreen?.height ?? 1080
    property real alignedX: 0
    property real alignedY: 0
    property bool hostOpen: false
    property bool hostClosing: false
    property real maxHeight: 480

    signal closeRequested
    signal contentImplicitHeightChanged(real height)

    clip: true

    function focusFace() {
        launcherContent.searchField.forceActiveFocus();
        return true;
    }

    function closeTransientUi() {
        launcherContent.closeTransientUi?.();
    }

    function initializeSession(pendingQuery, pendingMode) {
        const query = pendingQuery || "";
        const targetQuery = query || (SettingsData.rememberLastQuery ? (SessionData.launcherLastQuery || "") : "");
        const targetMode = (pendingMode || "") || SessionData.getLauncherRestoreMode();

        launcherContent.closeTransientUi?.();
        launcherContent.suspendSearchUpdates = true;
        launcherContent.searchField.text = targetQuery;
        launcherContent.suspendSearchUpdates = false;
        launcherController.openSession(targetQuery, !!query, targetMode, true);

        launcherContent.resetScroll();
        root.focusFace();
        if (!query) {
            launcherContent.searchField.selectAll();
            return;
        }
        launcherContent.searchField.cursorPosition = targetQuery.length;
    }

    QtObject {
        id: hostContract

        readonly property bool spotlightOpen: root.hostOpen
        readonly property bool isClosing: root.hostClosing
        readonly property bool contentVisible: true
        readonly property var effectiveScreen: root.effectiveScreen
        readonly property real screenWidth: root.screenWidth
        readonly property real screenHeight: root.screenHeight
        readonly property real alignedX: root.alignedX
        readonly property real alignedY: root.alignedY

        function hide() {
            root.closeRequested();
        }
    }

    MouseArea {
        anchors.fill: parent
        z: -1
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => mouse.accepted = true
        onClicked: mouse => mouse.accepted = true
    }

    SpotlightLauncherContent {
        id: launcherContent

        anchors.fill: parent
        anchors.margins: Theme.spacingM
        parentModal: hostContract
        resultsInset: 0
        resultsBottomInset: 0
        controllerOverride: root.launcherController
        transientSurfaceTracker: root.transientSurfaceTracker
        showResultsWithoutQuery: true
        resizeAnimated: false
        maxResultsHeight: Math.max(120, root.maxHeight - Theme.spacingM * 2 - launcherContent.searchAreaHeight - launcherContent.actionPanelHeight)

        onImplicitHeightChanged: root.contentImplicitHeightChanged(implicitHeight + Theme.spacingM * 2)
    }

    Keys.onPressed: event => launcherContent.activeContextMenu.handleKey(event)
}
