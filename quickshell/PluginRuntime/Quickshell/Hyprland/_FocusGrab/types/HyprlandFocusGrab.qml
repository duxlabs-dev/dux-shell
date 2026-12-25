import QtQuick

// Hyprland's hold on the keyboard, as a plugin has it outside of the shell. The windows of a
// worker take the keyboard as they ask for it. That they lost it to another window is what a
// click next to them comes to, which is what a plugin waits for.
QtObject {
    id: root

    default property list<QtObject> data
    property bool active: false
    property var windows: []
    property bool _had: false
    readonly property bool _has: active && Array.from(windows ?? []).some(window => (window?.contentItem?.Window.active ?? window?.active) === true)

    signal cleared

    onActiveChanged: _had = _has
    on_HasChanged: {
        if (_has)
            _had = true;
        else if (active && _had)
            _lost.restart();
    }

    // From one of its windows to another there is a moment without either.
    property Timer _lost: Timer {
        interval: 50
        onTriggered: {
            if (!root.active || root._has)
                return;
            root.active = false;
            root.cleared();
        }
    }
}
