import QtQuick
import qs.Runtime

// Keeps the screen on while it is enabled, which the shell does for the plugin.
QtObject {
    id: root

    property bool enabled: false
    property var window: null
    readonly property string _id: Math.random().toString(36).slice(2)

    onEnabledChanged: _tell(enabled)
    Component.onDestruction: {
        if (enabled)
            _tell(false);
    }

    function _tell(on) {
        Bridge.send("idle.inhibit", {
            id: _id,
            on: on
        });
    }
}
