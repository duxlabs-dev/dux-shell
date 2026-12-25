pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

// The shell's PopoutManager as a sandboxed plugin sees it. The plugin's popouts are the only
// ones it knows of: which of them all is open is the shell's to say.
Singleton {
    readonly property bool screenshotActive: false
    readonly property var currentPopoutsByScreen: ({})

    signal popoutOpening
    signal popoutChanged

    function requestPopout(popout, tabIndex, triggerSource) {
        popout?.toggle();
    }

    function requestHoverPopout(popout, tabIndex, triggerSource) {
        popout?.open();
    }

    function showPopout(popout) {
    }

    function hidePopout(popout) {
    }
}
