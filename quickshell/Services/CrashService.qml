pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import "../Common/Crashes.js" as Crashes

Singleton {
    id: root

    readonly property bool available: DMSService.isConnected && DMSService.capabilities.includes("coredump")
    // A group stays open on the server this long, so late dumps of one burst join it instead of being reported again.
    readonly property int dismissDelay: 10000
    readonly property int maxReported: 32

    property var current: null
    property bool debuginfodAvailable: false
    readonly property string debuginfodNotice: I18n.tr("Adds function names and source lines to crash reports. The symbol server sees which programs and libraries the report is about.", "debug symbol download setting description")
    property var _handled: ({})
    property var _reported: []

    Connections {
        target: DMSService

        function onCoredumpStateUpdate(data) {
            root.debuginfodAvailable = data?.debuginfod ?? false;
            root.handleState(data?.crashes ?? []);
        }
    }

    Timer {
        id: dismissTimer

        interval: root.dismissDelay
        onTriggered: Object.keys(root._handled).forEach(crashId => root.dismiss(crashId))
    }

    IpcHandler {
        function open(crashId: string): string {
            const crash = root._reported.find(other => other.id === crashId);
            if (!crash)
                return "Unknown crash: " + crashId;
            root.view(crash);
            return "Opened crash: " + crashId;
        }

        target: "crash"
    }

    // The server lists a handled crash until its dismissal.
    function handleState(crashes) {
        const handled = {};
        for (const crash of crashes) {
            if (_handled[crash.id])
                handled[crash.id] = true;
        }
        _handled = handled;
        crashes.filter(crash => !handled[crash.id]).forEach(report);
    }

    function report(crash) {
        _handled[crash.id] = true;
        dismissTimer.restart();
        if (isWanted(crash))
            notify(crash);
    }

    function isWanted(crash) {
        return SettingsData.crashNotificationsEnabled && !(SettingsData.crashMutedPrograms ?? []).includes(Crashes.programName(crash));
    }

    function notify(crash) {
        _reported = [..._reported, crash].slice(-maxReported);
        DMSService.notifySend({
            "summary": title(crash),
            "body": summary(crash),
            "icon": desktopEntry(crash)?.icon ?? "",
            "actionLabel": I18n.tr("Details"),
            "actionArgs": ["ipc", "call", "crash", "open", crash.id]
        }, response => {
            if (response.error)
                delete _handled[crash.id];
        });
    }

    function dismiss(crashId) {
        DMSService.sendRequest("coredump.dismiss", {
            "id": crashId
        }, null);
    }

    function view(crash) {
        current = crash;
    }

    function close() {
        current = null;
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
        return I18n.tr("%1 closed unexpectedly", "crash notification and window title, %1 is a program name").arg(appName(crash));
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
