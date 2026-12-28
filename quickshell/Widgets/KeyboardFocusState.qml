import QtQuick
import Quickshell.Wayland
import qs.Common
import qs.Services

QtObject {
    id: root

    property bool active: false
    property var customFocus: null
    property Item windowItem: null
    property bool _acquired: false
    readonly property bool usesOnDemand: active && (customFocus === null || customFocus === undefined) && CompositorService.usesOnDemandKeyboardFocus && !PopoutManager.screenshotActive
    readonly property bool windowFocused: CompositorService.usesOnDemandKeyboardFocus && (windowItem?.Window.active ?? false)
    // An already mapped layer that turns on-demand gets no keyboard, so it asks exclusive until the keyboard enters.
    readonly property int focus: {
        if (!active)
            return WlrKeyboardFocus.None;
        if (!usesOnDemand || PopoutManager.screenshotActive)
            return KeyboardFocus.keyboardFocus(true, customFocus);
        return _acquired ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive;
    }

    onUsesOnDemandChanged: _acquired = usesOnDemand && windowFocused
    onWindowFocusedChanged: {
        if (windowFocused && usesOnDemand)
            _acquired = true;
    }
}
