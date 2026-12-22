import QtQuick
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Common
import "../Common/WorkspaceModel.js" as WorkspaceModel

// Delays grab release so keyboardFocus=None commits before the grab dies,
// keeping Hyprland from handing focus back to the closing surface (#2577)
HyprlandFocusGrab {
    id: root

    property bool wanted: false
    property var keyboardWindow: null
    property list<var> peerWindows: []
    readonly property list<var> _keyboardWindows: keyboardWindow ? [keyboardWindow] : []
    property bool _held: false
    property bool _compositorCleared: false
    property var _restoreToplevel: null
    property string _restoreWorkspace: ""
    readonly property Toplevel liveToplevel: ToplevelManager.activeToplevel

    property Timer _releaseTimer: Timer {
        interval: Timing.settleShort
        onTriggered: root._release()
    }

    // Hyprland refocuses on its own once the grab is gone; activating over a window it picked bounces focus and warps the cursor (#4699)
    property Timer _restoreTimer: Timer {
        interval: Timing.settleShort
        onTriggered: root._restoreToplevel = root.liveToplevel ? null : KeyboardFocus.restoreToplevel(root._restoreToplevel)
    }

    // Hyprland may hand the keyboard to any surface in a grab's first commit, so that commit holds only the keyboard window.
    windows: active ? _keyboardWindows.concat(peerWindows) : _keyboardWindows

    onWantedChanged: _sync()
    // Don't restore a window the user already left while the grab was held
    onLiveToplevelChanged: {
        if (!_held || !wanted || !liveToplevel || liveToplevel === _restoreToplevel)
            return;
        _restoreToplevel = null;
    }
    Component.onCompleted: _sync()

    function _release() {
        _held = false;
        active = false;
        // Restoring a toplevel from another workspace would drag the user back
        // to the workspace they just navigated away from (#2963)
        const workspaceChanged = String(WorkspaceModel.hyprlandKey(Hyprland.focusedWorkspace)) !== _restoreWorkspace;
        if (_compositorCleared || workspaceChanged) {
            _restoreToplevel = null;
            return;
        }
        _restoreTimer.restart();
    }

    // Hyprland can leave the keyboard unfocused when a grab outlives its keyboard surface (#4383)
    function releaseBeforeUnmap() {
        if (!_held || wanted)
            return;
        _releaseTimer.stop();
        _release();
    }

    function _sync() {
        if (!wanted) {
            if (_held)
                _releaseTimer.restart();
            return;
        }
        _releaseTimer.stop();
        _restoreTimer.stop();
        _held = true;
        _compositorCleared = false;
        _restoreToplevel = KeyboardFocus.captureActiveToplevel();
        _restoreWorkspace = String(WorkspaceModel.hyprlandKey(Hyprland.focusedWorkspace));
        active = true;
    }

    onCleared: _compositorCleared = true
}
