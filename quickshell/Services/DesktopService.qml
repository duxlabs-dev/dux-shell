pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services

Singleton {
    id: root

    readonly property var log: Log.scoped("DesktopService")
    property var _cache: ({})

    property var autostartStatus: null
    property bool autostartChecking: false
    property bool autostartFixing: false
    property int _autostartStatusRequest: 0
    property bool _autostartRunnerStarted: false
    readonly property bool _autostartRunnerReady: (SettingsData._hasLoaded || SettingsData._parseError) && (SessionData._hasLoaded || SessionData._parseError)

    on_AutostartRunnerReadyChanged: runAutostartEntries()

    Component.onCompleted: {
        Paths.desktopIconResolver = name => resolveIconPath(name);
        runAutostartEntries();
    }

    function refreshAutostartStatus() {
        const request = ++_autostartStatusRequest;
        autostartChecking = true;
        Proc.runCommand(null, [Proc.dmsBin, "autostart", "status", "--json"], (output, exitCode) => {
            if (request !== root._autostartStatusRequest)
                return;
            root.autostartChecking = false;
            root.autostartStatus = exitCode === 0 ? root._parseAutostartStatus(output) : null;
            if (!root.autostartStatus)
                root.log.warn("autostart status failed:", exitCode, output.trim());
        }, 0, 15000);
    }

    function _parseAutostartStatus(output) {
        try {
            const status = JSON.parse(output);
            return status && typeof status.controller === "string" ? status : null;
        } catch (e) {
            return null;
        }
    }

    function fixAutostart() {
        if (autostartFixing)
            return;
        autostartFixing = true;
        // Above the CLI's worst case: a 10 s status probe, a 10 s Wants read and a 60 s add-wants.
        Proc.runCommand(null, [Proc.dmsBin, "autostart", "fix"], (output, exitCode) => {
            root.autostartFixing = false;
            if (exitCode !== 0)
                ToastService.showError(I18n.tr("Failed to set up autostart", "toast title, autostart setup failed"), output.trim());
            root.refreshAutostartStatus();
        }, 0, 90000);
    }

    function runAutostartEntries() {
        if (_autostartRunnerStarted || !_autostartRunnerReady)
            return;
        _autostartRunnerStarted = true;
        Proc.runCommand(null, [Proc.dmsBin, "autostart", "entries", "--claim", "--json"], (output, exitCode) => {
            if (exitCode !== 0) {
                root.log.warn("autostart entries failed:", exitCode, output.trim());
                return;
            }
            let entries;
            try {
                entries = JSON.parse(output);
            } catch (e) {
                root.log.warn("autostart entries: unparsable reply");
                return;
            }
            if (!Array.isArray(entries) || entries.length === 0)
                return;
            root.log.debug("starting", entries.length, "autostart entries");
            let skipped = 0;
            for (const entry of entries) {
                if (!root._validAutostartEntry(entry)) {
                    skipped++;
                    continue;
                }
                // systemd's generator ignores Terminal=, so entries started here don't open a terminal either.
                SessionService.launchDesktopEntry({
                    "id": entry.id,
                    "command": entry.command,
                    "workingDirectory": entry.workingDirectory || "",
                    "runInTerminal": false
                }, false, undefined, false);
            }
            if (skipped > 0)
                root.log.warn("autostart entries: skipped", skipped, "malformed entries");
        }, 0, 30000);
    }

    function _validAutostartEntry(entry) {
        if (!entry || typeof entry !== "object" || typeof entry.id !== "string")
            return false;
        if (entry.workingDirectory !== undefined && entry.workingDirectory !== null && typeof entry.workingDirectory !== "string")
            return false;
        return Array.isArray(entry.command) && entry.command.length > 0 && entry.command.every(a => typeof a === "string");
    }

    function resolveIconPath(moddedAppId) {
        if (!moddedAppId)
            return "";

        if (_cache[moddedAppId] !== undefined)
            return _cache[moddedAppId];

        const result = (function () {
                const entry = DesktopEntries.heuristicLookup(moddedAppId);
                let icon = Quickshell.iconPath(entry?.icon, true);
                if (icon && icon !== "")
                    return icon;

                icon = Quickshell.iconPath(moddedAppId, true);
                if (icon && icon !== "")
                    return icon;

                const appIds = [moddedAppId.toLowerCase()];
                const lastPart = moddedAppId.split('.').pop();
                if (lastPart && lastPart !== moddedAppId) {
                    appIds.push(lastPart);
                    appIds.push(lastPart.toLowerCase());
                }

                for (const id of appIds) {
                    icon = Quickshell.iconPath(id, true);
                    if (icon && icon !== "")
                        return icon;
                }

                const strippedId = moddedAppId.replace(/-bin$/, "").toLowerCase();
                const allEntries = DesktopEntries.applications.values;
                for (let i = 0; i < allEntries.length; i++) {
                    const e = allEntries[i];
                    const eId = (e.id || "").toLowerCase();
                    const eName = (e.name || "").toLowerCase();
                    const eExec = (e.execString || "").toLowerCase();

                    if (eId.includes(strippedId) || eName.includes(strippedId) || eExec.includes(strippedId)) {
                        icon = Quickshell.iconPath(e.icon, true);
                        if (icon && icon !== "")
                            return icon;
                    }
                }

                for (const appId of appIds) {
                    let execPath = entry?.execString?.replace(/\/bin.*/, "");
                    if (!execPath)
                        continue;

                    if (execPath.startsWith("/nix/store/") || execPath.startsWith("/gnu/store/")) {
                        const basePath = execPath;
                        const sizes = ["256x256", "128x128", "64x64", "48x48", "32x32", "24x24", "16x16"];

                        let iconPath = `${basePath}/share/icons/hicolor/scalable/apps/${appId}.svg`;
                        icon = Quickshell.iconPath(iconPath, true);
                        if (icon && icon !== "")
                            return icon;

                        for (const size of sizes) {
                            iconPath = `${basePath}/share/icons/hicolor/${size}/apps/${appId}.png`;
                            icon = Quickshell.iconPath(iconPath, true);
                            if (icon && icon !== "")
                                return icon;
                        }
                    }
                }

                return "";
            })();

        _cache[moddedAppId] = result;
        return result;
    }

    signal getDefaultAppResult(string mimeType, string desktopFileId, string callbackId)
    signal getAppsForMimeResult(string mimeType, var appIds, string callbackId)
    signal getHandlersForMimeResult(string mimeType, var apps, string callbackId)

    function setDefaultApp(mimeType, desktopFileId, callbackId = "") {
        setDefaultAppForMimes([mimeType], desktopFileId, callbackId);
    }

    function setDefaultAppForMimes(mimeTypes, desktopFileId, callbackId = "") {
        if (!desktopFileId.endsWith(".desktop")) {
            desktopFileId += ".desktop";
        }
        const filtered = (mimeTypes || []).filter(m => m && m.length > 0);
        if (filtered.length === 0)
            return;
        DMSService.sendRequest("mime.setDefaults", {
            "mimeTypes": filtered,
            "desktopId": desktopFileId
        }, response => {
            if (response.error) {
                log.warn("DesktopService.setDefaultApp failed:", response.error, "mimes:", filtered, "app:", desktopFileId);
            }
        });
    }

    function getDefaultApp(mimeType, callbackId = "") {
        DMSService.sendRequest("mime.getDefault", {
            "mimeType": mimeType
        }, response => {
            if (response.error) {
                log.warn("DesktopService.getDefaultApp failed:", response.error, "mime:", mimeType);
                return;
            }
            const result = response.result || {};
            root.getDefaultAppResult(mimeType, result.desktopId || "", callbackId);
        });
    }

    function getHandlersForMimeType(mimeType, callbackId = "") {
        DMSService.sendRequest("mime.handlersForMime", {
            "mimeType": mimeType
        }, response => {
            if (response.error) {
                log.warn("DesktopService.getHandlersForMimeType failed:", response.error, "mime:", mimeType);
                return;
            }
            const result = response.result || {};
            root.getHandlersForMimeResult(mimeType, result.apps || [], callbackId);
        });
    }

    function getAppsForMimeType(mimeType, callbackId = "") {
        DMSService.sendRequest("mime.appsForMime", {
            "mimeType": mimeType
        }, response => {
            if (response.error) {
                log.warn("DesktopService.getAppsForMimeType failed:", response.error, "mime:", mimeType);
                return;
            }
            const result = response.result || {};
            root.getAppsForMimeResult(mimeType, result.desktopIds || [], callbackId);
        });
    }
}
