pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Modules.ScreenCorners

FocusScope {
    id: root

    required property WlSessionLock lock
    required property var pam
    required property string sharedPasswordBuffer
    required property string screenName
    property bool inputRevealed: false
    signal inputRevealRequested(bool revealed)

    required property bool isLocked
    property bool screenActive: true

    signal passwordChanged(string newPassword)
    signal unlockRequested

    property point lastPointerPos: Qt.point(NaN, NaN)

    Timer {
        id: focusPasswordTimer
        interval: Timing.debounce
        repeat: false
        onTriggered: {
            if (root.isLocked && root.visible && !videoScreensaver.active && !lockContent.powerMenuOpen) {
                lockContent.focusPasswordField();
            }
        }
    }

    Connections {
        target: root.lock
        function onSecureChanged() {
            if (root.lock.secure && !videoScreensaver.active) {
                focusPasswordTimer.restart();
            }
        }
    }

    Connections {
        target: SessionService
        function onSessionResumed() {
            if (root.isLocked && !videoScreensaver.active) {
                focusPasswordTimer.restart();
            }
        }
    }

    HoverHandler {
        enabled: root.pam.awaitingActivityRetry || root.pam.faceAuthDetected || root.pam.faceServiceAvailable
        // Qt re-sends hover on repaints, so a resting pointer also lands here
        onPointChanged: {
            const pos = point.scenePosition;
            const last = root.lastPointerPos;
            if (pos.x === last.x && pos.y === last.y)
                return;
            root.lastPointerPos = pos;
            if (isNaN(last.x))
                return;
            root.pam.retryFprintOnActivity();
            root.pam.tryActivityAuth();
        }
    }

    PointHandler {
        onActiveChanged: {
            if (active) {
                root.pam.retryFprintOnActivity();
                root.pam.tryActivityAuth();
            }
        }
    }

    Keys.onPressed: event => {
        root.pam.retryFprintOnActivity();
        if (event.key !== Qt.Key_Escape)
            root.pam.tryActivityAuth();
        if (videoScreensaver.active && videoScreensaver.inputEnabled) {
            videoScreensaver.dismiss();
            event.accepted = true;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "transparent"
    }

    LockScreenContent {
        id: lockContent

        anchors.fill: parent
        demoMode: false
        sessionLock: root.lock
        videoPlaybackEnabled: root.screenActive && !videoScreensaver.active
        pam: root.pam
        passwordBuffer: root.sharedPasswordBuffer
        inputRevealed: root.inputRevealed
        onInputRevealRequested: revealed => root.inputRevealRequested(revealed)
        screenName: root.screenName
        enabled: !videoScreensaver.active
        focus: !videoScreensaver.active
        opacity: videoScreensaver.active ? 0 : 1
        onUnlockRequested: root.unlockRequested()
        onPasswordEdited: text => root.passwordChanged(text)

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }
    }

    VideoScreensaver {
        id: videoScreensaver
        anchors.fill: parent
        screenName: root.screenName
        surfaceShown: root.lock.secure
        onDismissed: Qt.callLater(() => lockContent.focusPasswordField())
    }

    Loader {
        anchors.fill: parent
        active: SettingsData.screenCornersEnabled
        sourceComponent: ScreenCornerShape {}
    }

    Component.onCompleted: {
        forceActiveFocus();
        focusPasswordTimer.restart();
    }

    onVisibleChanged: {
        if (visible && isLocked && !videoScreensaver.active) {
            forceActiveFocus();
            focusPasswordTimer.restart();
        }
    }

    onIsLockedChanged: {
        if (isLocked) {
            forceActiveFocus();
            lockContent.resetLockState();
            if (SettingsData.lockScreenVideoEnabled) {
                videoScreensaver.start();
            } else {
                Qt.callLater(() => lockContent.focusPasswordField());
                focusPasswordTimer.restart();
            }
            return;
        }
        lockContent.unlocking = false;
    }
}
