pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services

Singleton {
    id: root

    readonly property int timeoutMs: 10000
    property var launchingApps: ({})
    readonly property bool tracking: Object.keys(launchingApps).length > 0

    // Covers windows that set their app ID after opening.
    readonly property string windowAppIds: tracking ? JSON.stringify(CompositorService.sortedToplevels.map(toplevel => toplevel.appId)) : ""
    // Deferred: finishing a launch changes the binding that got here.
    onWindowAppIdsChanged: Qt.callLater(clearFinished)

    // Launches are keyed by desktop entry ID, dock items by window app ID.
    function resolveLaunchId(appId) {
        if (!appId || launchingApps[appId])
            return appId;
        const entryId = DesktopEntries.heuristicLookup(appId)?.id;
        return entryId ? Paths.moddedAppId(entryId) : appId;
    }

    function launchesOnScreen(screenName) {
        return Object.keys(launchingApps).filter(appId => {
            const launchScreen = launchingApps[appId].screenName;
            return !launchScreen || !screenName || launchScreen === screenName;
        });
    }

    function hasWindow(appId, wmClass) {
        return CompositorService.sortedToplevels.some(toplevel => {
            const rawId = toplevel.appId;
            return !!rawId && (rawId.toLowerCase() === wmClass || resolveLaunchId(Paths.moddedAppId(rawId)) === appId);
        });
    }

    function markLaunching(desktopEntry) {
        if (!desktopEntry.id || desktopEntry.runInTerminal)
            return;
        const appId = Paths.moddedAppId(desktopEntry.id);
        launchingApps = Object.assign({}, launchingApps, {
            [appId]: {
                wmClass: (desktopEntry.startupClass || "").toLowerCase(),
                screenName: CompositorService.getFocusedScreenName(),
                startedAt: Date.now()
            }
        });
        // Also drops an app that is already open: it may only focus its window.
        clearFinished();
    }

    function clearFinished() {
        const appIds = Object.keys(launchingApps);
        if (appIds.length === 0)
            return;
        const now = Date.now();
        const next = {};
        let wait = 0;
        for (const appId of appIds) {
            const launch = launchingApps[appId];
            const left = launch.startedAt + timeoutMs - now;
            // More than the timeout left means the clock was set back.
            if (left <= 0 || left > timeoutMs || hasWindow(appId, launch.wmClass))
                continue;
            next[appId] = launch;
            wait = wait ? Math.min(wait, left) : left;
        }
        if (Object.keys(next).length < appIds.length)
            launchingApps = next;
        if (!wait) {
            timeoutTimer.stop();
            return;
        }
        timeoutTimer.interval = wait;
        timeoutTimer.restart();
    }

    Timer {
        id: timeoutTimer
        onTriggered: root.clearFinished()
    }
}
