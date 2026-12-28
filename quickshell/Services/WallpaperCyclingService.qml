pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import qs.Services

Singleton {
    id: root

    readonly property var log: Log.scoped("WallpaperCyclingService")

    property bool cyclingActive: false
    property bool _lastPushedEnabled: true
    readonly property bool fullscreenShowing: {
        if (!cyclingActive || !ToplevelManager.toplevels?.values)
            return false;
        for (const toplevel of ToplevelManager.toplevels.values) {
            if (toplevel.fullscreen && toplevel.activated)
                return true;
        }
        return false;
    }
    readonly property bool shouldPauseCycling: fullscreenShowing || SessionService.locked
    readonly property bool serverSchedulingAvailable: DMSService.capabilities.includes("wallpaper")
    property real lastCycleSeq: -1
    property real _lastVideoAdvance: 0
    property var _missedTargets: []

    onShouldPauseCyclingChanged: {
        if (!shouldPauseCycling)
            runMissedCycles();
    }

    Connections {
        target: DMSService

        function onWallpaperCycleUpdate(data) {
            if (!data)
                return;
            const seq = data.cycleSeq || 0;
            if (lastCycleSeq < 0) {
                lastCycleSeq = seq;
                return;
            }
            if (seq <= lastCycleSeq)
                return;
            lastCycleSeq = seq;
            const target = data.target || "";
            if (shouldPauseCycling) {
                rememberMissedCycle(target);
                return;
            }
            runScheduledCycle(target);
        }

        function onCapabilitiesReceived() {
            lastCycleSeq = -1;
            _lastPushedEnabled = true;
            updateCyclingState();
        }
    }

    Connections {
        target: SessionData

        function onWallpaperCyclingEnabledChanged() {
            updateCyclingState();
        }

        function onWallpaperCyclingModeChanged() {
            updateCyclingState();
        }

        function onWallpaperCyclingIntervalChanged() {
            updateCyclingState();
        }

        function onWallpaperCyclingTimeChanged() {
            updateCyclingState();
        }

        function onPerMonitorWallpaperChanged() {
            updateCyclingState();
        }

        function onMonitorCyclingSettingsChanged() {
            updateCyclingState();
        }
    }

    Connections {
        target: SessionService

        function onSessionUnlocked() {
            updateCyclingState();
        }
    }

    // Created late from the async DMSShell loader, after loaded and capabilitiesReceived may have fired.
    Component.onCompleted: {
        if (SessionData._hasLoaded)
            updateCyclingState();
    }

    function runScheduledCycle(target) {
        if (target === "") {
            cycleToNextWallpaper();
            return;
        }
        cycleNextForMonitor(target);
    }

    function cyclesDaily(target) {
        if (SessionData.perMonitorWallpaper !== (target !== ""))
            return false;
        if (target === "")
            return SessionData.wallpaperCyclingEnabled && SessionData.wallpaperCyclingMode === "time";
        const settings = SessionData.getMonitorCyclingSettings(target);
        return settings.enabled && settings.mode === "time";
    }

    function rememberMissedCycle(target) {
        if (cyclesDaily(target) && !_missedTargets.includes(target))
            _missedTargets.push(target);
    }

    function runMissedCycles() {
        const missed = _missedTargets;
        _missedTargets = [];
        missed.filter(cyclesDaily).forEach(runScheduledCycle);
    }

    function updateCyclingState() {
        cyclingActive = serverSchedulingAvailable && (SessionData.wallpaperCyclingEnabled || SessionData.perMonitorWallpaper);
        if (!cyclingActive && !_lastPushedEnabled)
            return;
        _lastPushedEnabled = cyclingActive;
        pushConfigToServer();
    }

    function buildServerConfig() {
        var monitors = {};
        if (SessionData.perMonitorWallpaper && typeof Quickshell !== "undefined") {
            var screens = Quickshell.screens;
            for (var i = 0; i < screens.length; i++) {
                var name = screens[i].name;
                var s = SessionData.getMonitorCyclingSettings(name);
                var wp = SessionData.getMonitorWallpaper(name);
                monitors[name] = {
                    "enabled": !!(s.enabled && wp && !wp.startsWith("#")),
                    "mode": s.mode || "interval",
                    "intervalSec": s.interval || 300,
                    "time": s.time || "06:00"
                };
            }
        }
        return {
            "perMonitor": SessionData.perMonitorWallpaper,
            "global": {
                "enabled": !!(SessionData.wallpaperCyclingEnabled && SessionData.wallpaperPath),
                "mode": SessionData.wallpaperCyclingMode,
                "intervalSec": SessionData.wallpaperCyclingInterval,
                "time": SessionData.wallpaperCyclingTime
            },
            "monitors": monitors
        };
    }

    function pushConfigToServer() {
        if (!serverSchedulingAvailable)
            return;
        DMSService.sendRequest("wallpaper.setConfig", {
            "config": buildServerConfig()
        }, null);
    }

    function listWallpapers(folders, currentPath, screenName, goToPrevious, keep) {
        const revision = SessionData.wallpaperRequestRevision(screenName);
        WallpaperLibraryService.list(folders, result => {
            if (!result)
                return;
            const list = keep ? keep(result.items) : WallpaperLibraryService.fitting(result.items, screenName);
            applyCycledWallpaper(list, currentPath, screenName, goToPrevious, revision);
        });
    }

    function cyclePool(currentWallpaper, screenName, goToPrevious, fallback = true) {
        listWallpapers(WallpaperLibraryService.requestFolders(), currentWallpaper, screenName || "", goToPrevious, items => {
            const fitted = WallpaperLibraryService.fitting(WallpaperLibraryService.selectedForMode(items), screenName);
            return fitted.length > 0 || !fallback ? fitted : WallpaperLibraryService.fitting(WallpaperLibraryService.selected(items), screenName);
        });
    }

    function cycle(screenName, wallpaperPath, goToPrevious) {
        const currentWallpaper = wallpaperPath || (screenName ? SessionData.getMonitorWallpaper(screenName) : SessionData.wallpaperPath);
        if (!currentWallpaper || currentWallpaper.startsWith("#"))
            return;

        const explicit = screenName ? SessionData.getMonitorCyclingSettings(screenName).folderPath : SessionData.wallpaperCyclingFolderPath;
        const explicitHolds = explicit && currentWallpaper.startsWith(explicit + "/");
        if (explicitHolds || !WallpaperLibraryService.enabled) {
            cycleDirectory(currentWallpaper, screenName, goToPrevious);
            return;
        }
        const revision = SessionData.wallpaperRequestRevision(screenName || "");
        WallpaperLibraryService.folderOf(currentWallpaper, owner => {
            if (revision !== SessionData.wallpaperRequestRevision(screenName || ""))
                return;
            if (WallpaperLibraryService.inPool(owner))
                cyclePool(currentWallpaper, screenName, goToPrevious);
            else
                cycleDirectory(currentWallpaper, screenName, goToPrevious);
        });
    }

    function cycleDirectory(currentWallpaper, screenName, goToPrevious) {
        let wallpaperDir;
        let recursive = false;

        if (screenName) {
            const monitorSettings = SessionData.getMonitorCyclingSettings(screenName);
            recursive = !!monitorSettings.recursive;
            if (monitorSettings.folderPath && currentWallpaper.startsWith(monitorSettings.folderPath + "/")) {
                wallpaperDir = monitorSettings.folderPath;
            } else {
                wallpaperDir = currentWallpaper.substring(0, currentWallpaper.lastIndexOf('/'));
                if (recursive && wallpaperDir)
                    SessionData.setMonitorCyclingFolderPath(screenName, wallpaperDir);
            }
        } else {
            recursive = !!SessionData.wallpaperCyclingRecursive;
            if (SessionData.wallpaperCyclingFolderPath && currentWallpaper.startsWith(SessionData.wallpaperCyclingFolderPath + "/")) {
                wallpaperDir = SessionData.wallpaperCyclingFolderPath;
            } else {
                wallpaperDir = currentWallpaper.substring(0, currentWallpaper.lastIndexOf('/'));
                if (recursive && wallpaperDir) {
                    SessionData.wallpaperCyclingFolderPath = wallpaperDir;
                    SessionData.saveSettings();
                }
            }
        }

        listWallpapers([
            {
                "path": wallpaperDir,
                "recursive": recursive
            }
        ], currentWallpaper, screenName || "", goToPrevious);
    }

    function cycleToNextWallpaper(screenName, wallpaperPath) {
        cycle(screenName, wallpaperPath, false);
    }

    function cycleToPrevWallpaper(screenName, wallpaperPath) {
        cycle(screenName, wallpaperPath, true);
    }

    function cycleFromFolder(screenName, folderPath) {
        if (!folderPath)
            return;

        let recursive = false;
        if (screenName) {
            SessionData.setMonitorCyclingFolderPath(screenName, folderPath);
            recursive = !!SessionData.getMonitorCyclingSettings(screenName).recursive;
        } else {
            SessionData.wallpaperCyclingFolderPath = folderPath;
            SessionData.saveSettings();
            recursive = !!SessionData.wallpaperCyclingRecursive;
        }

        listWallpapers([
            {
                "path": folderPath,
                "recursive": recursive
            }
        ], "", screenName || "", false);
    }

    function resetScheduleAfterManual() {
        if (!serverSchedulingAvailable)
            return;
        DMSService.sendRequest("wallpaper.trigger", {
            "target": ""
        }, null);
    }

    // A video set to advance plays once and hands over to the next wallpaper when it ends.
    function advancesOnVideoEnd(screenName) {
        if (!serverSchedulingAvailable)
            return false;
        if (SessionData.perMonitorWallpaper) {
            const settings = SessionData.getMonitorCyclingSettings(screenName);
            return !!(settings.enabled && settings.videoEnd);
        }
        return SessionData.wallpaperCyclingEnabled && SessionData.wallpaperCyclingVideoEnd;
    }

    function handleVideoEnded(screenName) {
        if (!advancesOnVideoEnd(screenName) || shouldPauseCycling)
            return;
        if (SessionData.perMonitorWallpaper) {
            cycleNextForMonitor(screenName);
            DMSService.sendRequest("wallpaper.trigger", {
                "target": screenName
            }, null);
            return;
        }
        // Every output plays the shared video and reports its end; the first one advances.
        if (Date.now() - _lastVideoAdvance < 2000)
            return;
        _lastVideoAdvance = Date.now();
        cycleNextManually();
    }

    function cycleNextManually() {
        if (!SessionData.wallpaperPath)
            return;
        cycleToNextWallpaper();
        resetScheduleAfterManual();
    }

    function cyclePrevManually() {
        if (!SessionData.wallpaperPath)
            return;
        cycleToPrevWallpaper();
        resetScheduleAfterManual();
    }

    function cycleNextForMonitor(screenName) {
        if (!screenName)
            return;
        var currentWallpaper = SessionData.getMonitorWallpaper(screenName);
        if (currentWallpaper) {
            cycleToNextWallpaper(screenName, currentWallpaper);
        }
    }

    function cyclePrevForMonitor(screenName) {
        if (!screenName)
            return;
        var currentWallpaper = SessionData.getMonitorWallpaper(screenName);
        if (currentWallpaper) {
            cycleToPrevWallpaper(screenName, currentWallpaper);
        }
    }

    function updateFolderFromIpc(path, change, doneMessage) {
        if (!path) {
            return "ERROR: No path provided";
        }
        if (!path.startsWith("/")) {
            return "ERROR: Path must be absolute";
        }
        if (!change(WallpaperLibraryService.normalizeFolder(path))) {
            return "ERROR: Folder not found: " + path;
        }
        return "SUCCESS: " + doneMessage + ": " + path;
    }

    function applyCycledWallpaper(wallpaperList, currentPath, targetScreenName, goToPrevious, revision) {
        if (revision !== SessionData.wallpaperRequestRevision(targetScreenName))
            return;
        if (wallpaperList.length < 1)
            return;
        const isInitialFolderSelect = currentPath === "";
        let currentIndex = -1;
        if (!isInitialFolderSelect) {
            currentIndex = wallpaperList.findIndex(item => item.path === currentPath || (item.variants || []).some(variant => variant.path === currentPath));
        }

        let isRandom = false;
        if (targetScreenName) {
            isRandom = !!SessionData.getMonitorCyclingSettings(targetScreenName).random;
        } else {
            isRandom = !!SessionData.wallpaperCyclingRandom;
        }

        let targetIndex;
        if (isInitialFolderSelect) {
            targetIndex = 0;
        } else if (isRandom) {
            if (wallpaperList.length > 1) {
                do {
                    targetIndex = Math.floor(Math.random() * wallpaperList.length);
                } while (targetIndex === currentIndex)
            } else {
                targetIndex = 0;
            }
        } else {
            if (goToPrevious) {
                targetIndex = currentIndex <= 0 ? wallpaperList.length - 1 : currentIndex - 1;
            } else {
                targetIndex = (currentIndex + 1) % wallpaperList.length;
            }
        }
        const targetWallpaper = WallpaperLibraryService.variantFor(wallpaperList[targetIndex], targetScreenName);
        if (targetWallpaper === currentPath)
            return;

        if (targetScreenName) {
            SessionData.setMonitorWallpaper(targetScreenName, targetWallpaper);
        } else {
            SessionData.setWallpaper(targetWallpaper);
        }
    }

    function forEachPoolTarget(fn) {
        if (SessionData.perModeWallpaper || !WallpaperLibraryService.enabled)
            return;
        const targets = SessionData.perMonitorWallpaper ? Quickshell.screens.map(s => s.name) : [""];
        for (const screenName of targets) {
            const currentWallpaper = screenName ? SessionData.getMonitorWallpaper(screenName) : SessionData.wallpaperPath;
            if (!currentWallpaper || currentWallpaper.startsWith("#"))
                continue;
            const explicit = screenName ? SessionData.getMonitorCyclingSettings(screenName).folderPath : SessionData.wallpaperCyclingFolderPath;
            if (explicit && currentWallpaper.startsWith(explicit + "/"))
                continue;
            fn(screenName, currentWallpaper);
        }
    }

    function syncAppearanceOnModeChange() {
        if (SettingsData.matugenSmartMode && Theme.currentTheme === Theme.dynamic)
            return;
        const hasClassified = (WallpaperLibraryService.folders ?? []).some(f => f && !f.hidden && (f.appearance === "light" || f.appearance === "dark"));
        if (!hasClassified)
            return;
        forEachPoolTarget((screenName, currentWallpaper) => {
            const revision = SessionData.wallpaperRequestRevision(screenName);
            WallpaperLibraryService.folderOf(currentWallpaper, owner => {
                if (revision !== SessionData.wallpaperRequestRevision(screenName))
                    return;
                if (!WallpaperLibraryService.inPool(owner))
                    return;
                const entry = (WallpaperLibraryService.folders ?? []).find(f => f?.path === owner);
                if (!entry || WallpaperLibraryService.folderMatchesMode(entry, SessionData.isLightMode))
                    return;
                root.cyclePool(currentWallpaper, screenName, false, false);
            });
        });
    }

    Connections {
        target: WallpaperLibraryService

        function onFolderRemoved(removedPath) {
            const prefix = removedPath.endsWith("/") ? removedPath : removedPath + "/";
            root.forEachPoolTarget((screenName, currentWallpaper) => {
                if (!WallpaperLibraryService.listedPath(currentWallpaper).startsWith(prefix))
                    return;
                const revision = SessionData.wallpaperRequestRevision(screenName);
                WallpaperLibraryService.folderOf(currentWallpaper, owner => {
                    if (revision !== SessionData.wallpaperRequestRevision(screenName))
                        return;
                    if (!WallpaperLibraryService.inPool(owner))
                        root.cyclePool(currentWallpaper, screenName, false);
                });
            });
        }
    }

    Connections {
        target: SessionData

        function onLoaded() {
            root.updateCyclingState();
        }

        function onIsLightModeChanged() {
            root.syncAppearanceOnModeChange();
        }
    }

    IpcHandler {
        target: "wallpaper"

        function get(): string {
            if (SessionData.perMonitorWallpaper) {
                return "ERROR: Per-monitor mode enabled. Use getFor(screenName) instead.";
            }
            return SessionData.wallpaperPath || "";
        }

        function set(path: string): string {
            if (SessionData.perMonitorWallpaper) {
                return "ERROR: Per-monitor mode enabled. Use setFor(screenName, path) instead.";
            }

            if (!path) {
                return "ERROR: No path provided";
            }

            var absolutePath = path.startsWith("/") ? path : Paths.strip(Paths.home) + "/" + path;

            try {
                SessionData.setWallpaper(absolutePath);
                SessionData.wallpaperCyclingFolderPath = "";
                SessionData.saveSettings();
                return "SUCCESS: Wallpaper set to " + absolutePath;
            } catch (e) {
                return "ERROR: Failed to set wallpaper: " + e.toString();
            }
        }

        function clear(): string {
            SessionData.setWallpaper("");
            SessionData.setPerMonitorWallpaper(false);
            SessionData.monitorWallpapers = {};
            SessionData.wallpaperCyclingFolderPath = "";
            SessionData.saveSettings();
            return "SUCCESS: All wallpapers cleared";
        }

        function next(): string {
            if (SessionData.perMonitorWallpaper) {
                return "ERROR: Per-monitor mode enabled. Use nextFor(screenName) instead.";
            }

            if (!SessionData.wallpaperPath) {
                return "ERROR: No wallpaper set";
            }

            try {
                root.cycleNextManually();
                return "SUCCESS: Cycling to next wallpaper";
            } catch (e) {
                return "ERROR: Failed to cycle wallpaper: " + e.toString();
            }
        }

        function prev(): string {
            if (SessionData.perMonitorWallpaper) {
                return "ERROR: Per-monitor mode enabled. Use prevFor(screenName) instead.";
            }

            if (!SessionData.wallpaperPath) {
                return "ERROR: No wallpaper set";
            }

            try {
                root.cyclePrevManually();
                return "SUCCESS: Cycling to previous wallpaper";
            } catch (e) {
                return "ERROR: Failed to cycle wallpaper: " + e.toString();
            }
        }

        function getFor(screenName: string): string {
            if (!screenName) {
                return "ERROR: No screen name provided";
            }
            return SessionData.getMonitorWallpaper(screenName) || "";
        }

        function setFor(screenName: string, path: string): string {
            if (!screenName) {
                return "ERROR: No screen name provided";
            }

            if (!path) {
                return "ERROR: No path provided";
            }

            var absolutePath = path.startsWith("/") ? path : Paths.strip(Paths.home) + "/" + path;

            try {
                if (!SessionData.perMonitorWallpaper) {
                    SessionData.setPerMonitorWallpaper(true);
                }
                SessionData.setMonitorWallpaper(screenName, absolutePath);
                SessionData.setMonitorCyclingFolderPath(screenName, "");
                return "SUCCESS: Wallpaper set for " + screenName + " to " + absolutePath;
            } catch (e) {
                return "ERROR: Failed to set wallpaper for " + screenName + ": " + e.toString();
            }
        }

        function nextFor(screenName: string): string {
            if (!screenName) {
                return "ERROR: No screen name provided";
            }

            var currentWallpaper = SessionData.getMonitorWallpaper(screenName);
            if (!currentWallpaper) {
                return "ERROR: No wallpaper set for " + screenName;
            }

            try {
                root.cycleNextForMonitor(screenName);
                return "SUCCESS: Cycling to next wallpaper for " + screenName;
            } catch (e) {
                return "ERROR: Failed to cycle wallpaper for " + screenName + ": " + e.toString();
            }
        }

        function prevFor(screenName: string): string {
            if (!screenName) {
                return "ERROR: No screen name provided";
            }

            var currentWallpaper = SessionData.getMonitorWallpaper(screenName);
            if (!currentWallpaper) {
                return "ERROR: No wallpaper set for " + screenName;
            }

            try {
                root.cyclePrevForMonitor(screenName);
                return "SUCCESS: Cycling to previous wallpaper for " + screenName;
            } catch (e) {
                return "ERROR: Failed to cycle wallpaper for " + screenName + ": " + e.toString();
            }
        }

        function folders(): string {
            return WallpaperLibraryService.folders.map(folder => folder.path + (folder.hidden ? " (hidden)" : "")).join("\n");
        }

        function folderAdd(path: string): string {
            if (!path) {
                return "ERROR: No path provided";
            }
            if (!WallpaperLibraryService.connected) {
                return "ERROR: DMS service is not connected";
            }

            if (!path.startsWith("/")) {
                return "ERROR: Path must be absolute";
            }

            const normalized = WallpaperLibraryService.normalizeFolder(path);
            if (WallpaperLibraryService.isListed(normalized)) {
                return "ERROR: Folder already added";
            }

            WallpaperLibraryService.addFolder(normalized);
            return "SUCCESS: Adding folder " + normalized + "...";
        }

        function folderRemove(path: string): string {
            return root.updateFolderFromIpc(path, folder => WallpaperLibraryService.removeFolder(folder), "Folder removed");
        }

        function folderHide(path: string): string {
            return root.updateFolderFromIpc(path, folder => WallpaperLibraryService.setFolderHidden(folder, true), "Folder hidden");
        }

        function folderShow(path: string): string {
            return root.updateFolderFromIpc(path, folder => WallpaperLibraryService.setFolderHidden(folder, false), "Folder shown");
        }
    }
}
