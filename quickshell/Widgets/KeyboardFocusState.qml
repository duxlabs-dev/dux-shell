import QtQuick
import Quickshell.Wayland
import qs.Common
import qs.Services

QtObject {
    id: root

    property bool active: false
    property var customFocus: null
    property bool _acquiring: false
    readonly property int focus: {
        if (!active)
            return WlrKeyboardFocus.None;
        if (customFocus !== null && customFocus !== undefined)
            return customFocus;
        if (!CompositorService.usesOnDemandKeyboardFocus)
            return KeyboardFocus.keyboardFocus(active, customFocus);
        return _acquiring ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand;
    }

    property Timer _acquireTimer: Timer {
        interval: Timing.settleShort
        repeat: false
        onTriggered: root._acquiring = false
    }

    onActiveChanged: _sync()
    onCustomFocusChanged: _sync()
    Component.onCompleted: _sync()

    function _sync() {
        const wantsOnDemandFocus = active && (customFocus === null || customFocus === undefined) && CompositorService.usesOnDemandKeyboardFocus;
        if (!wantsOnDemandFocus) {
            if (!active) {
                _acquireTimer.stop();
                _acquiring = false;
            }
            return;
        }
        _acquiring = true;
        _acquireTimer.restart();
    }
}
