pragma Singleton

import QtQml

QtObject {
    enum Enum {
        None,
        LapDetected,
        HighTemperature
    }

    readonly property var _names: ["None", "LapDetected", "HighTemperature"]

    function toString(value) {
        return _names[value] ?? "Unknown";
    }
}
