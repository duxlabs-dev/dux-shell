import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets

DesktopWidgetInstanceSettings {
    id: root

    property string widgetType: ""
    property var widgetDef: null

    readonly property string settingsPath: {
        const path = widgetDef?.settingsComponent ?? "";
        // absolute paths must load via file: or sibling plugin types resolve against the qs: scheme and fail
        return path.startsWith("/") ? "file://" + path : path;
    }

    readonly property var runtime: PluginService.pluginRuntimes[widgetType] ?? null

    showAppearance: false
    showPlacement: true

    QtObject {
        id: instanceScopedPluginService

        readonly property bool isDesktopInstance: true
        readonly property var availablePlugins: PluginService.availablePlugins
        readonly property var loadedPlugins: PluginService.loadedPlugins
        readonly property var pluginDesktopComponents: PluginService.pluginDesktopComponents

        signal pluginDataChanged(string pluginId)
        signal pluginLoaded(string pluginId)
        signal pluginUnloaded(string pluginId)

        function loadPluginData(pluginId, key, defaultValue) {
            const cfg = root.instanceData?.config;
            if (cfg && key in cfg)
                return cfg[key];
            return SettingsData.getPluginSetting(root.widgetType, key, defaultValue);
        }

        function savePluginData(pluginId, key, value) {
            root.updateConfig(key, value);
            Qt.callLater(() => pluginDataChanged(root.widgetType));
            return true;
        }

        function getPluginVariants(pluginId) {
            return PluginService.getPluginVariants(pluginId);
        }

        function isPluginLoaded(pluginId) {
            return PluginService.isPluginLoaded(pluginId);
        }
    }

    // A plugin's settings are its code: one that runs outside of the shell draws them there.
    Loader {
        width: parent.width
        active: root.runtime?.sandboxed === true && !!PluginService.availablePlugins[root.widgetType]?.settingsPath && (Window.window?.visible ?? false)
        visible: active
        source: active ? Qt.resolvedUrl("../../Plugins/Sandbox/SandboxedSettings.qml") : ""
        onLoaded: item.pluginId = Qt.binding(() => root.widgetType)
    }

    Loader {
        width: parent.width
        active: root.settingsPath !== "" && root.runtime?.sandboxed === false
        source: root.settingsPath

        onLoaded: {
            if (!item)
                return;
            if (item.instanceId !== undefined)
                item.instanceId = root.instanceId;
            if (item.instanceData !== undefined)
                item.instanceData = Qt.binding(() => root.instanceData);
            if (item.pluginService !== undefined)
                item.pluginService = instanceScopedPluginService;
            if (item.reloadChildValues)
                Qt.callLater(item.reloadChildValues);
        }
    }
}
