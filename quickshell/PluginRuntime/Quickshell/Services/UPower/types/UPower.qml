pragma Singleton

import QtQml
import qs.Runtime

// The batteries as the shell knows them.
QtObject {
    id: root

    readonly property var d: Bridge.shared.UPower ?? ({})
    readonly property bool onBattery: d.onBattery ?? false
    readonly property UPowerDevice displayDevice: UPowerDevice {
        row: root.d.displayDevice ?? ({})
    }
    readonly property Rows devices: Rows {
        type: "file:///Quickshell/Services/UPower/types/UPowerDevice.qml"
        key: "nativePath"
        rows: root.d.devices ?? []
    }
}
