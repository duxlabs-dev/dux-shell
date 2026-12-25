pragma Singleton

import QtQml

QtObject {
    enum Enum {
        PowerSaver,
        Balanced,
        Performance
    }

    readonly property var _names: ["PowerSaver", "Balanced", "Performance"]

    function toString(value) {
        return _names[value] ?? "Unknown";
    }
}
