//@ pragma RenderControl
pragma ComponentBehavior: Bound

// Runs inside a sandbox. The shell starts one of these for the plugins of a worker; it loads
// their surfaces and is the only thing they can reach the shell through.
//
// With RenderControl the worker's windows are drawn by one renderer, as the shell's own are.
// Qt's render loop makes one for each window, which is most of what a worker with many
// windows would weigh.
import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Runtime
import qs.DCommon.Common as DC
// Named here so that they exist for the plugins: a module is only there if something the
// entry reaches imports it.
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Plugins
import qs.DCommon.Settings as DSettings
import qs.Modules.Settings.Widgets
import qs.Modules.ControlCenter
import qs.Modules.ControlCenter.Widgets
import qs.Modules.DDash
import qs.Modules.DDash.Overview
import qs.Modals.Common
import qs.Modals.FileBrowser

ShellRoot {
    id: root

    readonly property var log: Log.scoped("Plugin")

    // Plugin id -> true, once the plugin's startup check, if it has one, has let it start.
    property var started: ({})
    property var daemons: ({})
    readonly property var launchers: Object.keys(started).filter(id => Bridge.plugins[id]?.components?.launcher)

    Component.onCompleted: {
        DC.Style.theme = Theme;
        DC.Style.settings = SettingsData;
        DC.I18n.backend = I18n;
        DC.Paths.backend = Paths;
        DC.Log.backend = Log;
        Bridge.begin();
    }

    function start(pluginId) {
        if (!(pluginId in Bridge.plugins) || started[pluginId])
            return;
        if (Bridge.plugins[pluginId].components?.daemon) {
            const daemon = Surfaces.create(pluginId, "daemon", daemonHolder, {
                pluginId: pluginId,
                pluginService: PluginService
            });
            if (daemon) {
                daemons[pluginId] = daemon;
                PluginService.pluginDaemonInstances = Object.assign({}, PluginService.pluginDaemonInstances, {
                    [pluginId]: daemon
                });
            }
        }
        started = Object.assign({}, started, {
            [pluginId]: true
        });
        Bridge.started(pluginId, launchers.indexOf(pluginId) !== -1 || typeof daemons[pluginId]?.toggle === "function");
    }

    Connections {
        target: Bridge

        function onPluginAdded(pluginId) {
            I18n.registerPluginTranslations(pluginId, Bridge.translations[pluginId] ?? {});
            Surfaces.startupCheck(pluginId, () => root.start(pluginId));
        }

        function onPluginRemoved(pluginId) {
            const next = Object.assign({}, root.started);
            delete next[pluginId];
            root.started = next;
            if (root.daemons[pluginId]) {
                root.daemons[pluginId].destroy();
                delete root.daemons[pluginId];
                const left = Object.assign({}, PluginService.pluginDaemonInstances);
                delete left[pluginId];
                PluginService.pluginDaemonInstances = left;
            }
            Surfaces.forget(pluginId);
            I18n.unregisterPluginTranslations(pluginId);
        }

        function onToggleRequest(pluginId) {
            if (!PluginService.togglePlugin(pluginId))
                root.log.warn(pluginId, "has nothing to toggle");
        }

        function onTranslationsChanged() {
            for (const pluginId in Bridge.translations)
                I18n.registerPluginTranslations(pluginId, Bridge.translations[pluginId]);
        }
    }

    Item {
        id: daemonHolder
    }

    Instantiator {
        model: root.launchers

        delegate: LauncherHost {
            required property string modelData

            pluginId: modelData
        }
    }

    Instantiator {
        model: Bridge.instances

        delegate: Instance {
            active: root.started[pluginId] === true
        }
    }
}
