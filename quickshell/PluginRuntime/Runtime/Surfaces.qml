pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services

// Loads a plugin's component for a surface, the way the shell's PluginService does it for a
// plugin that runs inside the shell.
Singleton {
    id: root

    readonly property var log: Log.scoped("Plugin")

    // Plugin id -> surface -> component.
    property var components: ({})
    // Plugin id -> the startup check under way for it.
    property var checks: ({})

    function component(pluginId, surface) {
        const own = components[pluginId] ?? (components[pluginId] = {});
        if (surface in own)
            return own[surface];
        const path = Bridge.plugins[pluginId]?.components?.[surface];
        let made = null;
        if (path) {
            made = Qt.createComponent(Paths.toFileUrl(path), Component.PreferSynchronous, root);
            if (made.status !== Component.Ready) {
                fail(pluginId, surface, made.errorString());
                made = null;
            }
        }
        own[surface] = made;
        return made;
    }

    function forget(pluginId) {
        checks[pluginId]?.probe?.destroy();
        delete checks[pluginId];
        for (const made of Object.values(components[pluginId] ?? {}))
            made?.destroy();
        delete components[pluginId];
    }

    function fail(pluginId, surface, error) {
        log.warn("could not load the", surface, "component of", pluginId + ":", error);
        Bridge.send("failed", {
            plugin: pluginId,
            surface: surface,
            error: error
        });
    }

    // Runs the plugin's startup check, if it has one: `check()` returns what is wrong or
    // nothing, `check(done)` says so later. `start` is called if nothing is.
    function startupCheck(pluginId, start) {
        if (!Bridge.plugins[pluginId]?.components?.startupCheck)
            return start();
        // One that does not load says nothing about whether the plugin may start.
        const made = component(pluginId, "startupCheck");
        if (!made)
            return;
        const probe = made.createObject(root);
        const check = checks[pluginId] = {
            probe: probe
        };
        const finish = result => {
            // Answered before, or for a plugin that is gone, and maybe back with its own check.
            if (checks[pluginId] !== check)
                return;
            delete checks[pluginId];
            probe?.destroy();
            if (!result)
                return start();
            Bridge.send("startup.failed", {
                plugin: pluginId,
                title: String(typeof result === "string" ? result : result.title ?? ""),
                details: String(typeof result === "string" ? "" : result.details ?? "")
            });
        };
        try {
            if (typeof probe?.check !== "function")
                throw new Error("startupCheck has no check function");
            if (probe.check.length >= 1)
                probe.check(finish);
            else
                finish(probe.check());
        } catch (e) {
            finish(String(e?.message || e));
        }
    }

    // The plugin's object for a surface, with what every plugin component is handed. `initial`
    // is what the shell makes such a component with, which it can require or use as it is made.
    // Null if the plugin has none for the surface or it does not load.
    function create(pluginId, surface, parent, initial) {
        const made = component(pluginId, surface);
        if (!made)
            return null;
        const instance = made.createObject(parent, initial ?? {});
        if (!instance) {
            fail(pluginId, surface, made.errorString());
            return null;
        }
        // A component can have made it read only, with its own id in it.
        try {
            if ("pluginId" in instance)
                instance.pluginId = pluginId;
        } catch (e) {}
        if ("pluginService" in instance)
            instance.pluginService = PluginService;
        if ("popoutService" in instance && typeof PopoutService !== "undefined")
            instance.popoutService = PopoutService;
        return instance;
    }
}
