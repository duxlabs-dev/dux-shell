pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services

Singleton {
    id: root
    readonly property var log: Log.scoped("IdleService")

    property bool enabled: true
    property bool respectInhibitors: true

    readonly property bool externalInhibitActive: DMSService.screensaverInhibited

    readonly property bool isOnBattery: BatteryService.batteryAvailable && !BatteryService.isPluggedIn
    readonly property int monitorTimeout: isOnBattery ? SettingsData.batteryMonitorTimeout : SettingsData.acMonitorTimeout
    readonly property int lockTimeout: isOnBattery ? SettingsData.batteryLockTimeout : SettingsData.acLockTimeout
    readonly property int suspendTimeout: isOnBattery ? SettingsData.batterySuspendTimeout : SettingsData.acSuspendTimeout
    readonly property int suspendBehavior: isOnBattery ? SettingsData.batterySuspendBehavior : SettingsData.acSuspendBehavior
    readonly property int postLockMonitorTimeout: isOnBattery ? SettingsData.batteryPostLockMonitorTimeout : SettingsData.acPostLockMonitorTimeout
    readonly property bool postLockMonitorActive: isShellLocked && postLockMonitorTimeout > 0

    onEnabledChanged: _applyMonitorEnableds()
    onPostLockMonitorActiveChanged: _applyMonitorEnableds()
    onMonitorTimeoutChanged: _rearmIdleMonitors()
    onLockTimeoutChanged: _rearmIdleMonitors()
    onSuspendTimeoutChanged: _rearmIdleMonitors()
    onPostLockMonitorTimeoutChanged: _rearmIdleMonitors()
    onIsShellLockedChanged: _rearmIdleMonitors()

    function _applyMonitorEnableds() {
        // Gate on the shell's own inhibit state rather than relying on the
        // compositor honoring the bar-surface zwp_idle_inhibit inhibitor,
        // which goes inactive whenever the bar surface is occluded
        // (fullscreen windows) or hidden (auto-hide).
        const base = enabled && !SessionService.idleInhibited && !externalInhibitActive;
        monitorOffMonitor.enabled = base && monitorTimeout > 0 && !postLockMonitorActive;
        postLockMonitorOffMonitor.enabled = enabled && postLockMonitorActive;
        lockMonitor.enabled = base && lockTimeout > 0;
        suspendMonitor.enabled = base && suspendTimeout > 0;
    }

    function _rearmIdleMonitors() {
        monitorOffMonitor.enabled = false;
        postLockMonitorOffMonitor.enabled = false;
        lockMonitor.enabled = false;
        suspendMonitor.enabled = false;
        Qt.callLater(_applyMonitorEnableds);
    }

    signal lockRequested
    signal interactiveLockRequested
    signal fadeToLockRequested
    signal cancelFadeToLock
    signal dismissFadeToLock
    signal fadeToDpmsRequested
    signal cancelFadeToDpms
    signal requestMonitorOff
    signal requestMonitorOn
    signal requestSuspend

    property var lockComponent: null
    property bool monitorsOff: false
    // A restarted shell inherits outputs its previous instance powered off.
    property bool monitorPowerUnconfirmed: true
    property bool isShellLocked: false
    property bool isSessionLockSecure: false
    property bool lockPowerOffRequested: false
    property bool sleepBlocked: false
    property var _knownScreens: []
    property bool _hotplugPowerOffSent: false
    property int _hotplugBounces: 0
    readonly property int maxHotplugBounces: 2

    onMonitorsOffChanged: {
        _hotplugPowerOffSent = false;
        _hotplugBounces = 0;
    }

    function _updateSleepBlocked(blockInhibited) {
        if (typeof blockInhibited === "string")
            sleepBlocked = blockInhibited.split(":").includes("sleep");
    }

    function reapplyDpmsIfNeeded() {
        if (monitorsOff)
            CompositorService.powerOffMonitors();
    }

    // A dock can drop its outputs again on every power off, so the resend stops after a few such bounces (#4685).
    function _powerOffReconnectedOutputs() {
        const screens = ShellLayout.realScreens;
        const connected = screens.some(screen => !_knownScreens.includes(screen));
        const disconnected = _knownScreens.some(screen => !screens.includes(screen));
        _knownScreens = screens;
        if (!monitorsOff)
            return;
        if (disconnected && _hotplugPowerOffSent) {
            _hotplugPowerOffSent = false;
            _hotplugBounces++;
            if (_hotplugBounces === maxHotplugBounces)
                log.warn("Outputs keep disconnecting after power off, leaving reconnected outputs on");
        }
        if (!connected || _hotplugBounces >= maxHotplugBounces)
            return;
        _hotplugPowerOffSent = true;
        log.info("Output connected while monitors are off, powering off again");
        CompositorService.powerOffMonitors();
    }

    IdleMonitor {
        id: monitorOffMonitor
        timeout: root.monitorTimeout > 0 ? root.monitorTimeout : 86400
        respectInhibitors: root.respectInhibitors
        enabled: false
        onIsIdleChanged: {
            if (!enabled)
                return;
            if (isIdle) {
                if (SettingsData.fadeToDpmsEnabled) {
                    root.fadeToDpmsRequested();
                } else {
                    root.requestMonitorOff();
                }
            } else {
                if (SettingsData.fadeToDpmsEnabled) {
                    root.cancelFadeToDpms();
                }
                root.requestMonitorOn();
            }
        }
    }

    IdleMonitor {
        id: postLockMonitorOffMonitor
        timeout: root.postLockMonitorTimeout > 0 ? root.postLockMonitorTimeout : 86400
        respectInhibitors: root.respectInhibitors
        enabled: false
        onIsIdleChanged: {
            if (!enabled)
                return;
            if (isIdle) {
                root.requestMonitorOff();
            } else {
                root.requestMonitorOn();
            }
        }
    }

    IdleMonitor {
        id: lockMonitor
        timeout: root.lockTimeout > 0 ? root.lockTimeout : 86400
        respectInhibitors: root.respectInhibitors
        enabled: false
        onIsIdleChanged: {
            if (!enabled)
                return;
            if (isIdle) {
                if (SettingsData.fadeToLockEnabled) {
                    root.fadeToLockRequested();
                } else {
                    root.lockRequested();
                }
            } else {
                if (SettingsData.fadeToLockEnabled) {
                    root.cancelFadeToLock();
                }
            }
        }
    }

    IdleMonitor {
        id: suspendMonitor
        timeout: root.suspendTimeout > 0 ? root.suspendTimeout : 86400
        respectInhibitors: root.respectInhibitors
        enabled: false
        onIsIdleChanged: {
            if (!enabled)
                return;
            if (isIdle)
                root.requestSuspend();
        }
    }

    // Rearming the timeout monitors while idle resets their isIdle without a wake
    // transition, so this listener, never rearmed, catches input while outputs are off.
    IdleMonitor {
        id: wakeMonitor
        timeout: 1
        respectInhibitors: false
        enabled: root.enabled && (root.monitorsOff || root.monitorPowerUnconfirmed)
        onIsIdleChanged: {
            if (!enabled || isIdle)
                return;
            root.requestMonitorOn();
        }
    }

    Connections {
        target: SessionService

        function onIdleInhibitedChanged() {
            root._rearmIdleMonitors();
        }
    }

    Connections {
        target: ShellLayout

        function onRealScreensChanged() {
            root._powerOffReconnectedOutputs();
        }
    }

    Connections {
        target: DMSService

        function onCapabilitiesReceived() {
            if (!DMSService.capabilities.includes("dbus"))
                return;
            DMSService.dbusSubscribe("system", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.DBus.Properties", "PropertiesChanged");
            DMSService.dbusGetProperty("system", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "BlockInhibited", r => root._updateSleepBlocked(r.result?.value));
        }

        function onDbusSignalReceived(subscriptionId, data) {
            if (data.path === "/org/freedesktop/login1")
                root._updateSleepBlocked(data.body?.[1]?.BlockInhibited);
        }
    }

    Connections {
        target: root
        function onRequestMonitorOff() {
            monitorsOff = true;
            CompositorService.powerOffMonitors();
        }

        function onRequestMonitorOn() {
            monitorPowerUnconfirmed = false;
            monitorsOff = false;
            CompositorService.powerOnMonitors();
        }

        function onRequestSuspend() {
            SessionService.suspendWithBehavior(root.suspendBehavior);
        }
    }

    onExternalInhibitActiveChanged: {
        if (externalInhibitActive) {
            const apps = DMSService.screensaverInhibitors.map(i => i.appName).join(", ");
            log.info("External idle inhibit active from:", apps || "unknown");
        } else {
            log.info("External idle inhibit released");
        }
        _rearmIdleMonitors();
    }

    onSleepBlockedChanged: {
        log.info(sleepBlocked ? "Sleep blocked by logind inhibitor" : "Sleep inhibitor released");
        if (sleepBlocked || !suspendMonitor.enabled || !suspendMonitor.isIdle)
            return;
        log.info("Sleep inhibitor released while idle, retrying suspend");
        requestSuspend();
    }

    Component.onCompleted: {
        _knownScreens = ShellLayout.realScreens;
        _applyMonitorEnableds();
    }
}
