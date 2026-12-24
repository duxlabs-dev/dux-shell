pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../../../Common/PluginGrants.js" as PluginGrants
import "../../../Common/PluginPermissions.js" as PluginPermissions
import "../../../Common/PluginShared.js" as PluginShared

// What the shell's services know, for the plugins of one worker, and the calls they may make
// on them. A plugin whose manifest lists grants gets what its state grants name. Any other
// gets the services its code mentions, so nothing is watched for plugins that use none.
QtObject {
    id: root

    // The SandboxWorker this works for.
    required property var session

    // The state names the plugins may use: every one where their access is what their
    // permissions come to, the ones a manifest's own state grants name otherwise. "own" is
    // what every plugin is shown about itself, and "dbus" is for one that may make D-Bus calls.
    readonly property var allowed: (session.open ? PluginGrants.STATE_NAMES : PluginGrants.STATE_NAMES.filter(name => PluginGrants.stateAllowed(root.session.granted, name))).concat(["own"], session.open || session.granted.some(grant => grant.kind === "dbus") ? ["dbus"] : [])
    // Followed only for code that mentions the service, where the shell knows what the code
    // mentions.
    readonly property bool byUse: session.open || session.derived
    // The ones that are followed for it.
    readonly property var names: byUse ? allowed.filter(name => PluginShared.services([name]).some(service => root.session.uses.indexOf(service) !== -1)) : allowed
    readonly property string nameList: names.join(",")
    // What the tables' functions are given of the shell: its screens and the worker's plugins.
    readonly property var context: ({
            screens: Quickshell.screens,
            plugins: session.memberIds,
            open: session.open
        })
    // What the worker holds of the shell's services until it lets go: [{ service, release, args }].
    property var held: []
    readonly property int maxHeld: 64
    // True once the worker was told what there is: from then on it is told what changes.
    property bool told: false
    // Service name -> the object following it. Made when the worker is first told.
    property var watchers: null
    // What changed since the worker was last told: service name -> true.
    property var changed: ({})
    property var disconnects: []
    property var callBucket: ({})
    property bool holdsWeather: false

    // The shell's own singleton by its name. Each is only made when a plugin was granted it.
    function singleton(service) {
        switch (service) {
        case "AudioService":
            return AudioService;
        case "BatteryService":
            return BatteryService;
        case "BlurService":
            return BlurService;
        case "CompositorService":
            return CompositorService;
        case "DisplayService":
            return DisplayService;
        case "DMSService":
            return DMSService;
        case "DMSNetworkService":
            return DMSNetworkService;
        case "IdleService":
            return IdleService;
        case "MprisController":
            return MprisController;
        case "NetworkService":
            return NetworkService;
        case "SessionData":
            return SessionData;
        case "SessionService":
            return SessionService;
        case "NiriService":
            return NiriService;
        case "DgopService":
            return DgopService;
        case "UserInfoService":
            return UserInfoService;
        case "SettingsData":
            return SettingsData;
        case "WeatherService":
            return WeatherService;
        }
        return null;
    }

    function watch() {
        const made = {};
        for (const service of PluginShared.services(names)) {
            const target = singleton(service);
            made[service] = watcher.createObject(root, {
                service: service,
                target: target
            });
            for (const name of PluginShared.signals(service, names)) {
                // What changed with the signal goes first: its handlers read the new values.
                const forward = function (...args) {
                    root.throttle.stop();
                    root.flush();
                    root.session.send("shared.signal", {
                        service: service,
                        signal: name,
                        args: PluginShared.plainArguments(args)
                    });
                };
                target[name].connect(forward);
                disconnects.push(() => target[name].disconnect(forward));
            }
        }
        // The weather is only kept current for someone who shows it.
        if (names.indexOf("weather") !== -1 && (!byUse || session.uses.indexOf("WeatherService") !== -1)) {
            WeatherService.addRef();
            holdsWeather = true;
        }
        watchers = made;
    }

    function unwatch() {
        for (const disconnect of disconnects)
            disconnect();
        disconnects = [];
        for (const service in watchers ?? {})
            watchers[service].destroy();
        watchers = null;
        if (holdsWeather)
            WeatherService.removeRef();
        holdsWeather = false;
    }

    // Lets go of everything the worker held, for a worker that stopped without doing so.
    function releaseHeld() {
        const all = held;
        held = [];
        for (const entry of all) {
            try {
                singleton(entry.service)[entry.release](...entry.args);
            } catch (e) {
                session.log.warn("could not release", entry.service, entry.release, e);
            }
        }
    }

    // Where the shell finds a picture a worker names, if the worker has it.
    function image(path) {
        const launch = session.launch;
        return PluginShared.hostPath(path, launch.home ?? "", Paths.strip(Paths.home), (launch.readPaths ?? []).concat(launch.writePaths ?? []));
    }

    readonly property var resolve: ({
            plugin: id => root.session.open || root.session.memberIds.indexOf(id) !== -1 ? id : null,
            instance: id => SettingsData.widgetInstanceListKeys.some(key => (SettingsData[key] ?? []).some(instance => instance?.id === id && (root.session.open || root.session.memberIds.indexOf(instance.widgetType) !== -1))) ? id : null,
            entry: id => DesktopEntries.byId(id) ?? null,
            image: path => root.image(path)
        })

    // A plugin that joined or left the worker changes what is followed for it.
    onNameListChanged: {
        if (!told)
            return;
        unwatch();
        const all = snapshot();
        for (const service in all)
            session.send("shared", {
                name: service,
                data: all[service]
            });
    }

    // Service name -> { property: value } for everything the plugin's state grants cover.
    function snapshot() {
        const out = {};
        told = true;
        for (const service in PluginShared.OPEN)
            out[service] = PluginShared.pick(singleton(service), PluginShared.OPEN[service]);
        if (names.length === 0)
            return out;
        if (!watchers)
            watch();
        for (const service in watchers)
            out[service] = Object.assign({}, out[service], watchers[service].data);
        changed = ({});
        return out;
    }

    function flush() {
        const services = Object.keys(changed);
        changed = ({});
        for (const service of services.filter(service => watchers && service in watchers))
            session.send("shared", {
                name: service,
                data: Object.assign(PluginShared.pick(singleton(service), PluginShared.OPEN[service] ?? []), watchers[service].data)
            });
    }

    // True if the request was one of this broker's, answered or held.
    function handle(request) {
        if (request.name !== "service.call")
            return false;
        const service = request.args?.service;
        const method = request.args?.method;
        const checked = names => typeof service === "string" ? PluginShared.callArguments(service, method, request.args.args, names, resolve) : null;
        const asks = session.derived && !session.open;
        const args = checked(allowed) ?? (asks ? checked(PluginPermissions.GUARDED_STATE) : null);
        if (!args) {
            request.fail("not a call this plugin can make, with these arguments");
            return true;
        }
        // Following what a service knows is not yet doing all that it can.
        const guard = checked(allowed) ? PluginPermissions.guardOf(service, method) : PluginShared.stateOf(service, method);
        // A manifest's own list has the state of the windows and nothing for controlling them.
        if (!asks && !session.open && guard === "compositor") {
            request.fail("the plugin may not do this");
            return true;
        }
        if (asks && guard && !session.granted.some(grant => grant.kind === guard)) {
            session.ask(request, {
                permission: guard
            }, () => _allowed(request, service, method, args), () => request.fail("the plugin may not do this"));
            return true;
        }
        _allowed(request, service, method, args);
        return true;
    }

    // Why the shell does not keep one more thing for a desktop widget, or "".
    function _overfull(method, args) {
        if (method === "updateDesktopWidgetInstanceConfig")
            return PluginGrants.overfull((SettingsData.desktopWidgetInstances ?? []).find(widget => widget.id === args[0])?.config, args[1], 512, 512 * 1024);
        if (method === "updateDesktopWidgetInstancePosition") {
            const kept = SessionData.desktopWidgetInstancePositions[args[0]];
            return PluginGrants.overfull(kept, {
                [args[1]]: Object.assign({}, kept?.[args[1]], args[2])
            }, 64, 64 * 1024);
        }
        return "";
    }

    function _allowed(request, service, method, args) {
        if (!session.open && method === "updateDesktopWidgetInstanceConfig" && PluginShared.PLACEMENT_KEYS.some(key => Object.prototype.hasOwnProperty.call(args[1] ?? {}, key))) {
            request.fail("where a widget is shown is the user's to set");
            return;
        }
        if (!PluginGrants.takeToken(callBucket, Date.now(), 120, 20)) {
            request.fail("too many calls");
            return;
        }
        if (!session.open) {
            const full = _overfull(method, args);
            if (full) {
                request.fail(full);
                return;
            }
        }
        const picture = session.open ? -1 : PluginShared.pictureArgument(service, method);
        if (picture !== -1 && args[picture]) {
            const launch = session.launch;
            const roots = [launch.home].concat(launch.readPaths ?? [], launch.writePaths ?? []).filter(Boolean);
            request.hold();
            Proc.runCommand(null, PluginGrants.resolveCommand(roots, [args[picture]]), output => {
                if (!request.pending)
                    return;
                args[picture] = PluginGrants.resolved(output, roots, [args[picture]])[args[picture]];
                if (args[picture])
                    root.call(request, service, method, args);
                else
                    request.fail("not a picture the plugin has");
            }, 0);
            return;
        }
        call(request, service, method, args);
    }

    function call(request, service, method, args) {
        // A worker lets go only of what it holds: the shell's own holds are not its to drop.
        const ref = PluginShared.refOf(service, method, allowed);
        const key = JSON.stringify(args);
        const index = ref?.releases ? held.findIndex(entry => entry.service === service && entry.release === method && JSON.stringify(entry.args) === key) : -1;
        if (ref && (ref.releases ? index === -1 : held.length >= maxHeld)) {
            request.fail(ref.releases ? "nothing to let go of" : "too much held");
            return;
        }
        try {
            if (PluginShared.invoke(service, singleton(service), method, args) === false) {
                request.fail("nothing to make the call on");
                return;
            }
        } catch (e) {
            request.fail("the call failed");
            return;
        }
        if (ref?.releases)
            held = held.filter((entry, i) => i !== index);
        else if (ref)
            held = held.concat([
                {
                    service: service,
                    release: ref.release,
                    args: args
                }
            ]);
        request.reply();
    }

    // True if the message was one of this broker's.
    function message(name, data) {
        if (name !== "toast.dismiss")
            return false;
        // The worker's toasts are all shown under one category, which is the worker's.
        ToastService.dismissCategory("plugin-" + session.key);
        return true;
    }

    readonly property Timer throttle: Timer {
        interval: 100
        onTriggered: root.flush()
    }

    readonly property Component watcher: Component {
        QtObject {
            required property string service
            required property var target
            readonly property var data: PluginShared.read(service, target, root.names, root.context)

            onDataChanged: {
                root.changed[service] = true;
                root.throttle.start();
            }
        }
    }

    // A worker that stops takes what it held with it.
    readonly property Connections stopped: Connections {
        target: root.session.sandbox

        function onRunningChanged() {
            if (root.session.sandbox.running)
                return;
            root.releaseHeld();
            root.unwatch();
            root.told = false;
        }
    }

    Component.onDestruction: {
        releaseHeld();
        unwatch();
    }
}
