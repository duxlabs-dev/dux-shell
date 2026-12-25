pragma Singleton

import QtQml
import qs.Services

// The open windows as the shell's CompositorService knows them.
QtObject {
    readonly property var toplevels: CompositorService.windows
    readonly property Toplevel activeToplevel: CompositorService.sortedToplevels.find(toplevel => toplevel.activated) ?? null
}
