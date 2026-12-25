pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Runtime

// The shell's MediaAccentService as a sandboxed plugin sees it: the colors of the cover of what
// plays, and the theme's where it shows none.
Singleton {
    id: root

    readonly property var d: Bridge.shared.MediaAccentService ?? ({})
    readonly property bool hasAccent: d.hasAccent ?? false
    readonly property bool artAccent: d.artAccent ?? false
    readonly property color accent: d.accent || Theme.primary
    readonly property color highlight: d.highlight || Theme.tertiary
    readonly property color accentContainer: d.accentContainer || Theme.primaryContainer
    readonly property color accentSecondaryContainer: d.accentSecondaryContainer || Theme.secondaryContainer
    readonly property color readableAccent: d.readableAccent || Theme.primary
    readonly property color readableHighlight: d.readableHighlight || Theme.tertiary
    readonly property color accentHover: d.accentHover || Theme.primary
    readonly property color accentPressed: d.accentPressed || Theme.primary
    readonly property color accentTrack: d.accentTrack || Theme.primary
    readonly property color accentRail: d.accentRail || Theme.primary
    readonly property color accentSubtle: d.accentSubtle || Theme.primary
    property color onAccent
    property color onAccentContainer
    property color onAccentSecondaryContainer

    // A name that starts with "on" cannot be given its value where it is declared.
    Binding {
        root.onAccent: root.d.onAccent || Theme.onPrimary
        root.onAccentContainer: root.d.onAccentContainer || Theme.onPrimaryContainer
        root.onAccentSecondaryContainer: root.d.onAccentSecondaryContainer || Theme.onSecondaryContainer
    }
}
