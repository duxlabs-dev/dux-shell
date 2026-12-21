pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.DCommon.Common as DCommon
import qs.Services
import qs.Modules.Settings.Widgets
import "ProcessColumns.js" as ProcessColumns
import "ProcessIcons.js" as ProcessIcons

Singleton {
    function absentTip(id, row) {
        switch (ProcessColumns.absentReason(id, row)) {
        case "unmonitored":
            return I18n.tr("Monitoring off", "GPU monitoring is turned off in settings");
        case "unknown":
            return I18n.tr("Unknown", "process network value that could not be measured");
        case "namespace":
            return I18n.tr("Separate network", "process runs in its own network namespace, like a container");
        }
        return unreadableTip;
    }

    readonly property string unreadableTip: I18n.tr("Not readable without privileges", "process value that needs root access to read")

    readonly property real rowHeight: Theme.buttonHeightXS + Theme.spacingXS
    readonly property color cardColor: SettingsMetrics.rowColor
    readonly property color cardInsetColor: Theme.foregroundColor(Theme.chipSurfaceNested, true)
    readonly property real headerTintPadding: Theme.spacingS
    readonly property real headerHeight: Theme.buttonHeightXS + Theme.spacingXS
    readonly property real appIconSize: Theme.iconSizeMedium
    readonly property real expanderWidth: Theme.spacingM
    readonly property real windowHeight: SettingsMetrics.windowHeight
    readonly property real menuRowHeight: DCommon.Style.menuRowHeight
    readonly property real menuPadding: DCommon.Style.menuPadding
    readonly property real menuWidth: 240
    readonly property real dialogWidth: 360
    readonly property int refreshInterval: DgopService.updateInterval
    readonly property real sparkWidth: Theme.iconButtonSize * 1.6
    readonly property real sparkHeight: Theme.iconButtonSize * 0.7
    readonly property real deviceChartHeight: Theme.listItemHeight * 2.5
    readonly property real threadCellMinHeight: Theme.fontSizeSmall * 2.5
    readonly property int threadMaxColumns: 8
    readonly property real threadNumberMinHeight: Theme.fontSizeSmall + Theme.spacingXS * 2
    readonly property int deviceStatRows: 3
    readonly property int tileLimit: 3
    readonly property int pairLimit: 3
    readonly property int pairMinimum: 2
    // Material shape behind the icon of the device in focus, per device type.
    readonly property var typeShapes: ({
            "cpu": "cookie9",
            "memory": "slanted",
            "gpu": "clover4",
            "disk": "arch",
            "net": "softBurst"
        })

    // Shared by the window and the bar popout, like the user/system filter; not persisted.
    property bool onlineOnly: false
    property bool showAdvanced: false
    property string processTab: "overview"
    property bool cpuPerThread: false

    // Desktop entries by the program their Exec= runs, plus its first fixed argument ("dms run" is the shell).
    readonly property var execEntries: {
        const map = {};
        for (const entry of DesktopEntries.applications?.values ?? []) {
            const argv = entry?.command ?? [];
            if (!argv[0])
                continue;
            const item = {
                "entry": entry,
                "arg": argv.slice(1).find(a => !a.startsWith("%")) ?? ""
            };
            for (const key of [argv[0], argv[0].split("/").pop()])
                (map[key] = map[key] ?? []).push(item);
        }
        return map;
    }

    function execEntry(program, process) {
        const arg = (process?.fullCommand ?? "").split(" ")[1] ?? "";
        const items = execEntries[program] ?? [];
        return (items.find(i => i.arg === arg) ?? items.find(i => i.arg === ""))?.entry ?? null;
    }

    // Cached per process until the window list or installed apps change.
    readonly property var _appMemo: ({
            "entries": null,
            "toplevels": null,
            "windowIds": {},
            "cache": new Map(),
            "icons": new Map(),
            "iconIndex": null,
            "substitutions": null,
            "overrides": null,
            "processes": null,
            "byPid": new Map(),
            "shells": new Map(),
            "launchers": new Map()
        })

    // A window names its app more reliably than the process name does. Built on demand, so nothing runs while no process view is open.
    function windowAppId(pid) {
        const memo = _appMemo;
        const toplevels = CompositorService.sortedToplevels ?? [];
        if (memo.toplevels !== toplevels) {
            memo.toplevels = toplevels;
            memo.windowIds = {};
            for (const t of toplevels) {
                const windowPid = CompositorService.windowPid(t);
                if (windowPid > 0 && t?.appId && !memo.windowIds[windowPid])
                    memo.windowIds[windowPid] = t.appId;
            }
        }
        return memo.windowIds[pid];
    }

    Connections {
        target: DgopService
        function onPollingActiveChanged() {
            if (!DgopService.pollingActive) {
                _appMemo.cache = new Map();
                _appMemo.icons = new Map();
            }
        }
        function onAllProcessesChanged() {
            if (!DgopService.allProcesses?.length) {
                _appMemo.processes = null;
                _appMemo.byPid = new Map();
                _appMemo.shells = new Map();
                _appMemo.launchers = new Map();
            }
        }
    }

    function appEntry(process, extraKeys) {
        if (isLauncher(process))
            return isMergedRow(process) ? appEntry(_appMemo.shells.get(process.pid), extraKeys) : null;
        const windowId = windowAppId(process?.pid);
        const memo = _appMemo;
        if (memo.entries !== execEntries || memo.cache.size > 4000) {
            memo.entries = execEntries;
            memo.cache = new Map();
            memo.icons = new Map();
        }
        const key = [process?.pid, process?.executablePath, process?.fullCommand, windowId].concat(extraKeys ?? []).join("\n");
        if (!memo.cache.has(key))
            memo.cache.set(key, lookupAppEntry(process, windowId, extraKeys));
        const entry = memo.cache.get(key) ?? shellAppEntry(process);
        if (entry)
            memo.cache.set(key, entry);
        return entry;
    }

    function lookupAppEntry(process, windowId, extraKeys) {
        const exe = process?.executablePath ?? "";
        const keys = [windowId].concat(extraKeys ?? []);
        for (const key of keys) {
            const entry = key ? DesktopEntries.heuristicLookup(key) : null;
            if (entry)
                return entry;
        }
        return (exe && execEntry(exe, process)) || (process?.command ? DesktopEntries.heuristicLookup(process.command) : null) || execEntry(exe.split("/").pop(), process) || execEntry(process?.command ?? "", process);
    }

    // Apps built on dux-qt-runtime run "<binary> qs -p <runtime dir>/<app>-shell/..." from their launcher, often without a window.
    function isShellApp(process) {
        return /^\S+ qs -p \S+-shell\//.test(process?.fullCommand ?? "");
    }

    function indexProcesses() {
        const memo = _appMemo;
        const processes = DgopService.allProcesses ?? [];
        if (memo.processes === processes)
            return;
        memo.processes = processes;
        // A merged row's members map to it, since a process's parent can be any of them.
        memo.byPid = new Map([].concat(...processes.map(p => [p].concat(p.children).map(c => [c.pid, p]))));
        memo.shells = new Map();
        memo.launchers = new Map();
        // A qs counts only under its app's binary, not under whatever adopted it.
        const add = (shell, launcher) => {
            if (launcher && programName(launcher) === programName(shell)) {
                memo.shells.set(launcher.pid, shell);
                memo.launchers.set(shell.pid, launcher);
            }
        };
        for (const p of processes) {
            if (isShellApp(p))
                add(p, memo.byPid.get(p.ppid));
            // A merged row lists the app's qs among its members.
            for (const c of p.children) {
                if (isShellApp(c))
                    add(c, p.children.find(m => m.pid === c.ppid) ?? memo.byPid.get(c.ppid));
            }
        }
    }

    function isLauncher(process) {
        indexProcesses();
        return _appMemo.shells.has(process?.pid);
    }

    // A process joins its closest ancestor that resolves to an app, whatever it runs, so the app's helpers fold under it.
    // Another app keeps its own row, unless its entry is hidden (NoDisplay), which only names a helper.
    // Another user's process or the session (systemd, the compositor) ends the walk.
    function appGroups(processes) {
        indexProcesses();
        // Plain objects by pid: QV4's Map slows down past a few hundred keys.
        const roots = {}, entries = {}, groups = {};
        const rootOf = p => {
            if (!(p.pid in roots)) {
                // Claimed first: pids reused mid-sample can form a parent loop, which then ends here.
                roots[p.pid] = null;
                const session = ProcessActions.isSession(p);
                const parent = _appMemo.byPid.get(p.ppid);
                const up = !session && parent && parent !== p && parent.username === p.username ? rootOf(parent) : null;
                entries[p.pid] = !session && appEntry(p);
                roots[p.pid] = entries[p.pid] && (!up || entries[up.pid] !== entries[p.pid] && !entries[p.pid].noDisplay) ? p : up;
            }
            return roots[p.pid];
        };
        for (const p of processes) {
            const root = rootOf(p);
            if (root && root !== p)
                (groups[root.pid] = groups[root.pid] ?? []).push(p);
        }
        return processes.filter(p => (roots[p.pid] ?? p) === p).map(p => {
            const members = groups[p.pid];
            if (!members)
                return p;
            const row = Object.assign({}, p, {
                "children": [].concat(...[p].concat(members).map(m => m.children.length > 0 ? m.children : [m])).map(m => Object.assign({}, m, {
                        "memberOf": p.pid,
                        "key": p.pid + "/" + m.pid
                    }))
            });
            row.childCount = row.children.length - 1;
            for (const m of members) {
                for (const k of ["cpu", "memoryKB", "memoryPercent", "rssKB", "threads"])
                    row[k] = (row[k] ?? 0) + (m[k] ?? 0);
                for (const k of ["gpu", "gpuVideo", "vramKB", "gpuGttKB", "diskRead", "diskWrite", "connections", "localConnections", "netRx", "netTx"])
                    row[k] = row[k] === null || m[k] === null ? null : row[k] + m[k];
                row.gpuUnmonitored = row.gpuUnmonitored || m.gpuUnmonitored;
                row.netPartial = row.netPartial || m.netPartial;
                row.netAbsent = ["namespace", "udp", "uncounted", "unreadable"].find(r => r === row.netAbsent || r === m.netAbsent) ?? "";
                row.remotes = row.remotes.concat(m.remotes).slice(0, 32);
            }
            // Like dgop's merged rows: each member counts its busiest engine, unknown for one is unknown for all.
            for (const k of ["gpu", "gpuVideo"])
                row[k] = row[k] > 100 ? 100 : row[k];
            return row;
        });
    }

    function isMergedRow(process) {
        return process.memberOf === undefined && (process.childCount ?? 0) > 0;
    }

    // The app's qs runs next to its launcher under the app's name, so it gets marked as the UI.
    function displayName(process, entry) {
        indexProcesses();
        const name = entry?.name || (process?.command ?? "");
        return entry && _appMemo.launchers.has(process?.pid) ? I18n.tr("%1 (UI)", "process list row of an app's user interface process, %1 is the app name").arg(name) : name;
    }

    // An app's qs belongs to the desktop entry that runs its binary, whatever arguments that entry passes.
    // A miss isn't cached: it depends on which processes the current list holds.
    function shellAppEntry(process) {
        indexProcesses();
        const memo = _appMemo;
        const launcher = memo.launchers.get(process?.pid);
        const program = launcher ? programName(launcher) : "";
        return launcher ? execEntry(program, launcher) ?? execEntries[program]?.[0]?.entry ?? null : null;
    }

    function programName(process) {
        const path = process?.executablePath || (process?.fullCommand ?? "").split(" ")[0] || (process?.command ?? "");
        return path.replace(/ \(deleted\)$/, "").split("/").pop();
    }

    function programRow(program) {
        const name = program.toLowerCase();
        return ProcessIcons.PROGRAM_ICONS.find(r => r.programs.includes(name));
    }

    // Exact names only: the app id search behind Paths.getAppIcon matches parts of words, so "sh" finds any Exec line with "share" in it.
    // Theme lookups aren't exact for names with a dash: "start-hyprland" falls back to the unrelated "start" icon.
    function programIcon(program) {
        if (Paths.moddedAppId(program) !== program)
            return Paths.resolveIconPath(program);
        const name = program.toLowerCase();
        const row = programRow(program);
        const names = row ? row.icons ?? [] : name.includes("-") ? [] : [...new Set([program, name, name.replace(/[\d.]+$/, "")])];
        for (const candidate of names) {
            const icon = Paths.themedIconPath(candidate);
            if (icon)
                return icon;
        }
        return row?.logo ? Qt.resolvedUrl("../../assets/" + row.logo) : "";
    }

    function dropOverriddenIcons(before, after) {
        const memo = _appMemo;
        const ids = new Set([...Object.keys(before), ...Object.keys(after)].filter(id => before[id]?.icon !== after[id]?.icon));
        if (ids.size === 0)
            return;
        for (const key of [...memo.icons.keys()]) {
            if (ids.has(key.split("\n")[0]))
                memo.icons.delete(key);
        }
    }

    function ownIcon(process, entry) {
        const memo = _appMemo;
        const iconIndex = IconThemeService.revision;
        const substitutions = SettingsData.appIdSubstitutions;
        if (memo.iconIndex !== iconIndex || memo.substitutions !== substitutions) {
            memo.iconIndex = iconIndex;
            memo.substitutions = substitutions;
            memo.icons = new Map();
        }
        const overrides = SessionData.appOverrides;
        if (memo.overrides !== overrides) {
            dropOverriddenIcons(memo.overrides ?? {}, overrides);
            memo.overrides = overrides;
        }
        const program = programName(process);
        const command = process?.command ?? "";
        const key = [entry?.id, program, command].join("\n");
        if (!memo.icons.has(key))
            memo.icons.set(key, (entry ? Paths.getAppIcon(entry.id, entry) : "") || programIcon(command) || (program !== command ? programIcon(program) : ""));
        return memo.icons.get(key);
    }

    // A process without an icon of its own shows the one of its closest parent app that has one.
    function appIcon(process, entry) {
        indexProcesses();
        const memo = _appMemo;
        const app = entry ? null : memo.shells.get(process?.pid);
        let icon = ownIcon(process, entry ?? (app ? appEntry(app) : null));
        let parent = memo.byPid.get(process?.ppid);
        for (let depth = 0; !icon && parent && depth < 32; depth++) {
            const parentEntry = appEntry(parent);
            if (parentEntry)
                icon = ownIcon(parent, parentEntry);
            parent = memo.byPid.get(parent.ppid);
        }
        return icon;
    }

    FontMetrics {
        id: headerMetrics
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
        font.family: DCommon.Style.fontFor("ui")
    }

    // At least the data width, and room for the header label, the always-reserved sort arrow and the hover tint.
    readonly property var columnWidths: {
        const font = headerMetrics.font;
        const widths = {};
        for (const c of ProcessColumns.COLUMNS) {
            const header = Math.ceil(headerMetrics.advanceWidth(columnLabel(c.id))) + Theme.spacingXXS + font.pixelSize + Theme.spacingS + headerTintPadding;
            widths[c.id] = Math.max(Theme.fontSizeSmall * (c.width ?? 6), header);
        }
        return widths;
    }

    function columnWidth(id) {
        return columnWidths[id] ?? Theme.fontSizeSmall * 6;
    }

    function columnLabel(id) {
        switch (id) {
        case "cpu":
            return I18n.tr("CPU");
        case "memory":
            return I18n.tr("Memory");
        case "gpu":
            return I18n.tr("GPU");
        case "vram":
            return I18n.tr("VRAM", "GPU video memory");
        case "gpuVideo":
            return I18n.tr("Video", "process column: GPU video engine usage in percent");
        case "diskRead":
            return I18n.tr("Disk read", "disk read rate");
        case "diskWrite":
            return I18n.tr("Disk write", "disk write rate");
        case "netRx":
            return I18n.tr("Download", "process column: network download rate");
        case "netTx":
            return I18n.tr("Upload", "process column: network upload rate");
        case "status":
            return I18n.tr("Status");
        case "threads":
            return I18n.tr("Threads", "number of threads, CPU or process");
        case "nice":
            return I18n.tr("Priority", "process column: scheduling priority level");
        case "cpuTime":
            return I18n.tr("CPU time", "process column: total CPU time used");
        case "pid":
            return I18n.tr("PID");
        case "user":
            return I18n.tr("User");
        }
        return "";
    }

    function groupLabel(group) {
        switch (group) {
        case "disk":
            return I18n.tr("Disk");
        case "network":
            return I18n.tr("Network");
        }
        return "";
    }

    function statusLabel(letter) {
        switch (letter) {
        case "R":
            return I18n.tr("Running", "process state");
        case "S":
            return I18n.tr("Sleeping", "process state");
        case "D":
            return I18n.tr("Waiting", "process state: uninterruptible wait, usually for disk");
        case "Z":
            return I18n.tr("Zombie", "process state: exited, not yet reaped by its parent");
        case "T":
        case "t":
            return I18n.tr("Stopped", "process state");
        case "I":
            return I18n.tr("Idle", "process state");
        }
        return letter;
    }
}
