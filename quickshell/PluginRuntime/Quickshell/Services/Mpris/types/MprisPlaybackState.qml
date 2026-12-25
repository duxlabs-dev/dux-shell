pragma Singleton

import QtQml

QtObject {
    enum Enum {
        Stopped,
        Playing,
        Paused
    }

    readonly property var _names: ["Stopped", "Playing", "Paused"]

    function toString(value) {
        return _names[value] ?? "Unknown";
    }
}
