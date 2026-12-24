import QtQuick
import qs.Common

// The shell's CcTileContent, with a tile that is what the shell says of its own.
Item {
    property var tile: null
    readonly property bool live: tile?.live ?? false
    readonly property real columns: tile?.columns ?? 4
    readonly property real rows: tile?.rows ?? 1
    readonly property color contentColor: tile?.contentColor ?? Theme.surfaceText
    readonly property color subtitleColor: tile?.subtitleColor ?? Theme.surfaceVariantText
}
