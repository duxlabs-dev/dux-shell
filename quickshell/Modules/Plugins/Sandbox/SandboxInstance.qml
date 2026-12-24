import QtQuick
import qs.Services

// One place the shell shows something of a sandboxed plugin's, as the plugin's worker knows
// it: registered with the plugin's session while this exists, and told when `props` change.
QtObject {
    id: root

    required property string pluginId
    // "desktop", "dash" or "dashCard": which of the plugin's components the worker loads.
    required property string kind
    // What the worker is told about the place. Plain data.
    property var props: ({})

    readonly property var session: PluginSandboxService.sessions[pluginId] ?? null
    readonly property var sandbox: session?.sandbox ?? null
    // The worker's name for this instance; its windows carry it.
    readonly property string surfaceId: _surfaceId
    // What the worker last reported for it, or for another instance of the kind until it has.
    readonly property var remote: session ? (session.instanceStates[_surfaceId] ?? session.kindStates[kind] ?? null) : null
    // Only this instance's own report.
    readonly property var reported: session?.instanceStates[_surfaceId] ?? null

    property string _surfaceId: ""
    property var _registered: null

    // Something the worker said about this instance. Check what it carries.
    signal message(string name, var data)

    function forward(name, data) {
        session?.sendEvent(_surfaceId, name, data);
    }

    function register() {
        if (!session || !pluginId)
            return;
        if (!_surfaceId)
            _surfaceId = pluginId + "-" + Math.random().toString(36).slice(2, 10);
        _registered = session;
        session.setInstance(_surfaceId, Object.assign({
            kind: kind
        }, props));
    }

    function unregister() {
        if (_registered && _surfaceId)
            _registered.removeInstance(_surfaceId);
        _registered = null;
    }

    onSessionChanged: {
        if (_registered && _registered !== session)
            _registered = null;
        register();
    }
    onPropsChanged: register()
    onPluginIdChanged: register()
    Component.onCompleted: register()
    Component.onDestruction: unregister()

    property Connections _messages: Connections {
        target: root.session

        function onInstanceMessage(id, name, data) {
            if (id === root._surfaceId)
                root.message(name, data);
        }
    }
}
