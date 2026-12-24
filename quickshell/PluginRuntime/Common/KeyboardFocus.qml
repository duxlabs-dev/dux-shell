pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Wayland

// The shell's keyboard focus policy as a plugin sees it outside of the shell. A worker knows
// nothing of the user's other windows, so there is none to give the keyboard back to, and
// no focus grab of Hyprland's to ask for.
Singleton {
    property list<var> barWindows: []
    property list<var> grabPeerWindows: []

    function keyboardFocus(active, customFocus) {
        if (customFocus !== null && customFocus !== undefined)
            return customFocus;
        return active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None;
    }

    function wantsGrab(active, customFocus) {
        return false;
    }

    function captureActiveToplevel() {
        return null;
    }

    function restoreToplevel(toplevel) {
        return null;
    }

    function registerBarWindow(window) {
    }

    function unregisterBarWindow(window) {
    }

    function registerGrabPeerWindow(window) {
    }

    function unregisterGrabPeerWindow(window) {
    }
}
