pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Wayland
import qs.Common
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

    signal passwordChanged(string newPassword)
    signal unlockRequested

    property point lastPointerPos: Qt.point(NaN, NaN)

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

    Component.onCompleted: forceActiveFocus()

    onIsLockedChanged: {
        if (isLocked) {
            forceActiveFocus();
            lockContent.resetLockState();
            if (SettingsData.lockScreenVideoEnabled) {
                videoScreensaver.start();
            }
            return;
        }
        lockContent.unlocking = false;
    }
}
