pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Sandbox
import qs.Common
import qs.Runtime
import qs.Services

// One desktop widget of the plugin's, as the shell placed it. The shell owns the window on
// the desktop and where it is; this is what goes inside, at the size the shell gives it.
Scope {
    id: root

    required property string instanceId
    required property string pluginId
    readonly property var props: Bridge.instanceProps[instanceId] ?? ({})
    property Item widget: null
    // The instance's configuration with what the plugin has just saved, until the shell
    // sends it back.
    property var saved: ({})
    readonly property var instanceData: props.instanceData ? Object.assign({}, props.instanceData, {
        config: Object.assign({}, props.instanceData.config, saved)
    }) : null

    // What the widget wants to be, which the shell keeps it to.
    property real defaultWidth: 0
    property real defaultHeight: 0
    readonly property var report: widget ? ({
            minWidth: widget.minWidth ?? 100,
            minHeight: widget.minHeight ?? 100,
            defaultWidth: defaultWidth,
            defaultHeight: defaultHeight,
            forceSquare: widget.forceSquare ?? false,
            resizable: widget.resizable ?? true,
            acceptsKeyboardFocus: widget.acceptsKeyboardFocus ?? false
        }) : null

    onReportChanged: {
        if (report)
            Bridge.send("instance.state", {
                id: instanceId,
                state: report
            });
    }

    // The shell names the instance and hands over its data after it has made the place for it.
    function applyProps() {
        if (!widget)
            return;
        if (widget.instanceId !== undefined)
            widget.instanceId = props.instanceId ?? "";
        if (widget.lockScreen !== undefined)
            widget.lockScreen = props.lockScreen === true;
        if (widget.instanceData !== undefined)
            widget.instanceData = instanceData;
    }

    onPropsChanged: {
        saved = ({});
        applyProps();
    }
    onInstanceDataChanged: applyProps()

    function tell(name, data) {
        Bridge.send("instance.message", {
            id: instanceId,
            name: name,
            data: data ?? null
        });
    }

    // The plugin's data as this one widget sees it: its own configuration first.
    QtObject {
        id: scoped

        readonly property var availablePlugins: PluginService.availablePlugins
        readonly property var loadedPlugins: PluginService.loadedPlugins

        signal pluginDataChanged(string pluginId)
        signal pluginLoaded(string pluginId)
        signal pluginUnloaded(string pluginId)

        function loadPluginData(pluginId, key, defaultValue) {
            const config = root.instanceData?.config;
            if (config && key in config)
                return config[key];
            return PluginService.loadPluginData(pluginId, key, defaultValue);
        }

        function savePluginData(pluginId, key, value) {
            if (!root.props.instanceId)
                return false;
            root.saved = Object.assign({}, root.saved, {
                [key]: value
            });
            root.tell("config", {
                key: key,
                value: value
            });
            Qt.callLater(() => pluginDataChanged(pluginId));
            return true;
        }

        function getPluginVariants(pluginId) {
            return PluginService.getPluginVariants(pluginId);
        }

        function isPluginLoaded(pluginId) {
            return PluginService.isPluginLoaded(pluginId);
        }

        function loadPluginState(pluginId, key, defaultValue) {
            return PluginService.loadPluginState(pluginId, key, defaultValue);
        }

        function savePluginState(pluginId, key, value) {
            PluginService.savePluginState(pluginId, key, value);
        }

        function getPluginPath(pluginId) {
            return PluginService.getPluginPath(pluginId);
        }
    }

    Connections {
        target: PluginService

        function onPluginDataChanged(pluginId) {
            scoped.pluginDataChanged(pluginId);
        }
    }

    SandboxWindow {
        id: window

        name: "desktop:" + root.instanceId
        visible: root.widget !== null
        implicitWidth: root.defaultWidth
        implicitHeight: root.defaultHeight

        Item {
            id: holder
            anchors.fill: parent
        }
    }

    Component.onCompleted: {
        const item = Surfaces.create(root.pluginId, "desktop", holder, {});
        if (!item)
            return;
        // Before anything sizes it, the widget's own size is the size it asks for.
        defaultWidth = item.defaultWidth ?? item.widgetWidth ?? 280;
        defaultHeight = item.defaultHeight ?? item.widgetHeight ?? 180;
        item.anchors.fill = holder;
        if (item.pluginService !== undefined)
            item.pluginService = scoped;
        if (item.widgetWidth !== undefined)
            item.widgetWidth = Qt.binding(() => holder.width);
        if (item.widgetHeight !== undefined)
            item.widgetHeight = Qt.binding(() => holder.height);
        if (item.screen !== undefined)
            item.screen = Qt.binding(() => root.props.screen ?? null);
        if (item.requestResize !== undefined)
            item.requestResize = (width, height) => root.tell("requestResize", {
                    width: width,
                    height: height
                });
        if (item.clearResize !== undefined)
            item.clearResize = () => root.tell("clearResize");
        widget = item;
        applyProps();
    }
}
