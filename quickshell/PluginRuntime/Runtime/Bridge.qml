pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Sandbox
import qs.Services

// The worker's one line to the shell. Everything a plugin reaches outside its sandbox goes
// through here, and the shell checks each call against what the worker's plugins may reach.
// A worker runs one plugin or several with the same access; what is kept for a plugin is
// kept under its id.
Singleton {
    id: root

    readonly property var log: Log.scoped("Shell")

    // What the shell knew when it started this worker; later changes arrive as messages.
    readonly property var start: SandboxHost.context
    // Plugin id -> { id, name, version, dir, dataDir, components, manifest }.
    property var plugins: ({})
    readonly property var pluginIds: Object.keys(plugins)
    // The plugin of a worker that runs only one, which a manifest's own grants are for.
    readonly property string soleId: pluginIds.length === 1 ? pluginIds[0] : ""
    // Where the shell keeps its files, by the names they have in the shell.
    readonly property var paths: start.paths ?? ({})
    property var theme: start.theme ?? ({})
    // { settings, session, isRtl, screens }: the shell state every plugin sees.
    property var shell: start.shell ?? ({})
    // Service name -> the properties of it the worker's plugins are shown.
    property var shared: start.shared ?? ({})
    // Each is plugin id -> what the shell keeps for that plugin. `builtIn` is what it keeps
    // under the id of a plugin that extends a feature of its own, such as the notepad's
    // preview.
    property var settings: ({})
    property var translations: ({})
    property var state: ({})
    property var builtIn: ({})

    // The widget that was last clicked, as the shell said where it is: { x, y, width, screen }.
    // A pill does not know its place, which is in a window of the shell's.
    property var pill: null

    readonly property ListModel instances: ListModel {}
    // Instance id -> what the shell says about where it is shown.
    property var instanceProps: ({})

    signal pluginAdded(string pluginId)
    signal pluginRemoved(string pluginId)
    signal settingsUpdated(string pluginId)
    signal instanceEvent(string instanceId, string name, var data)
    signal launcherRequest(string pluginId, var data)
    signal toggleRequest(string pluginId)
    signal hostEvent(string name, var data)

    // Plugin id -> what it was asked before its startup check let it start, the newest of each
    // kind. Not there once it has.
    property var _early: ({})

    function _ask(pluginId, name, data) {
        const early = _early[pluginId];
        if (early)
            early[name + ":" + (data?.op ?? "")] = () => _ask(pluginId, name, data);
        else if (name === "toggle")
            toggleRequest(pluginId);
        else
            launcherRequest(pluginId, data);
    }

    // The plugin runs. `toggles`: if it has something for `dms ipc call plugins toggle`.
    function started(pluginId, toggles) {
        const early = _early[pluginId] ?? {};
        delete _early[pluginId];
        send("started", {
            plugin: pluginId,
            toggles: toggles
        });
        for (const kind in early)
            early[kind]();
    }

    function call(name, args, callback) {
        SandboxHost.call(name, args ?? null, callback ?? null);
    }

    // The files the call comes from, for the shell to tell which plugin asks for something.
    function files() {
        const out = [];
        for (const line of String(new Error().stack ?? "").split("\n")) {
            const file = /(file:\/\/\/.*?)(:-?\d+)*$/.exec(line)?.[1];
            if (file && out.indexOf(file) === -1)
                out.push(file);
        }
        return out.slice(0, 16);
    }

    function send(name, data) {
        SandboxHost.send(name, data ?? null);
    }

    function _with(map, pluginId, value) {
        const next = Object.assign({}, map);
        if (value === undefined)
            delete next[pluginId];
        else
            next[pluginId] = value;
        return next;
    }

    function saveSetting(pluginId, key, value) {
        if (!(pluginId in plugins))
            return;
        settings = _with(settings, pluginId, Object.assign({}, settings[pluginId], {
            [key]: value
        }));
        call("settings.set", {
            plugin: pluginId,
            key: key,
            value: value
        });
        settingsUpdated(pluginId);
    }

    // A method of one of the shell's services that a state grant lets this plugin call. A
    // call the shell refuses is said in the log: a plugin that made it has no way to notice.
    function act(service, method, args, callback) {
        call("service.call", {
            files: files(),
            service: service,
            method: method,
            args: args ?? []
        }, callback ?? ((result, error) => {
                if (error)
                    log.warn(`${service}.${method} was not done: ${error}`);
            }));
    }

    function _setInstance(pluginId, id, props) {
        const next = Object.assign({}, instanceProps);
        const known = id in next;
        next[id] = Object.assign({}, props, {
            pluginId: pluginId
        });
        instanceProps = next;
        if (!known)
            instances.append({
                instanceId: id,
                kind: props.kind ?? "widget",
                pluginId: pluginId
            });
    }

    function _removeInstance(id) {
        for (let i = 0; i < instances.count; i++) {
            if (instances.get(i).instanceId !== id)
                continue;
            instances.remove(i);
            break;
        }
        const next = Object.assign({}, instanceProps);
        delete next[id];
        instanceProps = next;
    }

    // entry: { plugin, settings, translations, state, builtIn, instances }
    function _add(entry) {
        const id = entry?.plugin?.id;
        if (typeof id !== "string" || id in plugins)
            return;
        settings = _with(settings, id, entry.settings ?? {});
        translations = _with(translations, id, entry.translations ?? {});
        state = _with(state, id, entry.state ?? {});
        builtIn = _with(builtIn, id, entry.builtIn ?? {});
        plugins = _with(plugins, id, entry.plugin);
        _early[id] = {};
        pluginAdded(id);
        const initial = entry.instances ?? {};
        for (const instance in initial)
            _setInstance(id, instance, initial[instance]);
    }

    function _remove(id) {
        if (!(id in plugins))
            return;
        for (let i = instances.count - 1; i >= 0; i--) {
            if (instances.get(i).pluginId === id)
                _removeInstance(instances.get(i).instanceId);
        }
        delete _early[id];
        pluginRemoved(id);
        plugins = _with(plugins, id, undefined);
        settings = _with(settings, id, undefined);
        translations = _with(translations, id, undefined);
        state = _with(state, id, undefined);
        builtIn = _with(builtIn, id, undefined);
    }

    // Only made for a plugin that has the user choose a file.
    property var _picked: null

    function _take(pick) {
        if (!_picked)
            _picked = Qt.createComponent("Picked.qml").createObject(root);
        _picked.take(pick);
    }

    // The plugins the worker started with. Called by the entry once it listens.
    function begin() {
        const initial = start.plugins ?? {};
        for (const id in initial)
            _add(initial[id]);
    }

    Connections {
        target: SandboxHost

        function onMessage(name, data) {
            switch (name) {
            case "theme":
                root.theme = data ?? {};
                return;
            case "shell":
                root.shell = data ?? {};
                return;
            case "shared":
                root.shared = Object.assign({}, root.shared, {
                    [data.name]: data.data ?? {}
                });
                return;
            case "plugin.add":
                root._add(data);
                return;
            case "plugin.remove":
                root._remove(data.plugin);
                return;
            case "instance.set":
                if (data.plugin in root.plugins)
                    root._setInstance(data.plugin, data.id, data.props ?? {});
                return;
            case "instance.remove":
                root._removeInstance(data.id);
                return;
            case "picked":
                root._take(data);
                return;
            case "instance.event":
                root.instanceEvent(data.id, data.name, data.data);
                return;
            }
            // What is about one plugin arrives as { plugin, data }.
            const pluginId = data?.plugin;
            if (typeof pluginId === "string" && pluginId in root.plugins) {
                switch (name) {
                case "settings":
                    root.settings = root._with(root.settings, pluginId, data.data ?? {});
                    root.settingsUpdated(pluginId);
                    return;
                case "builtin":
                    root.builtIn = root._with(root.builtIn, pluginId, data.data ?? {});
                    return;
                case "translations":
                    root.translations = root._with(root.translations, pluginId, data.data ?? {});
                    return;
                case "launcher":
                case "toggle":
                    root._ask(pluginId, name, data.data);
                    return;
                }
            }
            root.hostEvent(name, data);
        }
    }
}
