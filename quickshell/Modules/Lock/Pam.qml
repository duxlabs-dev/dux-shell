pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import qs.Common
import qs.Services
import "../../Common/PamStack.js" as PamStack
import "../../Common/LockActivity.js" as LockActivity

Scope {
    id: root

    readonly property var log: Log.scoped("Pam")

    property bool lockSecured: false
    property bool unlockInProgress: false

    readonly property alias passwd: passwd
    readonly property alias fprint: fprint
    readonly property alias face: face
    readonly property alias u2f: u2f
    property string lockMessage
    property string state
    property string fprintState
    property string u2fState
    property bool u2fPending: false
    property string u2fPendingMode
    property string buffer

    // the prompt pam asked for, e.g. "PIN: "
    property string authPromptText: ""
    property bool responseSubmitted: false
    property bool awaitingUserInput: false
    // false until a prompt is answered this attempt; until then the stall guard covers the scan phase
    property bool authAnswered: false
    property double lockSecuredAt: 0
    property double lastActivityAt: 0
    property int activityAttempts: 0
    readonly property bool authBusy: passwd.active && !root.awaitingUserInput
    readonly property bool inputBusy: authBusy && (root.authAnswered || root.responseSubmitted)
    property var attemptInfoMessages: []
    property bool lockoutAnnouncedThisAttempt: false

    signal flashMsg
    signal unlockRequested

    function resetAuthFlows(): void {
        passwd.abort();
        fprint.stop();
        fprint.stopAvailabilityRetry();
        face.stop();
        u2f.abort();
        u2fErrorRetry.running = false;
        u2fPendingTimeout.running = false;
        passwdActiveTimeout.running = false;
        unlockRequestTimeout.running = false;
        root.u2fPending = false;
        root.u2fPendingMode = "";
        root.u2fState = "";
        root.unlockInProgress = false;
        root.authAnswered = false;
    }

    function recoverFromAuthStall(newState: string): void {
        resetAuthFlows();
        root.state = newState;
        flashMsg();
        stateReset.restart();
        fprint.checkAvail();
        u2f.checkAvail();
    }

    // start() runs every auth module before the first prompt (howdy, fprintd), so only on submit
    function submitPassword(): void {
        root.responseSubmitted = true;
        if (!passwd.active) {
            root.authAnswered = false;
            passwd.start();
            return;
        }
        if (passwd.responseRequired) {
            root.responseSubmitted = false;
            root.awaitingUserInput = false;
            root.authAnswered = true;
            passwdActiveTimeout.restart();
            passwd.respond(root.buffer);
        } else {
            // kept and sent when the prompt arrives; a stack that never asks still times out
            passwdActiveTimeout.restart();
        }
    }

    function completeUnlock(): void {
        if (!root.unlockInProgress) {
            root.unlockInProgress = true;
            passwd.abort();
            fprint.stop();
            face.stop();
            u2f.abort();
            u2fErrorRetry.running = false;
            u2fPendingTimeout.running = false;
            root.u2fPending = false;
            root.u2fPendingMode = "";
            root.u2fState = "";
            unlockRequestTimeout.restart();
            unlockRequested();
        }
    }

    function proceedAfterPrimaryAuth(): void {
        if (!root.u2fSuppressedByPrimaryPam && SettingsData.enableU2f && SettingsData.u2fMode === "and" && u2f.available) {
            u2f.startForSecondFactor();
        } else {
            if (AdminPolicy.disableCustomLockPam && SettingsData.enableU2f && SettingsData.u2fMode === "and" && !u2fConfigWatcher.loaded)
                log.warn("/etc/pam.d/dankshell-u2f is missing, unlocking without the security key");
            completeUnlock();
        }
    }

    function cancelU2fPending(): void {
        if (!root.u2fPending)
            return;
        u2f.abort();
        u2fErrorRetry.running = false;
        u2fPendingTimeout.running = false;
        root.u2fPending = false;
        root.u2fPendingMode = "";
        root.u2fState = "";
        fprint.checkAvail();
    }

    readonly property bool customPamActive: SettingsData.lockPamPath !== "" && customPamWatcher.loaded
    readonly property bool fprintSuppressedByPrimaryPam: !AdminPolicy.disableCustomLockPam && (SettingsData.lockPamExternallyManaged || (customPamActive && SettingsData.lockPamInlineFprint))
    readonly property bool u2fSuppressedByPrimaryPam: !AdminPolicy.disableCustomLockPam && (SettingsData.lockPamExternallyManaged || (customPamActive && SettingsData.lockPamInlineU2f))
    readonly property bool customU2fPamActive: SettingsData.lockU2fPamPath !== "" && customU2fPamWatcher.loaded
    // custom stacks live outside /etc/pam.d; libpam still resolves includes
    // from the standard search dirs, so search the custom dir first, then base dirs
    readonly property var pamIncludeDirs: {
        const dirs = [];
        if (!AdminPolicy.disableCustomLockPam && root.customPamActive && passwd.configDirectory)
            dirs.push(passwd.configDirectory);
        for (const dir of ["/etc/pam.d", "/usr/lib/pam.d", "/usr/share/pam.d", "/usr/local/etc/pam.d"]) {
            if (!dirs.includes(dir))
                dirs.push(dir);
        }
        return dirs;
    }
    readonly property string primaryPamText: {
        if (AdminPolicy.disableCustomLockPam)
            return dankshellConfigWatcher.loaded ? dankshellConfigWatcher.text() : (loginPamWatcher.loaded ? loginPamWatcher.text() : "");
        if (root.customPamActive)
            return customPamWatcher.loaded ? customPamWatcher.text() : "";
        if (SettingsData.lockPamExternallyManaged)
            return loginPamWatcher.loaded ? loginPamWatcher.text() : "";
        if (dankshellConfigWatcher.loaded)
            return dankshellConfigWatcher.text();
        if (userPamWatcher.loaded)
            return userPamWatcher.text();
        return "";
    }
    readonly property bool faceAuthDetected: {
        const includedPamStacks = [
            ["system-auth", systemAuthPamWatcher.loaded ? systemAuthPamWatcher.text() : ""],
            ["common-auth", commonAuthPamWatcher.loaded ? commonAuthPamWatcher.text() : ""],
            ["password-auth", passwordAuthPamWatcher.loaded ? passwordAuthPamWatcher.text() : ""],
            ["system-login", systemLoginPamWatcher.loaded ? systemLoginPamWatcher.text() : ""],
            ["system-local-login", systemLocalLoginPamWatcher.loaded ? systemLocalLoginPamWatcher.text() : ""],
            ["common-auth-pc", commonAuthPcPamWatcher.loaded ? commonAuthPcPamWatcher.text() : ""],
            ["login", loginPamWatcher.loaded ? loginPamWatcher.text() : ""],
        ];
        return PamStack.faceModuleDetected(root.primaryPamText, includedPamStacks);
    }
    // dedicated face service only runs when the provider is not already in the primary stack (would scan twice)
    readonly property bool faceServiceAvailable: dankshellFaceWatcher.loaded && !root.faceAuthDetected && (AdminPolicy.disableCustomLockPam || (!SettingsData.lockPamExternallyManaged && !root.customPamActive))

    component PamIncludeFile: FileView {
        id: includeFile

        required property string service
        property int dirIndex: 0
        readonly property var searchDirs: root.pamIncludeDirs

        path: dirIndex < searchDirs.length ? searchDirs[dirIndex] + "/" + service : ""
        printErrors: false

        onLoadFailed: {
            if (dirIndex < searchDirs.length - 1)
                dirIndex++;
        }

        onSearchDirsChanged: refresh()

        function refresh(): void {
            dirIndex = 0;
            reload();
        }
    }

    FileView {
        id: customPamWatcher

        path: SettingsData.lockPamPath !== "" ? SettingsData.lockPamPath : ""
        printErrors: false
    }

    FileView {
        id: dankshellConfigWatcher

        path: "/etc/pam.d/dankshell"
        printErrors: false
    }

    FileView {
        id: u2fConfigWatcher

        path: "/etc/pam.d/dankshell-u2f"
        watchChanges: true
        printErrors: false
    }

    FileView {
        id: fprintConfigWatcher

        path: AdminPolicy.disableCustomLockPam ? "/etc/pam.d/dankshell-fprint" : ""
        printErrors: false
    }

    FileView {
        id: customU2fPamWatcher

        path: SettingsData.lockU2fPamPath !== "" ? SettingsData.lockU2fPamPath : ""
        printErrors: false
    }

    // Fallback stack written by `dms auth resolve-lock` when no managed
    // /etc/pam.d/dankshell exists. See #2789.
    readonly property string userPamDir: Paths.strip(Paths.state) + "/pam"

    FileView {
        id: userPamWatcher

        path: root.userPamDir + "/dankshell"
        printErrors: false
    }

    PamIncludeFile {
        id: loginPamWatcher

        service: "login"
    }

    PamIncludeFile {
        id: systemAuthPamWatcher

        service: "system-auth"
    }

    PamIncludeFile {
        id: commonAuthPamWatcher

        service: "common-auth"
    }

    PamIncludeFile {
        id: passwordAuthPamWatcher

        service: "password-auth"
    }

    PamIncludeFile {
        id: systemLoginPamWatcher

        service: "system-login"
    }

    PamIncludeFile {
        id: systemLocalLoginPamWatcher

        service: "system-local-login"
    }

    PamIncludeFile {
        id: commonAuthPcPamWatcher

        service: "common-auth-pc"
    }

    FileView {
        id: dankshellFaceWatcher

        path: "/etc/pam.d/dankshell-face"
        printErrors: false
    }

    Process {
        id: resolveUserPam

        command: ["dms", "auth", "resolve-lock", "--quiet"]
        running: false
        onExited: exitCode => {
            if (exitCode === 0)
                userPamWatcher.reload();
        }
    }

    function ensureUserPamConfig(): void {
        if (AdminPolicy.disableCustomLockPam || SettingsData.lockPamExternallyManaged || resolveUserPam.running)
            return;
        resolveUserPam.running = true;
    }

    Component.onCompleted: ensureUserPamConfig()

    PamContext {
        id: passwd

        config: {
            if (AdminPolicy.disableCustomLockPam)
                return dankshellConfigWatcher.loaded ? "dankshell" : "login";
            if (root.customPamActive)
                return SettingsData.lockPamPath.slice(SettingsData.lockPamPath.lastIndexOf("/") + 1);
            if (SettingsData.lockPamExternallyManaged)
                return "login";
            if (dankshellConfigWatcher.loaded)
                return "dankshell";
            if (userPamWatcher.loaded)
                return "dankshell";
            return "login";
        }
        configDirectory: {
            if (AdminPolicy.disableCustomLockPam)
                return "/etc/pam.d";
            if (root.customPamActive) {
                const idx = SettingsData.lockPamPath.lastIndexOf("/");
                return idx > 0 ? SettingsData.lockPamPath.slice(0, idx) : "/";
            }
            if (SettingsData.lockPamExternallyManaged)
                return "/etc/pam.d";
            if (dankshellConfigWatcher.loaded)
                return "/etc/pam.d";
            if (userPamWatcher.loaded)
                return root.userPamDir;
            return Quickshell.shellDir + "/assets/pam";
        }

        onMessageChanged: {
            // collected by position, not text, so it works in any locale
            if (message.length > 0 && !responseRequired) {
                root.attemptInfoMessages = root.attemptInfoMessages.concat([message]);
                // module progress during the scan phase re-arms the stall guard
                if (passwd.active && root.responseSubmitted && !root.authAnswered)
                    passwdActiveTimeout.restart();
            }
        }

        // not responseRequiredChanged: that only fires on change, so two prompts in
        // a row leave the second unhandled
        onPamMessage: {
            if (!responseRequired)
                return;

            root.authPromptText = (message || "").replace(/:\s*$/, "").trim();

            const notice = root.attemptInfoMessages.filter(m => m !== message);
            if (notice.length > 0) {
                root.lockMessage = notice.join("\n");
                root.lockoutAnnouncedThisAttempt = true;
            }
            root.attemptInfoMessages = [];

            // each prompt needs its own submission, or the second gets the first answer
            if (root.responseSubmitted) {
                root.responseSubmitted = false;
                root.awaitingUserInput = false;
                root.authAnswered = true;
                passwdActiveTimeout.restart();
                respond(root.buffer);
            } else {
                root.awaitingUserInput = true;
                passwdActiveTimeout.running = false;
            }
        }

        onCompleted: res => {
            // requisite preauth can lock without ever prompting; surface it here too
            if (!root.lockoutAnnouncedThisAttempt) {
                if (root.attemptInfoMessages.length > 0) {
                    root.lockMessage = root.attemptInfoMessages.join("\n");
                    root.lockoutAnnouncedThisAttempt = true;
                } else {
                    root.lockMessage = "";
                }
                root.attemptInfoMessages = [];
            }

            if (res === PamResult.Success) {
                if (!root.unlockInProgress) {
                    fprint.stop();
                    face.stop();
                    root.proceedAfterPrimaryAuth();
                }
                return;
            }

            unlockRequestTimeout.running = false;
            root.unlockInProgress = false;
            root.u2fPending = false;
            root.u2fPendingMode = "";
            root.u2fState = "";
            u2fPendingTimeout.running = false;
            u2f.abort();

            if (res === PamResult.Error)
                root.state = "error";
            else if (res === PamResult.MaxTries)
                root.state = "max";
            else if (res === PamResult.Failed)
                root.state = "fail";

            root.responseSubmitted = false;
            root.flashMsg();
            stateReset.restart();
        }
    }

    Connections {
        target: passwd

        function onActiveChanged() {
            root.authPromptText = "";
            root.awaitingUserInput = false;
            if (passwd.active) {
                root.attemptInfoMessages = [];
                root.lockoutAnnouncedThisAttempt = false;
                if (root.responseSubmitted)
                    passwdActiveTimeout.restart();
                else
                    passwdActiveTimeout.running = false;
            } else {
                passwdActiveTimeout.running = false;
            }
        }
    }

    PamContext {
        id: fprint

        readonly property bool available: SettingsData.lockFingerprintReady && (!AdminPolicy.disableCustomLockPam || fprintConfigWatcher.loaded)
        property int tries: 0
        property int errorTries: 0
        property double attemptStartedAt: 0
        property bool completedDuringStart: false
        property bool readerRechecked: false
        property int availabilityRetries: 0
        property double lastWakeAt: 0
        readonly property int maxErrorTries: 200
        readonly property int daemonIdleExitMs: 30000
        readonly property int wakeRecheckWindowMs: 5000
        // sessionTimeoutMs mirrors `timeout=` in assets/pam/fprint; under the
        // policy, /etc/pam.d/dankshell-fprint must carry the same value
        readonly property int sessionTimeoutMs: 90000
        readonly property int verifyStartSlackMs: 10000
        readonly property bool retrying: errorRetry.running
        readonly property int retryInterval: errorRetry.interval
        readonly property bool fprintWanted: SettingsData.enableFprint && root.lockSecured && !root.fprintSuppressedByPrimaryPam && !root.unlockInProgress && !root.u2fPending && tries < SettingsData.maxFprintTries
        readonly property bool wakePaused: SessionService.preparingForSleep || SessionService.sleepRequested || IdleService.monitorsOff
        readonly property bool allowed: available && fprintWanted && !wakePaused
        readonly property string status: {
            if (!available || !SettingsData.enableFprint || !root.lockSecured || root.fprintSuppressedByPrimaryPam)
                return "disabled";
            if (tries >= SettingsData.maxFprintTries)
                return "max";
            if (!allowed)
                return "paused";
            if (active)
                return "active";
            if (retrying)
                return "retrying";
            return errorTries >= maxErrorTries ? "stopped" : "idle";
        }

        function stop(): void {
            errorRetry.stop();
            attemptStartedAt = 0;
            abort();
        }

        // pam_fprintd reports an expired timeout as PAM_AUTHINFO_UNAVAIL, the same
        // result a device fault gives, and its "Verification timed out" message is
        // translated, so age is the signal we can rely on. Its timeout runs from the
        // verify rather than from the claim, which is why the age is measured from
        // the message announcing the verify: a slow claim then cannot make a fault
        // look old enough, and a session that never reached a verify never qualifies.
        // That message lands after pam_fprintd has already armed its deadline, so the
        // age read here runs short of the real timeout and the slack makes it up. The
        // bias is deliberate: a timeout misread as a fault parks the reader behind the
        // backoff, while a fault misread as a timeout costs one extra retry.
        function attemptSettled(): bool {
            return attemptStartedAt > 0 && Date.now() - attemptStartedAt >= sessionTimeoutMs - verifyStartSlackMs;
        }

        function checkAvail(): void {
            if (!allowed) {
                stop();
                return;
            }
            if (!active && !retrying)
                startAttempt();
        }

        function startAttempt(): void {
            if (!allowed || errorTries >= maxErrorTries) {
                stop();
                return;
            }
            if (active)
                return;
            errorRetry.stop();
            if (root.fprintState === "error")
                root.fprintState = "";
            attemptStartedAt = 0;
            completedDuringStart = false;
            if (start())
                return;
            if (!completedDuringStart)
                scheduleErrorRetry();
        }

        function scheduleErrorRetry(): void {
            stop();
            if (!allowed)
                return;
            errorTries++;
            root.fprintState = "error";
            if (errorTries === 1)
                root.flashMsg();
            fprintStateReset.restart();
            if (errorTries < maxErrorTries)
                errorRetry.restart();
        }

        function stopAvailabilityRetry(): void {
            availabilityRetry.stop();
            availabilityRetries = 0;
        }

        function availabilityRetryDelay(attempt: int, requireWakeWindow: bool): int {
            return LockActivity.fprintAvailabilityRetryDelay({
                fprintWanted: fprintWanted,
                wakePaused: wakePaused,
                lockFingerprintReady: SettingsData.lockFingerprintReady,
                customPamDisabled: AdminPolicy.disableCustomLockPam,
                fprintConfigLoaded: fprintConfigWatcher.loaded,
                requireWakeWindow: requireWakeWindow,
                now: Date.now(),
                lastWakeAt: lastWakeAt,
                wakeRecheckWindowMs: wakeRecheckWindowMs,
                attempt: attempt,
                schedule: Timing.resumeRecoverySchedule
            });
        }

        function startAvailabilityRetry(requireWakeWindow: bool): void {
            if (availabilityRetry.running)
                return;
            const delay = availabilityRetryDelay(0, requireWakeWindow);
            if (delay <= 0)
                return;
            availabilityRetries = 0;
            availabilityRetry.interval = delay;
            availabilityRetry.restart();
        }

        function recheckAvailability(retryAfterWake: bool): void {
            if (!fprintWanted || wakePaused || SettingsData.lockFingerprintReady)
                return;
            if (AdminPolicy.disableCustomLockPam && !fprintConfigWatcher.loaded)
                return;
            if (availabilityRetry.running)
                return;
            readerRechecked = false;
            SettingsData.refreshAuthAvailability();
            if (retryAfterWake)
                startAvailabilityRetry(false);
        }

        function recover(): void {
            if (!allowed)
                return;
            errorTries = 0;
            if (!active)
                startAttempt();
        }

        function recoverFromWake(): void {
            if (!fprintWanted || wakePaused)
                return;
            lastWakeAt = Date.now();
            if (!SettingsData.lockFingerprintReady) {
                recheckAvailability(true);
                return;
            }
            recover();
        }

        onWakePausedChanged: {
            if (wakePaused) {
                stopAvailabilityRetry();
                return;
            }
            if (root.lockSecured) {
                lastWakeAt = Date.now();
                recheckAvailability(true);
            }
        }

        onFprintWantedChanged: {
            if (!fprintWanted)
                stopAvailabilityRetry();
        }

        onAllowedChanged: {
            if (!allowed)
                stop();
            else
                Qt.callLater(checkAvail);
        }

        config: AdminPolicy.disableCustomLockPam ? "dankshell-fprint" : "fprint"
        configDirectory: AdminPolicy.disableCustomLockPam ? "/etc/pam.d" : Quickshell.shellDir + "/assets/pam"

        onPamMessage: {
            if (attemptStartedAt === 0)
                attemptStartedAt = Date.now();
        }

        onCompleted: res => {
            completedDuringStart = true;
            if (!allowed)
                return;

            switch (res) {
            case PamResult.Success:
                stop();
                face.stop();
                passwd.abort();
                root.proceedAfterPrimaryAuth();
                return;
            case PamResult.Error:
                if (attemptSettled()) {
                    stop();
                    errorTries = 0;
                    startAttempt();
                    return;
                }
                const beforeAnyPrompt = attemptStartedAt === 0;
                scheduleErrorRetry();
                // Failing before any prompt is what an unplugged reader does, and readiness was probed before it left.
                if (beforeAnyPrompt && !readerRechecked) {
                    readerRechecked = true;
                    SettingsData.refreshAuthAvailability();
                }
                return;
            case PamResult.Failed:
            case PamResult.MaxTries:
                stop();
                tries++;
                errorTries = 0;
                root.fprintState = tries < SettingsData.maxFprintTries ? "fail" : "max";
                root.flashMsg();
                fprintStateReset.restart();
                startAttempt();
                return;
            }
        }
    }

    // concurrent with passwd, like fprint: whichever succeeds first wins; a failed scan never blocks the password prompt
    PamContext {
        id: face

        readonly property bool available: root.faceServiceAvailable
        readonly property bool allowed: available && root.lockSecured && !root.unlockInProgress && !root.u2fPending && !SessionService.preparingForSleep && !SessionService.sleepRequested && !IdleService.monitorsOff

        function startAttempt(): void {
            if (!allowed || active)
                return;
            start();
        }

        function stop(): void {
            abort();
        }

        config: "dankshell-face"
        configDirectory: "/etc/pam.d"

        onAllowedChanged: {
            if (!allowed)
                stop();
        }

        onActiveChanged: {
            if (active)
                faceActiveTimeout.restart();
            else
                faceActiveTimeout.stop();
        }

        onPamMessage: {
            if (responseRequired)
                stop();
        }

        onCompleted: res => {
            if (!allowed)
                return;
            if (res === PamResult.Success) {
                stop();
                fprint.stop();
                passwd.abort();
                root.proceedAfterPrimaryAuth();
            }
        }
    }

    PamContext {
        id: u2f

        property bool available: SettingsData.lockU2fReady && (!AdminPolicy.disableCustomLockPam || u2fConfigWatcher.loaded)

        function checkAvail(): void {
            if (!available || !SettingsData.enableU2f || !root.lockSecured || root.u2fSuppressedByPrimaryPam) {
                abort();
                return;
            }

            if (SettingsData.u2fMode === "or")
                abort();
        }

        function startForSecondFactor(): void {
            if (!available || !SettingsData.enableU2f || root.u2fSuppressedByPrimaryPam) {
                root.completeUnlock();
                return;
            }
            abort();
            root.u2fPending = true;
            root.u2fPendingMode = "and";
            root.u2fState = "";
            u2fPendingTimeout.restart();
            start();
        }

        function startForAlternativeAuth(): void {
            if (!available || !SettingsData.enableU2f || root.u2fSuppressedByPrimaryPam || SettingsData.u2fMode !== "or" || root.unlockInProgress || root.inputBusy || active)
                return;
            if (root.authBusy) {
                passwd.abort();
                root.responseSubmitted = false;
            }
            abort();
            root.u2fPending = true;
            root.u2fPendingMode = "or";
            root.u2fState = "";
            u2fPendingTimeout.restart();
            start();
        }

        config: {
            if (AdminPolicy.disableCustomLockPam)
                return "dankshell-u2f";
            if (root.customU2fPamActive)
                return SettingsData.lockU2fPamPath.slice(SettingsData.lockU2fPamPath.lastIndexOf("/") + 1);
            return u2fConfigWatcher.loaded ? "dankshell-u2f" : "u2f";
        }
        configDirectory: {
            if (AdminPolicy.disableCustomLockPam)
                return "/etc/pam.d";
            if (root.customU2fPamActive) {
                const idx = SettingsData.lockU2fPamPath.lastIndexOf("/");
                return idx > 0 ? SettingsData.lockU2fPamPath.slice(0, idx) : "/";
            }
            return u2fConfigWatcher.loaded ? "/etc/pam.d" : Quickshell.shellDir + "/assets/pam";
        }

        onMessageChanged: {
            if (message.toLowerCase().includes("touch"))
                root.u2fState = "waiting";
        }

        onCompleted: res => {
            if (!available || root.unlockInProgress)
                return;

            if (res === PamResult.Success) {
                root.completeUnlock();
                return;
            }

            if (res === PamResult.Error || res === PamResult.MaxTries || res === PamResult.Failed) {
                abort();

                if (root.u2fPending) {
                    if (root.u2fPendingMode === "or") {
                        root.u2fPending = false;
                        root.u2fPendingMode = "";
                        root.u2fState = root.u2fState === "waiting" ? "" : "insert";
                        u2fPendingTimeout.running = false;
                        fprint.checkAvail();
                        return;
                    }

                    if (root.u2fState === "waiting") {
                        // AND mode: device was found but auth failed → back to password
                        root.u2fPending = false;
                        root.u2fPendingMode = "";
                        root.u2fState = "";
                        fprint.checkAvail();
                    } else {
                        // AND mode: no device found → keep pending, show "Insert...", retry
                        root.u2fState = "insert";
                        u2fErrorRetry.restart();
                    }
                } else {
                    root.u2fState = "insert";
                }
            }
        }
    }

    Timer {
        id: availabilityRetry

        // USB and lid-covered readers can take a moment to re-enumerate after
        // wake or lid-open before fprintd lists them again.
        onTriggered: {
            if (!fprint.fprintWanted || fprint.wakePaused || SettingsData.lockFingerprintReady) {
                fprint.stopAvailabilityRetry();
                return;
            }
            fprint.readerRechecked = false;
            SettingsData.refreshAuthAvailability();
            fprint.availabilityRetries++;
            const delay = fprint.availabilityRetryDelay(fprint.availabilityRetries, false);
            if (delay > 0) {
                interval = delay;
                restart();
            } else {
                fprint.availabilityRetries = 0;
            }
        }
    }

    Timer {
        id: errorRetry

        // A device wedged by a suspend mid-verify only comes back when fprintd
        // restarts, and fprintd only exits after its idle timeout with no client
        // attached, so the second retry outlasts that instead of climbing to it.
        interval: {
            if (fprint.errorTries <= 1)
                return 1500;
            if (fprint.errorTries === 2)
                return fprint.daemonIdleExitMs + 5000;
            return 60000;
        }
        onTriggered: fprint.startAttempt()
    }

    readonly property bool awaitingActivityRetry: fprint.errorTries > 0 && !fprint.retrying && !fprint.active

    function retryFprintOnActivity(): void {
        if (root.awaitingActivityRetry)
            fprint.recover();
    }

    // a passive face scan must not start at lock time (#3775): only return activity after stillness arms it
    function tryActivityAuth(): void {
        if (SessionService.preparingForSleep || SessionService.sleepRequested)
            return;
        const now = Date.now();
        const lastActivityAt = root.lastActivityAt;
        root.lastActivityAt = now;
        if (!LockActivity.activityAllowed({
            now: now,
            lastActivityAt: lastActivityAt,
            lockSecured: root.lockSecured,
            lockSecuredAt: root.lockSecuredAt,
            activityReturnMs: Timing.lockActivityReturnMs,
            activityAttempts: root.activityAttempts,
            maxAttempts: Timing.lockActivityMaxAttempts,
            passwdActive: passwd.active,
            awaitingUserInput: root.awaitingUserInput,
            authAnswered: root.authAnswered,
            buffer: root.buffer,
            faceActive: face.active,
            unlockInProgress: root.unlockInProgress,
            u2fPending: root.u2fPending,
            faceAuthDetected: root.faceAuthDetected,
            faceServiceAvailable: root.faceServiceAvailable
        }))
            return;
        root.activityAttempts++;
        if (root.faceServiceAvailable) {
            face.startAttempt();
            return;
        }
        if (passwd.active)
            passwd.abort();
        root.responseSubmitted = false;
        root.awaitingUserInput = false;
        root.authAnswered = false;
        passwd.start();
        if (passwd.active)
            passwdActiveTimeout.restart();
    }

    Connections {
        target: SessionService

        function onPreparingForSleepChanged() {
            root.stopUnansweredScanForSleep();
        }

        function onSleepRequestedChanged() {
            root.stopUnansweredScanForSleep();
        }

        function onSessionResumed() {
            fprint.recoverFromWake();
            tryActivityAuth();
        }

        function onLidOpened() {
            fprint.recoverFromWake();
            tryActivityAuth();
        }
    }

    function stopUnansweredScanForSleep(): void {
        if (!SessionService.preparingForSleep && !SessionService.sleepRequested)
            return;
        if (passwd.active && !root.responseSubmitted && !root.authAnswered)
            passwd.abort();
    }

    Timer {
        id: u2fErrorRetry

        interval: Timing.settleSlow
        onTriggered: u2f.start()
    }

    Timer {
        id: u2fPendingTimeout

        interval: Timing.timeoutLong
        onTriggered: root.cancelU2fPending()
    }

    Timer {
        id: passwdActiveTimeout

        interval: root.authAnswered ? Timing.pamActiveTimeout : Timing.pamScanTimeout
        onTriggered: {
            if (passwd.active)
                root.recoverFromAuthStall("error");
        }
    }

    Timer {
        id: faceActiveTimeout

        interval: Timing.pamScanTimeout
        onTriggered: face.stop()
    }

    Timer {
        id: unlockRequestTimeout

        interval: Timing.timeout
        onTriggered: {
            if (root.unlockInProgress)
                root.recoverFromAuthStall("error");
        }
    }

    Timer {
        id: stateReset

        interval: Timing.holdLong
        onTriggered: {
            if (root.state !== "max")
                root.state = "";
        }
    }

    Timer {
        id: fprintStateReset

        interval: Timing.holdLong
        onTriggered: {
            if (root.fprintState !== "max")
                root.fprintState = "";
        }
    }

    onLockSecuredChanged: {
        if (!lockSecured) {
            root.resetAuthFlows();
            return;
        }
        root.state = "";
        root.fprintState = "";
        root.u2fState = "";
        root.u2fPending = false;
        root.u2fPendingMode = "";
        root.lockMessage = "";
        root.attemptInfoMessages = [];
        root.lockoutAnnouncedThisAttempt = false;
        root.resetAuthFlows();
        root.responseSubmitted = false;
        root.lockSecuredAt = Date.now();
        root.lastActivityAt = 0;
        root.activityAttempts = 0;
        fprint.tries = 0;
        fprint.errorTries = 0;
        fprint.readerRechecked = false;
        fprint.lastWakeAt = 0;
        fprint.stopAvailabilityRetry();
        fprint.recheckAvailability(false);
        if (!SettingsData.lockPamExternallyManaged && !dankshellConfigWatcher.loaded && !userPamWatcher.loaded)
            ensureUserPamConfig();
        // FileView cannot watch a path that does not exist yet; re-read so
        // dedicated services and PAM changes made after startup are used on the next lock.
        u2fConfigWatcher.reload();
        dankshellFaceWatcher.reload();
        customPamWatcher.reload();
        dankshellConfigWatcher.reload();
        userPamWatcher.reload();
        loginPamWatcher.refresh();
        systemAuthPamWatcher.refresh();
        commonAuthPamWatcher.refresh();
        passwordAuthPamWatcher.refresh();
        systemLoginPamWatcher.refresh();
        systemLocalLoginPamWatcher.refresh();
        commonAuthPcPamWatcher.refresh();
        fprint.checkAvail();
        u2f.checkAvail();
    }

    Connections {
        target: SettingsData

        function onEnableFprintChanged(): void {
            if (SettingsData.enableFprint)
                fprint.recover();
            else
                fprint.checkAvail();
        }

        function onLockFingerprintReadyChanged(): void {
            if (SettingsData.lockFingerprintReady) {
                fprint.readerRechecked = false;
                fprint.stopAvailabilityRetry();
                fprint.recover();
            } else {
                fprint.checkAvail();
                fprint.startAvailabilityRetry(true);
            }
        }

        function onEnableU2fChanged(): void {
            u2f.checkAvail();
        }

        function onLockU2fReadyChanged(): void {
            u2f.checkAvail();
        }

        function onLockPamPathChanged(): void {
            fprint.checkAvail();
            u2f.checkAvail();
        }

        function onLockPamInlineFprintChanged(): void {
            fprint.checkAvail();
        }

        function onLockPamInlineU2fChanged(): void {
            u2f.checkAvail();
        }

        function onLockPamExternallyManagedChanged(): void {
            if (AdminPolicy.disableCustomLockPam)
                return;
            root.resetAuthFlows();
            if (!SettingsData.lockPamExternallyManaged)
                root.ensureUserPamConfig();
            fprint.checkAvail();
            u2f.checkAvail();
        }

        function onLockU2fPamPathChanged(): void {
            if (AdminPolicy.disableCustomLockPam)
                return;
            u2f.abort();
            u2f.checkAvail();
        }

        function onU2fModeChanged(): void {
            if (root.lockSecured) {
                u2f.abort();
                u2fErrorRetry.running = false;
                u2fPendingTimeout.running = false;
                unlockRequestTimeout.running = false;
                root.u2fPending = false;
                root.u2fPendingMode = "";
                root.u2fState = "";
                u2f.checkAvail();
            }
        }
    }
}
