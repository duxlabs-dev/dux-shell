import QtQuick

// The shell's hold on the keyboard under Hyprland, as a plugin has it outside of the shell:
// there is none to hold. The shell's window for a worker's takes the keyboard the way the
// worker's asks, and a click next to it is the shell's to see, not the worker's.
QtObject {
    property bool wanted: false
    property bool active: false
    property var keyboardWindow: null
    property list<var> peerWindows: []
    property list<var> windows: []

    signal cleared

    function releaseBeforeUnmap() {
    }
}
