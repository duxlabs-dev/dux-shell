import QtQml

// A battery as the shell reports it.
QtObject {
    property var row: ({})
    readonly property int type: row.type ?? 0
    readonly property bool powerSupply: row.powerSupply ?? false
    readonly property real energy: row.energy ?? 0
    readonly property real energyCapacity: row.energyCapacity ?? 0
    readonly property real changeRate: row.changeRate ?? 0
    readonly property real timeToEmpty: row.timeToEmpty ?? 0
    readonly property real timeToFull: row.timeToFull ?? 0
    readonly property real percentage: row.percentage ?? 0
    readonly property bool isPresent: row.isPresent ?? false
    readonly property int state: row.state ?? 0
    readonly property real healthPercentage: row.healthPercentage ?? 0
    readonly property bool healthSupported: healthPercentage !== 0
    readonly property string iconName: row.iconName ?? ""
    readonly property bool isLaptopBattery: row.isLaptopBattery ?? false
    readonly property string nativePath: row.nativePath ?? ""
    readonly property string model: row.model ?? ""
    readonly property bool ready: row.ready ?? false
}
