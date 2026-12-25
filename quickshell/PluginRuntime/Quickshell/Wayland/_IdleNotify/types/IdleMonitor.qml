import QtQuick
import qs.Runtime

// Whether the user has been away for some time. The shell watches for it, and says when that
// changes.
QtObject {
    id: root

    property bool enabled: true
    property real timeout: 0
    property bool respectInhibitors: true
    readonly property bool isIdle: _idle && enabled
    property bool _idle: false
    readonly property string _id: Math.random().toString(36).slice(2)
    readonly property var _wanted: enabled ? ({
            id: _id,
            timeout: timeout,
            respectInhibitors: respectInhibitors
        }) : null

    on_WantedChanged: Qt.callLater(_ask)
    Component.onCompleted: _ask()
    Component.onDestruction: Bridge.send("idle.unwatch", {
        id: _id
    })

    property string _asked: ""

    function _ask() {
        const asked = JSON.stringify(_wanted);
        if (asked === _asked)
            return;
        _asked = asked;
        _idle = false;
        Bridge.send(_wanted ? "idle.watch" : "idle.unwatch", _wanted ?? {
            id: _id
        });
    }

    property Connections _host: Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "idle.changed" && data.id === root._id)
                root._idle = data.idle === true;
        }
    }
}
