pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's PluginService as plugins see it from their worker: themselves and nothing
// else. A call about a plugin that is not in this worker does nothing.
Singleton {
    id: root

    readonly property string pluginDirectory: (Object.values(Bridge.plugins)[0]?.dir ?? "").replace(/\/[^\/]*$/, "")
    readonly property var availablePlugins: {
        const out = {};
        for (const id in Bridge.plugins) {
            const plugin = Bridge.plugins[id];
            out[id] = Object.assign({}, plugin.manifest ?? {}, {
                id: id,
                name: plugin.name ?? id,
                version: plugin.version ?? "",
                pluginDirectory: plugin.dir ?? "",
                surfaces: Object.keys(plugin.components ?? {}),
                loaded: true
            });
        }
        return out;
    }
    readonly property var loadedPlugins: availablePlugins
    // Plugin id -> { name: value }, shared between a plugin's surfaces, which all live in
    // this process.
    property var globalVars: ({})
    // Plugin id -> its daemon, for its other surfaces to reach.
    property var pluginDaemonInstances: ({})
    // Plugin id -> its launcher, or what the plugin itself keeps here for its surfaces.
    property var pluginInstances: ({})
    // A plugin that changes on disk is loaded again by the shell, in a new worker.
    property var _componentRevisions: ({})
    property string pendingSettingsRevealPluginId: ""
    readonly property var pluginLoadErrors: ({})

    signal pluginDataChanged(string pluginId)
    signal pluginStateChanged(string pluginId)
    signal globalVarChanged(string pluginId, string varName)
    signal requestLauncherUpdate(string pluginId)
    signal pluginLoaded(string pluginId)
    signal pluginUnloaded(string pluginId)

    onRequestLauncherUpdate: pluginId => {
        if (pluginId in Bridge.plugins)
            Bridge.send("launcher.changed", {
                plugin: pluginId
            });
    }

    Connections {
        target: Bridge

        function onSettingsUpdated(pluginId) {
            root.pluginDataChanged(pluginId);
        }

        function onPluginRemoved(pluginId) {
            const next = Object.assign({}, root.globalVars);
            delete next[pluginId];
            root.globalVars = next;
            const launcher = root._launchers[pluginId];
            delete root._launchers[pluginId];
            if (root.pluginInstances[pluginId]) {
                const instances = Object.assign({}, root.pluginInstances);
                delete instances[pluginId];
                root.pluginInstances = instances;
            }
            launcher?.destroy();
        }
    }

    property var _launchers: ({})

    // A launcher can be an Item, which wants one to be in.
    Item {
        id: launcherHolder
    }

    // Its settings as the shell sent them, which are resolved already.
    function pluginSettings(pluginId) {
        return Object.assign({}, Bridge.settings[pluginId]);
    }

    // The plugin's launcher, made when it is first asked for.
    function ensureLauncherInstance(pluginId) {
        if (_launchers[pluginId])
            return _launchers[pluginId];
        if (!Bridge.plugins[pluginId]?.components?.launcher)
            return null;
        const launcher = Surfaces.create(pluginId, "launcher", launcherHolder, {
            pluginService: root
        });
        if (!launcher)
            return null;
        _launchers[pluginId] = launcher;
        if (!pluginInstances[pluginId])
            pluginInstances = Object.assign({}, pluginInstances, {
                [pluginId]: launcher
            });
        return launcher;
    }

    function togglePlugin(pluginId) {
        const instance = ensureLauncherInstance(pluginId) || pluginDaemonInstances[pluginId];
        if (!instance || typeof instance.toggle !== "function")
            return false;
        instance.toggle();
        return true;
    }

    function clearPluginState(pluginId) {
        for (const key of Object.keys(Bridge.state[pluginId] ?? {}))
            removePluginStateKey(pluginId, key);
    }

    function isPluginLoaded(pluginId) {
        return pluginId in Bridge.plugins;
    }

    function savePluginData(pluginId, key, value) {
        Bridge.saveSetting(pluginId, key, value);
        return pluginId in Bridge.plugins;
    }

    function loadPluginData(pluginId, key, defaultValue) {
        const value = Bridge.settings[pluginId]?.[key];
        return value !== undefined ? value : defaultValue;
    }

    function _setState(pluginId, key, value) {
        const own = Object.assign({}, Bridge.state[pluginId]);
        if (value === undefined)
            delete own[key];
        else
            own[key] = value;
        Bridge.state = Object.assign({}, Bridge.state, {
            [pluginId]: own
        });
    }

    function savePluginState(pluginId, key, value) {
        if (!(pluginId in Bridge.plugins))
            return;
        _setState(pluginId, key, value);
        Bridge.call("state.set", {
            plugin: pluginId,
            key: key,
            value: value
        });
        pluginStateChanged(pluginId);
    }

    // The shell has every state as soon as it is saved here.
    function _flushDirtyStates() {
    }

    function loadPluginState(pluginId, key, defaultValue) {
        const value = Bridge.state[pluginId]?.[key];
        return value !== undefined ? value : defaultValue;
    }

    // Asks the user for one of the permissions of plugin.json. callback(granted). A plugin
    // that is given one is loaded again, with it.
    function requestPermission(pluginId, name, callback) {
        Bridge.call("permission.request", {
            plugin: pluginId,
            permission: name
        }, result => callback?.(result?.granted === true));
    }

    function removePluginStateKey(pluginId, key) {
        if (!(pluginId in Bridge.plugins))
            return;
        _setState(pluginId, key, undefined);
        Bridge.call("state.remove", {
            plugin: pluginId,
            key: key
        });
        pluginStateChanged(pluginId);
    }

    // Where the shell keeps the plugin's state, by the name it has in the shell. Plugins take
    // the directory of it for files of their own. In a worker with a home of its own the
    // state file itself is not there: the shell keeps it.
    function getPluginStatePath(pluginId) {
        return (Bridge.paths.state ?? "") + "/plugins/" + pluginId + "_state.json";
    }

    // What the launcher lists the plugin under: none if the user said so, the user's own,
    // or the manifest's.
    function getPluginTrigger(pluginId) {
        const plugin = Bridge.plugins[pluginId];
        if (!plugin?.components?.launcher)
            return null;
        const settings = Bridge.settings[pluginId] ?? {};
        if (settings.noTrigger === true)
            return "";
        return settings.trigger !== undefined ? settings.trigger : (plugin.manifest?.trigger || "!");
    }

    function getPluginPath(pluginId) {
        return Bridge.plugins[pluginId]?.dir ?? "";
    }

    function getPluginVariants(pluginId) {
        const variants = Bridge.settings[pluginId]?.variants;
        return Array.isArray(variants) ? variants.slice() : [];
    }

    function getPluginVariantData(pluginId, variantId) {
        return getPluginVariants(pluginId).find(variant => variant.id === variantId) ?? null;
    }

    function createPluginVariant(pluginId, variantName, variantConfig) {
        const variants = getPluginVariants(pluginId);
        const variantId = "variant_" + Date.now();
        variants.push(Object.assign({}, variantConfig, {
            id: variantId,
            name: variantName
        }));
        Bridge.saveSetting(pluginId, "variants", variants);
        return variantId;
    }

    function removePluginVariant(pluginId, variantId) {
        if (!(pluginId in Bridge.plugins))
            return;
        Bridge.saveSetting(pluginId, "variants", getPluginVariants(pluginId).filter(variant => variant.id !== variantId));
        Bridge.send("variant.removed", {
            plugin: pluginId,
            id: variantId
        });
    }

    function updatePluginVariant(pluginId, variantId, variantConfig) {
        Bridge.saveSetting(pluginId, "variants", getPluginVariants(pluginId).map(variant => variant.id === variantId ? Object.assign({}, variant, variantConfig, {
                id: variantId
            }) : variant));
    }

    function getGlobalVar(pluginId, varName, defaultValue) {
        const own = globalVars[pluginId];
        return own && varName in own ? own[varName] : defaultValue;
    }

    function setGlobalVar(pluginId, varName, value) {
        if (!(pluginId in Bridge.plugins))
            return;
        globalVars = Object.assign({}, globalVars, {
            [pluginId]: Object.assign({}, globalVars[pluginId], {
                [varName]: value
            })
        });
        globalVarChanged(pluginId, varName);
    }
}
