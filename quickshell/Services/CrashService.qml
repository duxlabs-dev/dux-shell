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
    readonly property var current: held ? null : pending[0] ?? null

    property var pending: []
    property var _dismissed: ({})

    Connections {
        target: DMSService

        function onCoredumpStateUpdate(data) {
            root.handleState(data?.crashes ?? []);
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

    function dismiss(crashId) {
        _dismissed[crashId] = true;
        pending = pending.filter(crash => crash.id !== crashId);
        DMSService.sendRequest("coredump.dismiss", {
            "id": crashId
        }, null);
    }

    function desktopEntry(crash) {
        const program = Crashes.programName(crash);
        const entry = DesktopEntries.heuristicLookup(program);
        return Crashes.startsProgram(entry?.command, program) ? entry : null;
    }

    function title(crash) {
        const program = Crashes.programName(crash);
        const name = program === "dms" ? "DMS" : desktopEntry(crash)?.name || program;
        return I18n.tr("%1 closed unexpectedly", "crash dialog title, %1 is a program name").arg(name);
    }

    function setMuted(program, muted) {
        const others = (SettingsData.crashMutedPrograms ?? []).filter(name => name !== program);
        SettingsData.set("crashMutedPrograms", muted ? [...others, program] : others);
    }
}
