pragma Singleton

import QtQml

QtObject {
    enum Enum {
        None,
        Track,
        Playlist
    }

    readonly property var _names: ["None", "Track", "Playlist"]

    function toString(value) {
        return _names[value] ?? "Unknown";
    }
}
