import QtQml
import qs.Runtime

// An open window as the shell reports it. What it is told to do is asked of the shell, which
// asks the user the first time.
QtObject {
    id: root

    property var row: ({})
    readonly property string appId: row.appId ?? ""
    readonly property string title: row.title ?? ""
    readonly property int pid: row.pid ?? 0
    readonly property bool activated: row.activated ?? false
    readonly property var parent: null
    readonly property var screens: []
    property bool maximized: false
    property bool minimized: false
    property bool fullscreen: false
    property bool _taking: false

    signal closed

    onRowChanged: {
        _taking = true;
        maximized = row.maximized ?? false;
        minimized = row.minimized ?? false;
        fullscreen = row.fullscreen ?? false;
        _taking = false;
    }
    onMaximizedChanged: _set("maximized", maximized)
    onMinimizedChanged: _set("minimized", minimized)
    onFullscreenChanged: _set("fullscreen", fullscreen)
    Component.onDestruction: closed()

    function _set(state, on) {
        if (!_taking)
            act(on ? state : "un" + state);
    }

    function act(action) {
        Bridge.act("CompositorService", "window", [row.id ?? "", action]);
    }

    function activate() {
        act("activate");
    }

    function close() {
        act("close");
    }

    function fullscreenOn(screen) {
        fullscreen = true;
    }

    // Where a window is shrunk to, which is the shell's to say.
    function setRectangle(window, rect) {
    }

    function unsetRectangle() {
    }
}
