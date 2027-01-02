pragma Singleton
import QtQuick

QtObject {
    readonly property int settleSlow: 1000
    readonly property int timeoutLong: 30000
    readonly property int pamActiveTimeout: 15000
    readonly property int pamScanTimeout: 65000
    readonly property int lockActivityReturnMs: 2000
    readonly property int lockActivityMaxAttempts: 3
    readonly property int timeout: 10000
    readonly property int holdLong: 5000
    property var resumeRecoverySchedule: [400, 1400, 2600]
}
