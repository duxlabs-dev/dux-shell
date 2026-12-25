pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime
import qs.Services

// The shell's BarWidgetService as a sandboxed plugin sees it: which screen has the focus.
// The bars and their widgets are the shell's.
Singleton {
    function getFocusedScreenName() {
        return CompositorService.getFocusedScreenName();
    }

    // The popout of a plugin of this worker, from its widget on the focused screen.
    function triggerWidgetPopout(widgetId) {
        if (!(widgetId in Bridge.plugins))
            return false;
        Bridge.act("BarWidgetService", "triggerWidgetPopout", [widgetId]);
        return true;
    }
}
