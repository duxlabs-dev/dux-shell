pragma Singleton

import QtQml

QtObject {
    enum Enum {
        Unknown,
        Charging,
        Discharging,
        Empty,
        FullyCharged,
        PendingCharge,
        PendingDischarge
    }

    readonly property var _names: ["Unknown", "Charging", "Discharging", "Empty", "Fully Charged", "Pending Charge", "Pending Discharge"]

    function toString(value) {
        return _names[value] ?? "Unknown";
    }
}
