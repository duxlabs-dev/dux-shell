pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Services

// The shell's BarWidgetService as a sandboxed plugin sees it: which screen has the focus.
// The bars and their widgets are the shell's.
Singleton {
    function getFocusedScreenName() {
        return CompositorService.getFocusedScreenName();
    }
}
