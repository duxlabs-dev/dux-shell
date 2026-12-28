pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import qs.DCommon.Session
import qs.Services

Scope {
    id: root

    readonly property var log: Log.scoped("Lock")

    property string sharedPasswordBuffer: ""
    property bool inputRevealed: false
    property bool shouldLock: false

    onSharedPasswordBufferChanged: {
        if (!powerOffFadeTimer.running)
            return;
        cancelPowerOffFade();
    }

    onShouldLockChanged: {
        sharedPasswordBuffer = "";
        inputRevealed = false;
        IdleService.isShellLocked = shouldLock;
        if (shouldLock) {
            if (capturing)
                abandonCapture();
            return;
        }
        clearLockedHint();
        dropEntrance();
        if (!releasing)
            return;
        releaseDeadline.stop();
        releasing = false;
        dropCurtains();
    }

    property bool lockInitiatedLocally: false
    property bool pendingLock: false
    readonly property int maxLockRetries: 3
    property int lockRetryAttempts: 0
    property bool lockRetryPending: false
    property bool lockConfirmed: false
    property bool lockedHintSet: false
    property bool lockPowerOffArmed: false
    property bool customLockerSpawned: false
    readonly property bool powerOffOnLock: SettingsData.lockScreenPowerOffMonitorsOnLock || IdleService.lockPowerOffRequested
    property real powerOffFadeTarget: 0
    property bool powerOffFadeInstant: false

    property bool releasing: false
    property var curtainFrames: []
    property int curtainsExpected: 0
    property int curtainsPresented: 0
    property bool curtainLifted: false
    property bool curtainTooSlow: false
    readonly property bool curtainUsable: SettingsData.lockScreenAnimations && sessionLock.secure && !curtainTooSlow && !Theme.reduceMotion && !IdleService.monitorsOff && CompositorService.supportsUnlockCurtain

    property bool capturing: false
    property var entranceFrames: ({})
    readonly property bool entranceShowing: Object.keys(entranceFrames).length > 0
    property bool entranceTooSlow: false
    readonly property bool entranceUsable: SettingsData.lockScreenAnimations && !entranceTooSlow && !Theme.reduceMotion && !IdleService.monitorsOff && CompositorService.supportsLockEntrance

    function abandonCapture() {
        captureDeadline.stop();
        capturing = false;
        entranceFrames = ({});
    }

    function entranceFrameCaptured(screenName, grab) {
        if (!capturing)
            return;
        entranceFrames = Object.assign({}, entranceFrames, {
            [screenName]: grab
        });
        if (Object.keys(entranceFrames).length < Quickshell.screens.length)
            return;
        captureDeadline.stop();
        capturing = false;
        lock();
        if (!shouldLock)
            entranceFrames = ({});
    }

    function dropEntranceFrame(screenName) {
        const frames = Object.assign({}, entranceFrames);
        delete frames[screenName];
        entranceFrames = frames;
    }

    function dropEntrance() {
        entranceLifetime.stop();
        entranceFrames = ({});
    }

    function dropCurtains() {
        curtainLifetime.stop();
        curtainFrames = [];
        curtainsExpected = 0;
        curtainsPresented = 0;
        curtainLifted = false;
    }

    function grabCurtainFrame(item, screen, fill, size) {
        if (item.grabToImage(grab => curtainFrameGrabbed(screen, fill, grab), size))
            curtainsExpected++;
    }

    function curtainFrameGrabbed(screen, fill, grab) {
        if (!releasing)
            return;
        curtainFrames = curtainFrames.concat([
            {
                screen: screen,
                fill: fill,
                grab: grab,
                source: grab.url
            }
        ]);
    }

    function curtainPresented() {
        curtainsPresented++;
        if (!releasing || curtainsPresented < curtainsExpected)
            return;
        release();
    }

    function release() {
        const curtained = releasing && curtainsExpected > 0 && curtainsPresented >= curtainsExpected;
        releaseDeadline.stop();
        releasing = false;
        if (curtained) {
            curtainLifted = true;
            curtainLifetime.restart();
        } else {
            dropCurtains();
        }
        lockInitiatedLocally = false;
        notifyLoginctl(false);
        shouldLock = false;
    }

    function cancelRelease() {
        log.info("Lock requested during unlock, staying locked");
        releaseDeadline.stop();
        releasing = false;
        dropCurtains();
        sharedPasswordBuffer = "";
        sharedPam.resetAuthFlows();
    }

    function beginPowerOff() {
        if (!SettingsData.fadeToDpmsEnabled || SettingsData.fadeToDpmsGracePeriod <= 0) {
            applyMonitorsOff();
            return;
        }
        powerOffFadeInstant = false;
        powerOffFadeTarget = 1;
        powerOffFadeTimer.restart();
    }

    function applyMonitorsOff() {
        IdleService.monitorsOff = true;
        CompositorService.powerOffMonitors();
        dpmsReapplyTimer.start();
    }

    function resetPowerOffFade() {
        powerOffFadeTimer.stop();
        powerOffFadeInstant = true;
        powerOffFadeTarget = 0;
    }

    function cancelPowerOffFade() {
        resetPowerOffFade();
        IdleService.lockPowerOffRequested = false;
    }

    // Avoid startup lock when using dms-greeter (#2952)
    function freshGreeterLogin() {
        const authTime = Number(Quickshell.env("DMS_GREETER_AUTH_TIME") || 0);
        if (!authTime)
            return false;
        return (Date.now() / 1000 - authTime) < 120;
    }

    Component.onCompleted: {
        IdleService.lockComponent = this;
        IdleService.isSessionLockSecure = sessionLock.secure;
        if (SettingsData.lockAtStartup && !freshGreeterLogin()) {
            lock();
            return;
        }
        // A shell restarted into a locked session: after a logind Unlock
        // ignored for a lock it started, only lockedHint still says locked,
        // and the state can arrive before this module's Connections exist.
        if (SessionService.locked || SessionService.lockedHint)
            followLoginctlLock();
    }

    function clearLockedHint() {
        if (!lockedHintSet)
            return;
        lockedHintSet = false;
        notifyLockedHint(false);
    }

    function notifyLockedHint(locked: bool) {
        if (!SettingsData.loginctlLockIntegration || !DMSService.isConnected)
            return;
        DMSService.setLockedHint(locked, () => {});
    }

    function notifyLoginctl(lockAction: bool) {
        if (!SettingsData.loginctlLockIntegration || !DMSService.isConnected)
            return;
        if (lockAction)
            DMSService.lockSession(() => {});
        else
            DMSService.unlockSession(() => {});
    }

    function notifyLockRefused() {
        if (!SettingsData.loginctlLockIntegration || !DMSService.isConnected)
            return;
        DMSService.lockRefused(() => {});
    }

    function spawnCustomLocker() {
        log.info("Handing the lock to the custom lock command instead of the session lock");
        IdleService.lockPowerOffRequested = false;
        Quickshell.execDetached(["sh", "-c", SettingsData.customPowerActionLock]);
        // The custom locker manages its own surface; DMS never engages
        // WlSessionLock here, so isShellLocked stays false and the fade
        // overlay would never be dismissed. Hand off by dismissing it now.
        IdleService.dismissFadeToLock();
        customLockerSpawned = true;
    }

    function handleLoginctlCustomLock(): bool {
        if (!(SettingsData.customPowerActionLock?.length > 0))
            return false;
        if (!customLockerSpawned)
            spawnCustomLocker();
        return true;
    }

    function followLoginctlLock() {
        if (releasing) {
            cancelRelease();
            return;
        }
        if (shouldLock || pendingLock)
            return;
        if (handleLoginctlCustomLock())
            return;
        if (!SessionService.active && SessionService.loginctlAvailable && SettingsData.loginctlLockIntegration) {
            pendingLock = true;
            lockInitiatedLocally = false;
            return;
        }
        lockInitiatedLocally = false;
        lockPowerOffArmed = powerOffOnLock;
        shouldLock = true;
    }

    function resetLockRetry() {
        lockRetryAttempts = 0;
        lockRetryPending = false;
        lockRetryTimer.stop();
    }

    function handleLockLost() {
        if (lockRetryAttempts >= maxLockRetries) {
            log.error("Compositor refused session lock", maxLockRetries, "times - resetting lock state");
            forceReset();
            return;
        }
        lockRetryAttempts++;
        lockRetryPending = true;
        lockRetryTimer.restart();
        log.warn("Session lock lost while lock requested - retry", lockRetryAttempts, "/", maxLockRetries);
    }

    function lock() {
        if (capturing)
            abandonCapture();
        if (SettingsData.customPowerActionLock?.length > 0) {
            spawnCustomLocker();
            return;
        }
        if (releasing) {
            cancelRelease();
            return;
        }
        if (shouldLock || pendingLock)
            return;

        resetLockRetry();
        lockInitiatedLocally = true;
        lockPowerOffArmed = powerOffOnLock;

        if (!SessionService.active && SessionService.loginctlAvailable && SettingsData.loginctlLockIntegration) {
            pendingLock = true;
            notifyLoginctl(true);
            return;
        }

        shouldLock = true;
        notifyLoginctl(true);
    }

    function lockAndOutputsOff() {
        IdleService.lockPowerOffRequested = true;
        if (sessionLock.secure) {
            beginPowerOff();
            return;
        }
        lockPowerOffArmed = true;
        lock();
    }

    function unlock() {
        if (!shouldLock || releasing)
            return;
        resetLockRetry();
        dropCurtains();
        if (!curtainUsable) {
            release();
            return;
        }
        releaseDeadline.restart();
        releasing = true;
    }

    function forceReset() {
        if (!sessionLock.secure)
            notifyLockRefused();
        lockInitiatedLocally = false;
        pendingLock = false;
        shouldLock = false;
        customLockerSpawned = false;
        resetLockRetry();
        resetPowerOffFade();
        IdleService.lockPowerOffRequested = false;
    }

    function activate() {
        if (capturing)
            return;
        if (!entranceUsable || shouldLock || pendingLock || releasing || SettingsData.customPowerActionLock?.length > 0) {
            lock();
            return;
        }
        capturing = true;
        captureDeadline.restart();
    }

    Connections {
        target: SessionService

        function onSessionLocked() {
            root.followLoginctlLock();
        }

        function onSessionUnlocked() {
            customLockerSpawned = false;
            if (AdminPolicy.disableLogindUnlock)
                return;
            if (pendingLock) {
                pendingLock = false;
                lockInitiatedLocally = false;
                return;
            }
            if (!shouldLock || lockInitiatedLocally)
                return;
            shouldLock = false;
        }

        function onSessionResumed() {
            if (!shouldLock || sessionLock.locked)
                return;
            resumeRelockTimer.restart();
        }

        function onLockEditorRequested() {
            if (shouldLock)
                return;
            demoWindow.showDemo();
        }

        function onGreeterEditorRequested() {
            if (shouldLock)
                return;
            demoWindow.showDemo(true);
        }

        function onLoginctlStateChanged() {
            if (!SessionService.active || !pendingLock)
                return;
            pendingLock = false;
            lockInitiatedLocally = true;
            lockPowerOffArmed = powerOffOnLock;
            shouldLock = true;
        }
    }

    Connections {
        target: IdleService

        function onLockRequested() {
            lock();
        }

        function onInteractiveLockRequested() {
            activate();
        }

        function onMonitorsOffChanged() {
            if (IdleService.monitorsOff)
                return;
            root.resetPowerOffFade();
            if (shouldLock && !sessionLock.locked && !lockRetryPending)
                handleLockLost();
        }
    }

    Pam {
        id: sharedPam
        // Starting the fingerprint session forks the shell, which would freeze the entrance mid-fade.
        lockSecured: root.shouldLock && sessionLock.secure && !root.entranceShowing
        buffer: root.sharedPasswordBuffer
        onUnlockRequested: root.unlock()
    }

    WlSessionLock {
        id: sessionLock

        locked: shouldLock && !lockRetryPending

        WlSessionLockSurface {
            id: lockSurface

            property string currentScreenName: screen?.name ?? ""
            property bool isActiveScreen: {
                if (Quickshell.screens.length <= 1)
                    return true;
                const screens = SettingsData.getFilteredScreens("lockScreen");
                return screens.length === 0 || screens.includes(screen);
            }

            readonly property bool releasing: root.releasing

            onReleasingChanged: {
                if (releasing)
                    root.grabCurtainFrame(scene, screen, isActiveScreen ? "transparent" : color, Qt.size(width, height));
            }

            readonly property bool showBlurredInactive: {
                if (isActiveScreen || !SettingsData.lockScreenBlurInactiveBackground)
                    return false;
                if (SettingsData.lockScreenWallpaperPath !== "")
                    return true;
                const wallpaper = SessionData.getMonitorWallpaperImage(currentScreenName);
                return !!wallpaper && !wallpaper.startsWith("#");
            }

            // The compositor's locked background, red on niri, shows through any pixel left transparent.
            color: isActiveScreen ? Theme.screenOffColor : Theme.withAlpha(SettingsData.lockScreenInactiveColor, 1)

            Item {
                id: scene
                anchors.fill: parent

                Loader {
                    anchors.fill: parent
                    active: lockSurface.showBlurredInactive
                    asynchronous: false
                    sourceComponent: LockScreenBackground {
                        screenName: lockSurface.currentScreenName
                    }
                }

                LockSurface {
                    anchors.fill: parent
                    visible: lockSurface.isActiveScreen
                    lock: sessionLock
                    pam: sharedPam
                    sharedPasswordBuffer: root.sharedPasswordBuffer
                    inputRevealed: root.inputRevealed
                    onInputRevealRequested: revealed => root.inputRevealed = revealed
                    screenName: lockSurface.currentScreenName
                    isLocked: shouldLock
                    onUnlockRequested: root.unlock()
                    onPasswordChanged: newPassword => {
                        root.sharedPasswordBuffer = newPassword;
                    }
                }

                Rectangle {
                    anchors.fill: parent
                    color: "black"
                    opacity: root.powerOffFadeTarget
                    visible: opacity > 0 || powerOffFadeTimer.running

                    Behavior on opacity {
                        enabled: !root.powerOffFadeInstant
                        NumberAnimation {
                            duration: SettingsData.fadeToDpmsGracePeriod * 1000
                            easing.type: Easing.OutCubic
                        }
                    }

                    MouseArea {
                        property real baselineX: -1
                        property real baselineY: -1

                        anchors.fill: parent
                        enabled: powerOffFadeTimer.running
                        hoverEnabled: enabled
                        onEnabledChanged: {
                            baselineX = -1;
                            baselineY = -1;
                        }
                        onPressed: root.cancelPowerOffFade()
                        onWheel: root.cancelPowerOffFade()
                        onPositionChanged: mouse => {
                            if (baselineX < 0) {
                                baselineX = mouse.x;
                                baselineY = mouse.y;
                                return;
                            }
                            if (Math.abs(mouse.x - baselineX) < 5 && Math.abs(mouse.y - baselineY) < 5)
                                return;
                            root.cancelPowerOffFade();
                        }
                    }
                }
            }

            LockEntrance {
                anchors.fill: parent
                picture: root.entranceFrames[lockSurface.currentScreenName]?.url ?? ""
                onFinished: root.dropEntranceFrame(lockSurface.currentScreenName)
            }
        }
    }

    Variants {
        model: root.capturing ? Quickshell.screens : []

        LockCapture {
            id: capture

            required property var modelData

            screen: modelData
            onCaptured: grab => root.entranceFrameCaptured(capture.modelData.name, grab)
        }
    }

    Connections {
        target: sessionLock

        function onSecureChanged() {
            IdleService.isSessionLockSecure = sessionLock.secure;
            if (!sessionLock.secure) {
                if (!shouldLock)
                    clearLockedHint();
                return;
            }
            notifyLockedHint(true);
            lockedHintSet = true;
            lockConfirmed = true;
            SessionService.onSessionLockSecured();
            entranceLifetime.restart();
            IdleService.dismissFadeToLock();
            lockRetryAttempts = 0;
            pendingLock = false;
            if (lockPowerOffArmed && powerOffOnLock)
                beginPowerOff();
            lockPowerOffArmed = false;
        }

        function onLockedChanged() {
            if (sessionLock.locked)
                return;
            const refused = !lockConfirmed;
            lockConfirmed = false;
            if (shouldLock && refused) {
                handleLockLost();
                return;
            }
            if (shouldLock && IdleService.monitorsOff)
                return;
            resetPowerOffFade();
            if (IdleService.monitorsOff) {
                IdleService.monitorsOff = false;
                CompositorService.powerOnMonitors();
            }
            IdleService.lockPowerOffRequested = false;
            if (shouldLock && !lockRetryPending)
                handleLockLost();
        }
    }

    Variants {
        model: root.curtainFrames

        LockCurtain {
            required property var modelData

            screen: modelData.screen
            frameSource: modelData.source
            fill: modelData.fill
            lifted: root.curtainLifted
            onPresentedChanged: {
                if (presented)
                    root.curtainPresented();
            }
        }
    }

    LockScreenDemo {
        id: demoWindow
    }

    IpcHandler {
        target: "lock"

        function lock() {
            root.activate();
        }

        function lockAndOutputsOff() {
            root.lockAndOutputsOff();
        }

        function unlock() {
            if (AdminPolicy.disableLockIpcUnlock)
                return;
            root.unlock();
        }

        function forceReset() {
            if (AdminPolicy.disableLockIpcUnlock)
                return;
            root.forceReset();
        }

        function demo() {
            if (AdminPolicy.disableLockIpcUnlock)
                return;
            demoWindow.showDemo();
        }

        function isLocked(): bool {
            return sessionLock.secure;
        }

        function status(): string {
            return JSON.stringify({
                shouldLock: root.shouldLock,
                releasing: root.releasing,
                sessionLockLocked: sessionLock.locked,
                sessionLockSecure: sessionLock.secure,
                lockRetryAttempts: root.lockRetryAttempts,
                lockInitiatedLocally: root.lockInitiatedLocally,
                pendingLock: root.pendingLock,
                customLocker: SettingsData.customPowerActionLock?.length > 0,
                customLockerSpawned: root.customLockerSpawned,
                loginctlLocked: SessionService.locked,
                loginctlActive: SessionService.active
            });
        }
    }

    Timer {
        id: powerOffFadeTimer
        interval: SettingsData.fadeToDpmsGracePeriod * 1000
        repeat: false
        onTriggered: root.applyMonitorsOff()
    }

    IdleMonitor {
        timeout: 1
        respectInhibitors: false
        enabled: powerOffFadeTimer.running
        onIsIdleChanged: {
            if (isIdle)
                return;
            if (!powerOffFadeTimer.running)
                return;
            root.cancelPowerOffFade();
        }
    }

    Timer {
        id: captureDeadline
        interval: Timing.settle
        onTriggered: {
            root.log.info("Lock entrance capture missed its deadline, locking without it from now on");
            root.entranceTooSlow = true;
            root.lock();
        }
    }

    Timer {
        id: releaseDeadline
        interval: Timing.settle
        onTriggered: {
            root.log.info("Unlock curtain missed its deadline, unlocking without it from now on");
            root.curtainTooSlow = true;
            root.release();
        }
    }

    Timer {
        id: curtainLifetime
        interval: Theme.expressiveDurations.expressiveFastEffects + Timing.settle
        onTriggered: root.dropCurtains()
    }

    // The fade is paced by presented frames, so a surface that stops presenting would keep the desktop picture.
    Timer {
        id: entranceLifetime
        interval: Theme.expressiveDurations.expressiveFastEffects + Timing.settle
        onTriggered: root.dropEntrance()
    }

    Timer {
        id: lockRetryTimer
        interval: Timing.settleSlow
        repeat: false
        onTriggered: root.lockRetryPending = false
    }

    Timer {
        id: resumeRelockTimer
        interval: Timing.settleSlow
        repeat: false
        onTriggered: {
            if (!root.shouldLock || sessionLock.locked || root.lockRetryPending)
                return;
            if (IdleService.monitorsOff || root.lockPowerOffArmed || IdleService.lockPowerOffRequested)
                return;
            root.log.warn("Session lock dead after resume - re-locking");
            root.resetLockRetry();
            root.lockRetryPending = true;
            root.lockRetryPending = false;
        }
    }

    Timer {
        id: dpmsReapplyTimer
        interval: Timing.settleShort
        repeat: false
        onTriggered: IdleService.reapplyDpmsIfNeeded()
    }
}
