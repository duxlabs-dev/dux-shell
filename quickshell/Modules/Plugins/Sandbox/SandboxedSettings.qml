pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Sandbox
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import "../../../Common/PluginShared.js" as PluginShared

// A sandboxed plugin's own settings page. The plugin's worker draws it; the shell shows it in
// the settings window, as wide as the card it sits in and as tall as the page asks to be.
FocusScope {
    id: root

    property string pluginId: ""
    readonly property var session: PluginSandboxService.sessions[pluginId] ?? null
    readonly property bool loaded: surface.mapped
    readonly property string error: session?.settingsError ?? ""

    property string _instanceId: ""
    property var _registered: null

    // The worker's window has room below the page for its menus, which is not the page's.
    implicitHeight: error ? errorText.implicitHeight : (surface.mapped ? Math.max(0, surface.implicitHeight - PluginShared.MENU_ROOM) : 0)
    clip: true

    function register() {
        if (!session || !pluginId || width <= 0)
            return;
        if (!_instanceId)
            _instanceId = "settings-" + Math.random().toString(36).slice(2, 10);
        _registered = session;
        session.setInstance(_instanceId, {
            kind: "settings",
            width: Math.round(width)
        });
    }

    function unregister() {
        if (_registered && _instanceId)
            _registered.removeInstance(_instanceId);
        _registered = null;
    }

    function _flickable() {
        for (let item = root.parent; item; item = item.parent) {
            if (item.contentY !== undefined && item.contentHeight !== undefined)
                return item;
        }
        return null;
    }

    onSessionChanged: {
        _registered = null;
        register();
    }
    onWidthChanged: register()
    Component.onCompleted: register()
    Component.onDestruction: unregister()

    SandboxSurface {
        id: surface

        sandbox: root.session?.sandbox ?? null
        name: "settings:" + root._instanceId
        visible: root.error === ""

        Keys.onEscapePressed: event => {
            surface.focus = false;
            event.accepted = false;
        }
    }

    // The wheel scrolls the settings page, as it does everywhere else on it.
    MouseArea {
        anchors.fill: surface
        acceptedButtons: Qt.NoButton
        onWheel: wheel => {
            const flickable = root._flickable();
            if (!flickable) {
                wheel.accepted = false;
                return;
            }
            const delta = wheel.pixelDelta.y !== 0 ? wheel.pixelDelta.y : wheel.angleDelta.y / 2;
            const highest = Math.max(0, flickable.contentHeight - flickable.height);
            flickable.contentY = Math.max(0, Math.min(highest, flickable.contentY - delta));
        }
    }

    StyledText {
        id: errorText
        width: parent.width
        visible: root.error !== ""
        text: root.error
        color: Theme.error
        font.pixelSize: Theme.fontSizeSmall
        wrapMode: Text.WordWrap
    }
}
