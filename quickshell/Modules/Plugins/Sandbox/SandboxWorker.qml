pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Sandbox
import qs.Common
import qs.Services
import "../../../Common/PluginGrants.js" as PluginGrants
import "../../../Common/PluginCommands.js" as PluginCommands
import "../../../Common/PluginApi.js" as PluginApi
import "../../../Common/PluginShared.js" as PluginShared

// One worker process, and the shell's side of everything it asks for. The plugins in it are
// its members, and they all have the same access: what arrives is checked against the
// worker's grants, whichever plugin it says it is from. Plugins in one worker can reach each
// other, so which plugins share one is decided by PluginPermissions.workerKey.
Scope {
    id: root

    readonly property var log: Log.scoped("PluginSandbox")

    required property string key
    // All the worker's plugins may reach, in PluginGrants' form. Null for plugins that may run
    // any command: they reach everything, and the shell does what they ask.
    required property var grants
    readonly property bool open: grants === null
    readonly property var granted: grants ?? []
    // The same as the user allowed it, by the names PluginPermissions has.
    required property var permissions
    // True if the grants are what the plugins' permissions come to, not a manifest's own
    // list. Then the shell's state is followed for what the plugins' code mentions.
    required property bool derived
    // { mounts, readPaths, writePaths, pathRoots, softwareRenderer, home, pluginDir, shared }
    required property var launch
    // Builds what a starting worker is told, and what it is told of one plugin.
    required property var contextProvider

    // Plugin id -> SandboxSession.
    property var members: ({})
    readonly property var memberIds: Object.keys(members)
    // The shell singletons the members' code mentions.
    readonly property var uses: {
        const out = [];
        for (const id in members) {
            for (const name of members[id].uses) {
                if (out.indexOf(name) === -1)
                    out.push(name);
            }
        }
        return out;
    }
    // Whether an address in a toast may be a link, which opens in the browser with whatever it
    // carries: only from a plugin that may reach the network itself.
    readonly property bool linked: open || PluginGrants.networkHosts(granted).length > 0
    // Whose worker this is, for what the shell shows in its name.
    readonly property string pluginName: memberIds.length === 1 ? members[memberIds[0]].pluginName : I18n.tr("Plugins", "name of a worker process that several plugins share")
    readonly property string label: memberIds.join(",")
    // Plugin id -> the stamp of the code the running worker loaded for it. Its engine keeps
    // what it loaded, also of a plugin that left.
    property var _loaded: ({})

    // The process runs for what a plugin does by itself, or while the shell shows or asks
    // something of one. Any other enabled plugin costs nothing until then.
    readonly property bool needed: Object.values(members).some(member => member.needed)
    onNeededChanged: _follow()

    readonly property alias sandbox: sandbox
    readonly property bool running: sandbox.running
    readonly property bool ready: sandbox.ready
    property string failure: ""
    property bool stopping: false
    property int restarts: 0

    readonly property int maxText: 256
    readonly property int maxStdout: 1024 * 1024
    readonly property int maxStderr: 64 * 1024
    readonly property int maxClipboard: 64 * 1024
    readonly property int maxValue: 64 * 1024
    readonly property int maxRunning: 4
    readonly property int maxProcesses: open ? 64 : 16

    property var _toastBucket: ({})
    property var _execBucket: ({})
    property var _processBucket: ({})
    property var _clipboardBucket: ({})
    property var _openBucket: ({})
    property var _fetchBucket: ({})
    property int _running: 0
    // Requests under way that the user was asked about and allowed.
    property int asked: 0
    property int _processes: 0
    // Command lines the worker's plugins tried to run and were refused, newest last. Shown
    // on a plugin's page: it is how one finds out which permission is missing.
    property var refused: []

    // The parts of the shell's side that have a file of their own.
    readonly property list<QtObject> brokers: [
        BrokerState {
            session: root
        },
        BrokerDbus {
            session: root
        },
        BrokerPickers {
            session: root
        },
        BrokerRequests {
            session: root
        },
        BrokerIdle {
            session: root
        },
        BrokerFiles {
            id: chosenFiles

            session: root
        }
    ]
    readonly property alias chosen: chosenFiles

    // What the worker is shown of the shell's services, as it is first told.
    function sharedSnapshot() {
        return brokers[0].snapshot();
    }

    function start() {
        failure = "";
        stopping = false;
        _loaded = ({});
        for (const id in members) {
            members[id].settingsError = "";
            _loaded[id] = members[id].stamp;
        }
        sandbox.context = contextProvider(root, null);
        sandbox.running = true;
    }

    function stop() {
        stopping = true;
        restartTimer.stop();
        restart.stop();
        sandbox.running = false;
    }

    function send(name, data) {
        if (sandbox.running)
            sandbox.send(name, data ?? null);
    }

    // A plugin joins, which starts the worker if this is the first that needs it. A running
    // worker is told about it, unless it has loaded other code for the plugin before: then it
    // starts afresh, for a plugin that was updated.
    function add(session) {
        const told = sandbox.running;
        const stale = session.pluginId in _loaded && _loaded[session.pluginId] !== session.stamp;
        members = Object.assign({}, members, {
            [session.pluginId]: session
        });
        if (!told)
            return;
        if (stale) {
            log.info("restarting the worker of", label, "for new code of", session.pluginId);
            restartSoon();
        } else {
            _loaded[session.pluginId] = session.stamp;
            send("plugin.add", contextProvider(root, session));
        }
    }

    function _follow() {
        if (!needed) {
            unneeded.restart();
            return;
        }
        unneeded.stop();
        if (!sandbox.running && !restartTimer.running)
            start();
    }

    function restartSoon() {
        if (sandbox.running)
            restart.start();
    }

    function remove(pluginId) {
        if (!(pluginId in members))
            return;
        const next = Object.assign({}, members);
        delete next[pluginId];
        members = next;
        send("plugin.remove", {
            plugin: pluginId
        });
    }

    // The member an instance id belongs to.
    function _owner(instanceId) {
        if (typeof instanceId !== "string")
            return null;
        for (const id in members) {
            if (Object.prototype.hasOwnProperty.call(members[id].instances, instanceId))
                return members[id];
        }
        return null;
    }

    function _member(pluginId) {
        return typeof pluginId === "string" && Object.prototype.hasOwnProperty.call(members, pluginId) ? members[pluginId] : null;
    }

    function _text(value, limit) {
        return typeof value === "string" ? value.slice(0, limit ?? maxText) : "";
    }

    function _color(value) {
        return typeof value === "string" && /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(value) ? value : "";
    }

    function _number(value, low, high, fallback) {
        return Number.isFinite(value) ? Math.max(low, Math.min(high, value)) : fallback;
    }

    function _sized(value) {
        try {
            const text = JSON.stringify(value);
            return text !== undefined && text.length <= maxValue;
        } catch (e) {
            return false;
        }
    }

    function _toast(data) {
        if (!PluginGrants.takeToken(_toastBucket, Date.now(), 6, 3))
            return;
        // Under the name of the plugin the worker says it is from. Plugins of one worker reach
        // the same, so which of them it was is theirs to say; that it was one is not.
        const from = _member(data?.plugin)?.pluginName ?? (memberIds.length === 1 ? pluginName : I18n.tr("Plugin", "who a toast is from when a plugin's worker does not say which plugin"));
        const message = from + ": " + _text(data?.message, 200);
        const details = linked ? _text(data?.details, 500) : PluginGrants.withoutLinks(_text(data?.details, 500));
        const category = "plugin-" + key;
        switch (data?.level) {
        case "error":
            ToastService.showError(message, details, "", category);
            return;
        case "warning":
            ToastService.showWarning(message, details, "", category);
            return;
        }
        ToastService.showInfo(message, details, "", category);
    }

    // A path a plugin names fits what it may reach as it is written. It may still be a link
    // to somewhere else, and where it leads is what a command would open: `then` runs if
    // every path leads into what the plugin may reach, with links followed.
    function _withinRoots(request, paths, then) {
        const checked = (paths ?? []).filter(path => typeof path === "string");
        if (checked.length === 0) {
            then();
            return;
        }
        const roots = launch.pathRoots;
        request.hold();
        Proc.runCommand(null, ["realpath", "-m", "--"].concat(roots, checked), (output, exitCode) => {
            if (!request.pending)
                return;
            const lines = String(output ?? "").split("\n").filter(line => line.length > 0);
            const real = lines.slice(roots.length);
            const within = path => lines.slice(0, roots.length).some(root => PluginGrants.isBeneath(path, root));
            if (exitCode !== 0 || lines.length !== roots.length + checked.length || !real.every(within)) {
                request.fail("a path leads out of what the plugin may reach");
                return;
            }
            then();
        }, 0);
    }

    function _exec(request) {
        const grant = PluginGrants.findExec(granted, request.args?.id);
        if (!grant) {
            request.fail("no exec grant named '" + _text(String(request.args?.id), 64) + "'");
            return;
        }
        const built = PluginGrants.buildArgv(grant, request.args?.args, launch.pathRoots);
        if (built.error) {
            request.fail(built.error);
            return;
        }
        if (!linked && PluginCommands.linksOut(built.argv)) {
            request.fail("a link needs a network grant");
            return;
        }
        if (_running >= maxRunning || !PluginGrants.takeToken(_execBucket, Date.now(), 600, 20)) {
            request.fail("too many commands");
            return;
        }
        // The shell's own dms, whatever "dms" is on the PATH.
        if (built.argv[0] === "dms")
            built.argv[0] = Proc.dmsBin;
        request.hold();
        _running++;
        request.pendingChanged.connect(() => root._running--);
        _withinRoots(request, built.paths, () => {
            runner.createObject(root, {
                request: request,
                command: built.argv,
                timeout: grant.timeout
            });
        });
    }

    // Why it may not be copied, or "". `request` is answered with `answer` once it is on the
    // clipboard: a plugin may paste it next.
    function _copyText(text, request, answer) {
        if (!open && !PluginGrants.clipboardAllowed(granted, "write"))
            return "no clipboard grant";
        if (typeof text !== "string" || text.length > maxClipboard)
            return "not text that fits the clipboard limit";
        if (!PluginGrants.takeToken(_clipboardBucket, Date.now(), 120, 20))
            return "too many clipboard requests";
        if (!copies(_keys.test(text)))
            return "not while it pastes";
        request?.hold();
        Proc.runCommand(null, [Proc.dmsBin, "cl", "copy", "--", text], (output, exitCode) => {
            if (!request?.pending)
                return;
            if (exitCode === 0)
                request.reply(answer ?? null);
            else
                request.fail("not copied");
        }, 0);
        return "";
    }

    // Something the plugins put on the clipboard. With more than one line, or a character that is
    // a key, pasting it may run it: so nothing like that is copied while it pastes, and the user
    // is asked before it is pasted.
    readonly property var _keys: /[\x00-\x08\x0a-\x1f\x7f]/
    property bool _copiedKeys: false
    property real _pasted: 0

    function copies(keys) {
        if (keys && !open && Date.now() - _pasted < 1000)
            return false;
        _copiedKeys = keys;
        return true;
    }

    function _copy(request) {
        const error = _copyText(request.args?.text, request);
        if (error)
            request.fail(error);
    }

    function _paste(request, extra) {
        if (!open && !extra && !PluginGrants.clipboardAllowed(granted, "read")) {
            ask(request, derived ? {
                permission: "clipboard_read"
            } : null, () => _paste(request, "clipboard_read"), () => request.fail("no grant to read the clipboard"));
            return;
        }
        if (!PluginGrants.takeToken(_clipboardBucket, Date.now(), 120, 20)) {
            request.fail("too many clipboard requests");
            return;
        }
        request.hold();
        Proc.runCommand(null, [Proc.dmsBin, "cl", "paste"], (output, exitCode) => {
            if (!request.pending)
                return;
            if (exitCode !== 0)
                request.fail("the clipboard could not be read");
            else
                request.reply({
                    text: String(output ?? "").slice(0, maxClipboard)
                });
        }, 0);
    }

    // The plugin a request is from. In a worker of several that is what the worker says, by
    // name or by the files the code is in, and "" if it does not. It is asked for in that
    // plugin's name and allowed to that plugin, which then has a worker of its own: another
    // plugin that speaks for it gets nothing by it.
    function _asker(args) {
        if (memberIds.length === 1)
            return memberIds[0];
        if (_member(args?.plugin))
            return args.plugin;
        for (const file of Array.isArray(args?.files) ? args.files.slice(0, 16) : []) {
            if (typeof file !== "string" || !file.startsWith("file:///"))
                continue;
            let path = file.substring(7).replace(/[?#].*$/, "");
            try {
                path = decodeURIComponent(path);
            } catch (e) {}
            const id = memberIds.find(id => PluginGrants.isBeneath(path, members[id].codeDir));
            if (id)
                return id;
        }
        return "";
    }

    // Has the user asked for what a request is missing, and does it or refuses it. `need` is
    // PluginService.askAccess()'s, or null if there is nothing to ask for. In a worker that
    // plugins share it is not done, as it may be another plugin's than the one the user was
    // asked about: that one does it again once it is started with what it was allowed. `told`
    // is for a request that only wants the answer.
    function ask(request, need, then, refuse, told) {
        const asker = need ? _asker(request.args) : "";
        if (!asker) {
            refuse();
            return;
        }
        request.hold();
        PluginService.askAccess(asker, need, allowed => {
            if (!request.pending)
                return;
            if (!allowed) {
                refuse();
            } else if (told) {
                told();
            } else if (launch.shared) {
                request.fail("allowed: the plugin is started again with it");
            } else {
                then();
                if (!request.pending)
                    return;
                asked++;
                request.pendingChanged.connect(() => root.asked--);
            }
        }, launch.shared ? key : "");
    }

    function _refuse(request, command, reason) {
        const line = command.map(arg => root._text(String(arg), 120)).join(" ").slice(0, 400);
        if (refused.indexOf(line) === -1) {
            log.warn(label, "was refused a command:", line, "-", reason);
            refused = refused.concat([line]).slice(-8);
        }
        request.fail(reason);
    }

    // `free` is for a program that may outlast the worker when the plugin starts it detached:
    // what opens a browser, and what the user gave the plugin full access for. Any other is
    // still the worker's to answer for: it counts, ends after a while, and ends with it. With
    // `unread` the program gets nothing the plugin writes to it.
    // `files` are the arguments that are files as the plugin sees them, which the runtime opens in
    // its place.
    function _spawn(request, argv, environment, cwd, timeout, free, unread, files) {
        const detached = request.args.detached === true;
        if ((!detached && _processes >= maxProcesses) || !PluginGrants.takeToken(_processBucket, Date.now(), 600, 40)) {
            request.fail("too many commands");
            return;
        }
        // The shell's own dms, whatever "dms" is on the PATH.
        if (argv[0] === "dms")
            argv[0] = Proc.dmsBin;
        request.spawn({
            command: argv,
            environment: environment,
            workingDirectory: cwd,
            timeout: detached && !free ? timeout || 60000 : timeout,
            detached: detached,
            tracked: detached && !free,
            input: unread !== true,
            files: files ?? []
        });
        if (detached || !request.pending)
            return;
        _processes++;
        request.pendingChanged.connect(() => root._processes--);
    }

    // A Process or execDetached of the plugin's, which the shell runs for it. For a plugin with
    // grants it runs if an exec grant fits the command line, and what runs is the command line
    // rebuilt from that grant.
    // `extra` is a permission the user just allowed, which the worker does not have yet.
    function _process(request, extra) {
        const args = request.args ?? {};
        const command = Array.isArray(args.command) ? args.command : [];
        if (command.length === 0 || command.some(arg => typeof arg !== "string")) {
            request.fail("not a command line");
            return;
        }
        if (open) {
            _spawn(request, command.slice(), args.environment && typeof args.environment === "object" ? args.environment : ({}), typeof args.workingDirectory === "string" ? args.workingDirectory : "", 0, true);
            return;
        }
        if (chosen.carry(request, command))
            return;
        // A toast by way of the shell's IPC is a toast of the plugin's like its others.
        const toast = PluginCommands.toast(command);
        if (toast && derived) {
            _toast(toast);
            request.reply({
                exitCode: 0
            });
            return;
        }
        // By where the shell finds it: a file of the plugin's has another path there.
        const wallpaper = PluginCommands.wallpaper(command);
        if (wallpaper && derived) {
            brokers[0].setWallpaper(request, wallpaper);
            return;
        }
        const clipboard = PluginGrants.clipboardCommand(command);
        if (clipboard?.mode === "write" && clipboard.text !== undefined) {
            const error = _copyText(clipboard.text, request, {
                exitCode: 0
            });
            if (error)
                _refuse(request, command, error);
            return;
        }
        // One the user allowed as it is.
        if (memberIds.length === 1 && PluginService.commandAllowed(memberIds[0], command)) {
            _runAsked(request, command);
            return;
        }
        // The clipboard's own commands run for a plugin with the clipboard grant.
        let match = null;
        if (clipboard?.mode === "read" && (extra === "clipboard_read" || PluginGrants.clipboardAllowed(granted, "read")))
            match = {
                argv: clipboard.argv,
                grant: null
            };
        else if (clipboard?.url !== undefined && PluginGrants.clipboardAllowed(granted, "write") && !PluginGrants.checkUrl(extra === "network" ? everyHost : granted, clipboard.url).error && copies(true))
            match = {
                argv: clipboard.argv,
                grant: null
            };
        else
            match = PluginGrants.matchArgv(granted, command, launch.pathRoots);
        if (match.error) {
            _judge(request, command, match.error, extra);
            return;
        }
        if (!linked && match.grant && PluginCommands.linksOut(match.argv)) {
            _refuse(request, command, "a link needs a network grant");
            return;
        }
        // The directory it runs in is a path of the plugin's naming too.
        const cwd = PluginGrants.isCleanPath(args.workingDirectory) && launch.pathRoots.some(path => PluginGrants.isBeneath(args.workingDirectory, path)) ? args.workingDirectory : "";
        _withinRoots(request, (match.paths ?? []).concat(cwd ? [cwd] : []), () => {
            _spawn(request, match.argv.slice(), match.grant ? PluginGrants.allowedEnv(match.grant, args.environment) : ({}), cwd || launch.pluginDir, match.grant?.timeoutSet ? match.grant.timeout : 0, !!match.grant && PluginGrants.execIsBroad(match.grant));
        });
    }

    // A command line that no grant is for: what the plugin's permissions say about it, which is
    // the same for one from a script of the plugin's. It runs as it is written, with nothing of
    // the plugin's environment. The clipboard's run as the shell writes them or not at all.
    function _judge(request, command, error, extra) {
        const refuse = () => _refuse(request, command, derived ? "the plugin may not run this on this computer" : error);
        const verdict = PluginCommands.judge(command, derived ? _access(extra) : {}, derived ? permissions.concat(extra ? [extra] : []) : [], "screenshot_" + Qt.formatDateTime(new Date(), "yyyy-MM-dd_hh-mm-ss"));
        // A manifest's own list is all there is to such a plugin: past it, one line at a time.
        if (!derived) {
            const readable = verdict.ask && !PluginGrants.clipboardCommand(command) && PluginCommands.commandText(command).length <= PluginCommands.MAX_ASKED;
            ask(request, readable ? {
                command: command
            } : null, () => _runAsked(request, command), refuse);
            return;
        }
        if (verdict.run && !PluginGrants.clipboardCommand(command)) {
            if (verdict.opens && !PluginGrants.takeToken(_openBucket, Date.now(), 6, 3)) {
                request.fail("too many pages opened");
                return;
            }
            if (verdict.pastes) {
                if (_copiedKeys) {
                    ask(request, {
                        command: command
                    }, () => _runAsked(request, command), refuse);
                    return;
                }
                _pasted = Date.now();
            }
            // What it is given as input was not looked at.
            if (PluginCommands.copiesInput(command) && !copies(true)) {
                request.fail("not while it pastes");
                return;
            }
            if (PluginCommands.choosesFiles(verdict.command) && !verdict.any) {
                _choose(request, verdict.command);
                return;
            }
            const run = () => _spawn(request, _named(verdict.command), ({}), "", 0, verdict.free, !verdict.input, verdict.any ? _ownFiles(command) : verdict.files);
            if (!verdict.folder) {
                run();
                return;
            }
            request.hold();
            PluginSandboxService.lookAt([verdict.folder], found => {
                if (!request.pending)
                    return;
                if (found[verdict.folder]?.folder)
                    run();
                else
                    _refuse(request, command, "not a folder");
            });
            return;
        }
        if (extra || !verdict.ask)
            refuse();
        else if (verdict.ask.command)
            ask(request, verdict.ask, () => _runAsked(request, command), refuse);
        else
            ask(request, verdict.ask, () => _process(request, verdict.ask.permission), refuse);
    }

    function _named(command) {
        return [PluginCommands.programName(command[0])].concat(command.slice(1));
    }

    // The arguments that are files of the plugin's own, which the program finds nowhere under
    // that name: those of its private home and of its /tmp.
    function _ownFiles(command) {
        if (!launch.home)
            return [];
        const out = [];
        command.forEach((arg, i) => {
            const from = /^--?[A-Za-z][A-Za-z-]*=\//.test(arg) ? arg.indexOf("=") + 1 : 0;
            const path = arg.substring(from);
            if (i > 0 && path.startsWith("/") && (path.startsWith("/tmp/") || PluginShared.hostPath(path, launch.home, Paths.strip(Paths.home), launch.readPaths.concat(launch.writePaths)) === launch.home + path.substring(Paths.strip(Paths.home).length)))
                out.push({
                    arg: i,
                    from: from,
                    mode: "path"
                });
        });
        return out;
    }

    // Has the user choose files in a dialog of another program's, which is allowing those to the
    // plugin as in the shell's own.
    function _choose(request, command) {
        const dialog = PluginCommands.fileDialog(command);
        request.hold();
        Proc.runCommand(null, _named(dialog.command), (output, exitCode) => {
            if (!request.pending)
                return;
            const paths = exitCode === 0 ? dialog.paths(String(output ?? "").slice(0, maxValue)) : [];
            chosen.give(request, paths, dialog.saving, given => _spawn(request, given.length > 0 ? ["printf", "%s\n", given.join(dialog.separator)] : ["false"], ({}), "", 0, false, true));
        }, 0, Proc.noTimeout);
    }

    readonly property var everyHost: [
        {
            kind: "network",
            hosts: ["*"]
        }
    ]

    // What PluginCommands' rules ask about the plugins, with one permission more.
    function _access(extra) {
        const has = kind => granted.some(grant => grant.kind === kind);
        const out = {
            network: PluginGrants.networkHosts(granted).length > 0 || extra === "local_network",
            localNetwork: launch.network === true,
            clipboardRead: PluginGrants.clipboardAllowed(granted, "read"),
            microphone: has("microphone"),
            compositor: has("compositor"),
            processes: permissions.indexOf("processes") !== -1
        };
        if (PluginCommands.ACCESS[extra])
            out[PluginCommands.ACCESS[extra]] = true;
        return out;
    }

    // The line is all the user saw of it, so it is all the program is told.
    function _runAsked(request, command) {
        _spawn(request, _named(command), ({}), "", 0, false, true, _ownFiles(command));
    }

    function _requestPermission(request) {
        const name = request.args?.permission;
        const reply = granted => request.reply({
                granted: granted
            });
        if (open || typeof name !== "string" || !_member(request.args?.plugin))
            reply(open);
        else
            ask(request, {
                permission: name
            }, null, () => reply(false), () => reply(true));
    }

    function _fetch(request, extra) {
        const args = request.args ?? {};
        const checked = PluginGrants.checkUrl(extra ? everyHost : granted, args.url);
        if (checked.error && !extra && derived && !open && PluginGrants.networkHosts(granted).length === 0 && !PluginGrants.checkUrl(everyHost, args.url).error) {
            ask(request, {
                permission: "network"
            }, () => _fetch(request, "network"), () => request.fail(checked.error));
            return;
        }
        if (checked.error) {
            request.fail(checked.error);
            return;
        }
        if (!PluginGrants.takeToken(_fetchBucket, Date.now(), 60, 10)) {
            request.fail("too many requests");
            return;
        }
        request.hold();
        DMSService.sendRequest("plugins.fetch", {
            url: args.url,
            method: _text(args.method, 8) || "GET",
            headers: args.headers && typeof args.headers === "object" ? args.headers : {},
            body: typeof args.body === "string" ? args.body : "",
            hosts: checked.hosts
        }, response => {
            if (!request.pending)
                return;
            if (response.error)
                request.fail(String(response.error));
            else
                request.reply(response.result);
        }, 20000);
    }

    Component {
        id: mark

        SandboxMark {
            text: root.memberIds.length === 1 ? I18n.tr("Plugin: %1", "label on a window of a plugin's that takes the keyboard, %1 is the plugin name").arg(root.pluginName) : I18n.tr("Plugin", "label on a window of a plugin's that takes the keyboard")
        }
    }

    Sandbox {
        id: sandbox

        objectName: root.key
        entry: "/app/shell.qml"
        mounts: root.launch.mounts
        readPaths: root.launch.readPaths
        writePaths: root.launch.writePaths
        devicePaths: root.launch.devicePaths
        softwareRenderer: root.launch.softwareRenderer
        home: root.launch.home
        hostProcesses: true
        hostPrograms: root.launch.hostPrograms
        ipcTargets: true
        layerSurfaces: root.launch.windows === true
        // A plugin that runs what it likes has nothing to gain from a window that looks like
        // the shell's.
        layerMark: root.open ? null : mark
        // Nothing of a plugin's covers what the user is asked, or moves under their pointer.
        windowsHidden: !root.open && PluginService.asking
        reservedIpcTargets: PluginApi.IPC_TARGETS
        network: root.launch.network
        networkHosts: root.launch.networkHosts
        memoryLimit: root.launch.shared ? 2048 : 512

        onClipboardCopied: text => root._copyText(text)

        onRequest: request => {
            switch (request.name) {
            case "process":
                root._process(request);
                return;
            case "exec":
                root._exec(request);
                return;
            case "clipboard.copy":
                root._copy(request);
                return;
            case "clipboard.read":
                root._paste(request);
                return;
            case "fetch":
                root._fetch(request);
                return;
            case "permission.request":
                root._requestPermission(request);
                return;
            case "settings.set":
            case "state.set":
            case "state.remove":
            case "builtin.set":
                {
                    const member = root._member(request.args?.plugin);
                    if (member)
                        member.store(request);
                    else
                        request.fail("not a plugin of this worker");
                    return;
                }
            }
            for (const broker of root.brokers) {
                if (broker.handle(request))
                    return;
            }
            request.fail("unknown request");
        }

        onMessage: (name, data) => {
            if (name === "toast") {
                root._toast(data);
                return;
            }
            if (name.startsWith("instance.")) {
                root._owner(data?.id)?.told(name, data);
                return;
            }
            const member = root._member(data?.plugin);
            if (member) {
                member.told(name, data);
                return;
            }
            for (const broker of root.brokers) {
                if (broker.message(name, data))
                    return;
            }
        }

        // A worker that keeps dying is left stopped; one that died once gets another go.
        onExited: {
            for (const id in root.members)
                root.members[id].instanceStates = ({});
            if (root.stopping)
                return;
            root.log.warn("the worker of", root.label, "stopped:", sandbox.error);
            if (root.restarts >= 3) {
                root.failure = sandbox.error || "the plugin stopped";
                for (const member of Object.values(root.members))
                    member.failed(root.failure);
                return;
            }
            if (!root.needed)
                return;
            root.restarts++;
            restartTimer.interval = 1000 * Math.pow(5, root.restarts - 1);
            restartTimer.start();
        }

        onReadyChanged: {
            if (ready)
                calmTimer.restart();
        }
    }

    // Starts the worker again on purpose. Several plugins that come back at once, as after
    // an update of them all, make one restart.
    Timer {
        id: restart

        interval: 200
        onTriggered: {
            if (root.stopping)
                return;
            sandbox.running = false;
            for (const id in root.members)
                root.members[id].instanceStates = ({});
            root.start();
        }
    }

    // Not at once: what is closed is often opened again, and what a plugin was still running
    // for something it showed gets to finish.
    Timer {
        id: unneeded
        interval: 60000
        onTriggered: root.stop()
    }

    Timer {
        id: restartTimer
        onTriggered: root.start()
    }

    // Ten minutes without a crash and earlier ones no longer count.
    Timer {
        id: calmTimer
        interval: 600000
        onTriggered: root.restarts = 0
    }

    Component {
        id: runner

        Process {
            id: proc

            required property var request
            required property int timeout
            property string out: ""
            property string err: ""
            property bool truncated: false
            property bool timedOut: false
            property bool done: false

            running: true

            function finish(exitCode) {
                if (done)
                    return;
                done = true;
                if (request.pending)
                    request.reply({
                        exitCode: exitCode,
                        stdout: out,
                        stderr: err,
                        timedOut: timedOut,
                        truncated: truncated
                    });
                destroy();
            }

            stdout: SplitParser {
                splitMarker: ""
                onRead: data => {
                    if (proc.out.length + data.length > root.maxStdout) {
                        proc.out += data.slice(0, root.maxStdout - proc.out.length);
                        proc.truncated = true;
                        proc.running = false;
                        return;
                    }
                    proc.out += data;
                }
            }

            stderr: SplitParser {
                splitMarker: ""
                onRead: data => {
                    if (proc.err.length < root.maxStderr)
                        proc.err += data.slice(0, root.maxStderr - proc.err.length);
                }
            }

            property bool ran: false
            // Nobody waits for it any more: the worker is gone.
            readonly property bool wanted: request?.pending ?? false

            onWantedChanged: {
                if (wanted || done)
                    return;
                done = true;
                running = false;
                destroy();
            }
            onStarted: ran = true
            onRunningChanged: {
                if (!running && !ran)
                    finish(127);
            }
            onExited: exitCode => finish(exitCode)

            property Timer deadline: Timer {
                interval: proc.timeout
                running: true
                onTriggered: {
                    proc.timedOut = true;
                    proc.running = false;
                    proc.finish(124);
                }
            }
        }
    }

    Component.onDestruction: sandbox.running = false
}
