pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's CompositorService as a sandboxed plugin sees it: which compositor this is, for
// every plugin, and the open windows and where they are for one with the `compositor` state
// grant.
Singleton {
    id: root

    readonly property var d: Bridge.shared.CompositorService ?? ({})
    readonly property bool isHyprland: d.isHyprland ?? false
    readonly property bool isNiri: d.isNiri ?? false
    readonly property bool isMango: d.isMango ?? false
    readonly property bool isSway: d.isSway ?? false
    readonly property bool isScroll: d.isScroll ?? false
    readonly property bool isMiracle: d.isMiracle ?? false
    readonly property bool isLabwc: d.isLabwc ?? false
    readonly property bool isUmbriel: d.isUmbriel ?? false
    readonly property bool isKwin: d.isKwin ?? false
    readonly property string compositor: d.compositor ?? "unknown"
    readonly property bool useHyprlandFocusGrab: false
    readonly property bool compositorDetected: compositor !== "unknown"
    // The windows as Toplevel objects, which stay the same for as long as the window is there.
    readonly property Rows windows: Rows {
        type: "file:///Quickshell/Wayland/_ToplevelManagement/types/Toplevel.qml"
        rows: root.d.sortedToplevels ?? []
    }
    readonly property var sortedToplevels: windows.values

    readonly property string focusedScreenName: d.focusedScreenName ?? ""
    readonly property var screenScales: d.screenScales ?? ({})
    readonly property var fullscreenScreens: d.fullscreenScreens ?? []
    readonly property var maximizedScreens: d.maximizedScreens ?? []

    signal toplevelsChanged

    onSortedToplevelsChanged: toplevelsChanged()

    function _screenName(screenOrName) {
        return typeof screenOrName === "string" ? screenOrName : (screenOrName?.name ?? "");
    }

    function getFocusedScreenName() {
        return focusedScreenName;
    }

    function getFocusedScreen() {
        const screens = Quickshell.screens;
        for (let i = 0; i < screens.length; i++) {
            if (screens[i].name === focusedScreenName)
                return screens[i];
        }
        return screens.length > 0 ? screens[0] : null;
    }

    function getScreenScale(screen) {
        if (!screen)
            return 1;
        return screenScales[screen.name] ?? screen.devicePixelRatio ?? 1;
    }

    function fullscreenToplevelOnScreen(screenOrName) {
        return fullscreenScreens.indexOf(_screenName(screenOrName)) !== -1;
    }

    function maximizedWindowOnScreen(screenName) {
        return maximizedScreens.indexOf(screenName) !== -1;
    }

    function windowPid(toplevel) {
        return toplevel?.pid ?? 0;
    }

    function powerOffMonitors() {
        Bridge.act("CompositorService", "powerOffMonitors", []);
    }

    function powerOnMonitors() {
        Bridge.act("CompositorService", "powerOnMonitors", []);
    }

    function activateToplevel(toplevel) {
        toplevel?.activate();
    }

    function toggleToplevel(toplevel) {
        toplevel?.act("toggle");
    }
}
