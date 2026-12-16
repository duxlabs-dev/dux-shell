pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Services
import "../Common/WindowModel.js" as WindowModel

Singleton {
    id: root

    readonly property bool capturesToplevels: Screencopy.canCaptureToplevels
    readonly property bool capturesExtToplevels: Screencopy.canCaptureExtToplevels
    readonly property bool available: capturesToplevels || capturesExtToplevels

    function captureSource(window) {
        if (!window)
            return null;
        const toplevel = window.sourceToplevel ?? window.wayland ?? window;
        if (capturesToplevels)
            return toplevel;
        if (!capturesExtToplevels)
            return null;
        // niri uses its window id as the ext-foreign-toplevel identifier.
        const identifier = window.niriWindowId !== undefined ? String(window.niriWindowId) : "";
        return WindowModel.extToplevelFor(ExtToplevelList.toplevels.values, ToplevelManager.toplevels.values, toplevel, identifier);
    }
}
