pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's DesktopWidgetRegistry as a sandboxed plugin sees it: whether the user is
// arranging the desktop.
Singleton {
    id: root

    readonly property var d: Bridge.shared.DesktopWidgetRegistry ?? ({})
    readonly property bool editing: d.editing ?? false
}
