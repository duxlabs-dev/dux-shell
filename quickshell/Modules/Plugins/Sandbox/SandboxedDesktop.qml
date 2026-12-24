pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Sandbox
import qs.Services
import "DesktopSizing.js" as DesktopSizing
import "../../../Common/PluginShared.js" as PluginShared

// The shell's stand-in for a sandboxed plugin's desktop widget. Where the widget is, how it is
// moved and resized and what is saved about it stay the shell's; the worker draws the inside.
Item {
    id: root

    // Set by the desktop widget's loader, as for a widget that runs inside the shell.
    property var pluginService: null
    property string pluginId: ""
    property string instanceId: ""
    property var instanceData: null
    property bool lockScreen: false
    property var screen: null
    property real widgetWidth: 200
    property real widgetHeight: 200
    property var requestResize: null
    property var clearResize: null

    readonly property real minWidth: instance.remote?.minWidth ?? 100
    readonly property real minHeight: instance.remote?.minHeight ?? 100
    readonly property bool forceSquare: instance.remote?.forceSquare ?? false
    readonly property bool resizable: instance.remote?.resizable ?? true
    readonly property bool acceptsKeyboardFocus: instance.remote?.acceptsKeyboardFocus ?? false

    // The loader names the instance right before it gives it a size of its own.
    onInstanceIdChanged: {
        if (instanceId && parent?.persistDefaults === true && parent.geometry?.hasSavedSize === false)
            DesktopSizing.waiting[instanceId] = true;
    }

    // The size the widget asks for arrives after the shell has placed it at a size of its
    // own, so a widget placed for the first time is given its size here.
    readonly property real wantedWidth: instance.reported?.defaultWidth ?? 0
    onWantedWidthChanged: {
        const geometry = parent?.geometry;
        if (wantedWidth <= 0 || !geometry || DesktopSizing.waiting[instanceId] !== true)
            return;
        delete DesktopSizing.waiting[instanceId];
        const wantedHeight = instance.reported.defaultHeight || wantedWidth;
        geometry.saveSize(Math.max(minWidth, Math.min(wantedWidth, geometry.screenWidth)), Math.max(minHeight, Math.min(wantedHeight, geometry.screenHeight)));
    }

    function _saveable(value) {
        try {
            return JSON.stringify(value).length <= 65536;
        } catch (e) {
            return false;
        }
    }

    SandboxInstance {
        id: instance

        pluginId: root.pluginId
        kind: "desktop"
        props: ({
                instanceId: root.instanceId,
                instanceData: root.instanceData ? {
                    id: root.instanceData.id ?? "",
                    name: root.instanceData.name ?? "",
                    config: root.instanceData.config ?? {}
                } : null,
                lockScreen: root.lockScreen,
                screen: root.screen ? {
                    name: root.screen.name,
                    width: root.screen.width,
                    height: root.screen.height
                } : null
            })

        onMessage: (name, data) => {
            switch (name) {
            case "config":
                if (typeof data?.key === "string" && /^[a-zA-Z][a-zA-Z0-9_]{0,63}$/.test(data.key) && PluginService.reservedSettings.indexOf(data.key) === -1 && PluginShared.PLACEMENT_KEYS.indexOf(data.key) === -1 && root._saveable(data.value) && PluginSandboxService.sessions[root.pluginId]?.takesConfig(root.instanceData?.config, data.key, data.value))
                    root.pluginService?.savePluginData(root.pluginId, data.key, data.value);
                return;
            case "requestResize":
                if (Number.isFinite(data?.width) && Number.isFinite(data?.height))
                    root.requestResize?.(data.width, data.height);
                return;
            case "clearResize":
                root.clearResize?.();
                return;
            }
        }
    }

    SandboxSurface {
        anchors.fill: parent
        sandbox: instance.sandbox
        name: "desktop:" + instance.surfaceId
        fill: true
    }
}
