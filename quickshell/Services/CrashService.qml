pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../Common/Crashes.js" as Crashes

Singleton {
    id: root

    readonly property bool available: DMSService.isConnected && DMSService.capabilities.includes("coredump")
    readonly property bool locked: IdleService.isShellLocked || SessionService.locked
    // Checked only while a crash is waiting. Do Not Disturb also covers screen sharing, through notificationDndWhileScreenSharing.
    readonly property bool held: pending.length > 0 && (locked || SessionData.doNotDisturb || Quickshell.screens.some(screen => CompositorService.fullscreenToplevelOnScreen(screen) || CompositorService.visibleNiriFullscreenToplevelOnScreen(screen)))
    readonly property var current: locked ? null : viewed ?? (held ? null : pending[0] ?? null)

    property var pending: []
    // Opened from the history, so it shows even while new crashes are held back.
    property var viewed: null
    property bool debuginfodAvailable: false
    readonly property string debuginfodNotice: I18n.tr("Adds function names and source lines to crash reports. The symbol server sees which programs and libraries the report is about.", "debug symbol download setting description")
    property var _dismissed: ({})

    Connections {
        target: DMSService

        function onCoredumpStateUpdate(data) {
            root.debuginfodAvailable = data?.debuginfod ?? false;
            root.handleState(data?.crashes ?? []);
        }
    }

    Connections {
        target: SettingsData

        function onCrashDialogEnabledChanged() {
            root.dismissUnwanted();
        }

        function onCrashMutedProgramsChanged() {
            root.dismissUnwanted();
        }
    }

    // A state sent before the server handled a dismissal still lists that crash.
    function handleState(crashes) {
        const dismissed = {};
        for (const crash of crashes) {
            if (_dismissed[crash.id])
                dismissed[crash.id] = true;
        }
        _dismissed = dismissed;
        const open = crashes.filter(crash => !dismissed[crash.id]);
        pending = open.filter(isWanted);
        open.filter(crash => !isWanted(crash)).forEach(crash => dismiss(crash.id));
    }

    function isWanted(crash) {
        return SettingsData.crashDialogEnabled && !(SettingsData.crashMutedPrograms ?? []).includes(Crashes.programName(crash));
    }

    function dismissUnwanted() {
        pending.filter(crash => !isWanted(crash)).forEach(crash => dismiss(crash.id));
    }

    function dismiss(crashId) {
        _dismissed[crashId] = true;
        pending = pending.filter(crash => crash.id !== crashId);
        DMSService.sendRequest("coredump.dismiss", {
            "id": crashId
        }, null);
    }

    function view(crash) {
        viewed = crash;
    }

    function close(crash) {
        viewed = null;
        if (pending.some(other => other.id === crash.id))
            dismiss(crash.id);
    }

    function fetchHistory(callback) {
        DMSService.sendRequest("coredump.getHistory", null, response => callback(response.result?.crashes ?? []));
    }

    function fetchIssueTracker(crash, callback) {
        DMSService.sendRequest("coredump.getIssueTracker", {
            "program": Crashes.programName(crash),
            "desktopId": desktopEntry(crash)?.id ?? ""
        }, response => callback(response.result?.url ?? ""));
    }

    // Calls back with null when nothing was found, and with an error when the lookup failed.
    function fetchSymbols(crash, callback) {
        return DMSService.sendRequest("coredump.getSymbols", {
            "id": crash.id
        }, response => {
            const frames = response.result?.frames ?? {};
            callback(Object.keys(frames).length > 0 ? frames : null, response.error ?? "");
        });
    }

    function cancelSymbols() {
        DMSService.sendRequest("coredump.cancelSymbols", null, null);
    }

    function cancelReport() {
        DMSService.sendRequest("coredump.cancelReport", null, null);
    }

    function desktopEntry(crash) {
        const program = Crashes.programName(crash);
        const entry = DesktopEntries.heuristicLookup(program);
        if (Crashes.startsProgram(entry?.command, program))
            return entry;
        return Crashes.entryStarting(DesktopEntries.applications.values, program);
    }

    function appName(crash) {
        const program = Crashes.programName(crash);
        return program === "dms" ? "DMS" : desktopEntry(crash)?.name || program;
    }

    function title(crash) {
        return I18n.tr("%1 closed unexpectedly", "crash dialog title, %1 is a program name").arg(appName(crash));
    }

    function summary(crash) {
        const date = new Date(crash.timestamp);
        const day = date.toLocaleDateString(I18n.locale(), SettingsData.clockDateFormat || SettingsData.regionDateFormat || "ddd, MMM d");
        const time = date.toLocaleTimeString(I18n.locale(), SettingsData.getEffectiveTimeFormat(date));
        return [crash.signalName, day, time].filter(Boolean).join(" - ");
    }

    function setMuted(program, muted) {
        const others = (SettingsData.crashMutedPrograms ?? []).filter(name => name !== program);
        SettingsData.set("crashMutedPrograms", muted ? [...others, program] : others);
    }
}
