pragma Singleton

import QtQuick
import Quickshell
import qs.Services

// Read side of the smoke runner (tests/smoke). Inert unless the shell starts with DMS_SMOKE=1.
Singleton {
    readonly property bool enabled: Quickshell.env("DMS_SMOKE") === "1"
    readonly property bool ready: DMSService.isConnected
    readonly property var _marks: ({})

    function mark(id, item) {
        if (!enabled || !id)
            return;
        if (!_marks[id])
            _marks[id] = [];
        _marks[id].push(item);
    }

    function read(id) {
        // A destroyed item's wrapper stays truthy and reads undefined.
        const live = (_marks[id] ?? []).filter(item => item?.visible !== undefined);
        _marks[id] = live;
        // Namespaces repeat, so the instance holding focus wins.
        const item = live.find(_focused) ?? live.find(_shown) ?? live[0];
        if (!item)
            return JSON.stringify({
                "found": false
            });
        const screen = item.QsWindow.window?.screen;
        return JSON.stringify({
            "found": true,
            // A closing surface counts as visible until the compositor takes its focus.
            "visible": _shown(item) || (!!item.Window.active && (item.Window.window?.visible ?? false)),
            "focused": _focused(item),
            "active": !!item.Window.active,
            "focusItem": String(item.Window.activeFocusItem),
            "text": item.echoMode ? "" : String(item.text ?? ""),
            "rect": _rect(item),
            "screen": screen ? [screen.x, screen.y, screen.width, screen.height] : null
        });
    }

    // Item focus is set before the compositor moves keyboard focus, and input sent in between is lost.
    function _focused(item) {
        if (!item.Window.active)
            return false;
        if (item.inputFocused !== undefined)
            return !!item.inputFocused;
        for (let focus = item.Window.activeFocusItem; focus; focus = focus.parent) {
            if (focus === item)
                return true;
        }
        return false;
    }

    function _shown(item) {
        return item.visible && item.opacity > 0 && (item.Window.window?.visible ?? false);
    }

    // Toplevels are placed by the compositor, so they have no rect.
    function _rect(item) {
        const win = item.QsWindow.window;
        const screen = win?.screen;
        if (!screen || !win.anchors || !win.visible)
            return null;
        const anchors = win.anchors;
        const margins = win.margins;
        const x = anchors.left ? margins.left : anchors.right ? screen.width - win.width - margins.right : (screen.width - win.width) / 2;
        const y = anchors.top ? margins.top : anchors.bottom ? screen.height - win.height - margins.bottom : (screen.height - win.height) / 2;
        const r = item.QsWindow.itemRect(item);
        return [Math.round(screen.x + x + r.x), Math.round(screen.y + y + r.y), Math.round(r.width), Math.round(r.height)];
    }
}
