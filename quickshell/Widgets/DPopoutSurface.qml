pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Common
import "../Common/PopoutBounds.js" as PopoutBounds

DIdleSurface {
    id: root

    readonly property int hostCount: hostItem.children.length
    readonly property var activeHost: hostCount > 0 ? (hostItem.children[hostCount - 1].host ?? null) : null
    readonly property alias hostItem: hostItem
    readonly property var dismissWindows: dismissalLoader.item ? [dismissalLoader.item] : []
    property var _currentPopout: null

    function _syncCurrentPopout() {
        _currentPopout = PopoutManager.getActivePopout(root.screen);
    }

    Connections {
        target: PopoutManager
        function onPopoutChanged() {
            root._syncCurrentPopout();
        }
    }

    onScreenChanged: _syncCurrentPopout()
    Component.onCompleted: _syncCurrentPopout()

    // Keep keyboard focus on the shared surface while handing off to another popout,
    // instead of dropping to None and briefly focusing the window underneath.
    readonly property int _handoffKeyboardFocus: {
        if (!activeHost || !_currentPopout || (_currentPopout === activeHost.popoutHandle && !(activeHost._presentPending && hostCount > 1)))
            return WlrKeyboardFocus.None;
        try {
            if (!("customKeyboardFocus" in _currentPopout) || _currentPopout.dragPassthrough === true)
                return WlrKeyboardFocus.None;
            return KeyboardFocus.keyboardFocus(true, _currentPopout.customKeyboardFocus);
        } catch (e) {
            return WlrKeyboardFocus.None;
        }
    }

    requestedBounds: {
        if (!boundsSupported || !active)
            return Qt.rect(0, 0, 0, 0);
        let bounds = {
            x: 0,
            y: 0,
            width: 0,
            height: 0
        };
        for (const child of hostItem.children) {
            const host = child.host;
            if (!host || host.overlayContent)
                return Qt.rect(0, 0, screenWidth, screenHeight);
            bounds = PopoutBounds.unite(bounds, host.renderBounds);
        }
        return Qt.rect(bounds.x, bounds.y, bounds.width, bounds.height);
    }

    // Window opacity fades the popout's blur with it. Every host shares this window, so it takes the highest of their
    // fades and each host makes up the rest with item opacity. -1 without a host.
    readonly property real fadeOpacity: {
        let highest = -1;
        for (const child of hostItem.children) {
            if (child.host)
                highest = Math.max(highest, child.host.windowAlpha);
        }
        return highest;
    }
    property bool _faded: false
    // Assigned, since attaching HyprlandWindow on other compositors logs a warning.
    onFadeOpacityChanged: {
        // Kept when the last host leaves, or its final frame would show at full opacity.
        if (fadeOpacity < 0 || (fadeOpacity === 1 && !_faded))
            return;
        _faded = fadeOpacity < 1;
        root.HyprlandWindow.opacity = fadeOpacity;
    }

    kind: "popout"
    active: hostCount > 0
    maskItem: activeHost?.maskItem ?? null

    WlrLayershell.namespace: "dms:popout"
    WlrLayershell.layer: activeHost?.effectivePopoutLayer ?? WlrLayer.Top
    WlrLayershell.keyboardFocus: {
        const hostFocus = activeHost?.surfaceKeyboardFocus ?? WlrKeyboardFocus.None;
        return hostFocus !== WlrKeyboardFocus.None ? hostFocus : _handoffKeyboardFocus;
    }
    BackgroundEffect.blurRegion: activeHost?.blurRegion ?? null

    Loader {
        id: dismissalLoader
        active: root.boundsSupported
        sourceComponent: DIdleSurface {
            id: dismissal
            screen: root.screen
            renders: false
            active: root.active && root.bounded && (root.activeHost?.shouldBeVisible ?? false) && (root.activeHost?.backgroundInteractive ?? false) && !(root.activeHost?.dragPassthrough ?? false)
            WlrLayershell.namespace: "dms:popout-dismiss"
            WlrLayershell.layer: root.WlrLayershell.layer
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            mask: Region {
                x: root.activeHost?.maskX ?? 0
                y: root.activeHost?.maskY ?? 0
                width: dismissal.active ? (root.activeHost?.maskWidth ?? 0) : 0
                height: dismissal.active ? (root.activeHost?.maskHeight ?? 0) : 0
                Region {
                    x: root.renderBounds.x
                    y: root.renderBounds.y
                    width: root.renderBounds.width
                    height: root.renderBounds.height
                    intersection: Intersection.Subtract
                }
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                onClicked: root.activeHost?.backgroundClicked()
            }
        }
    }

    Item {
        id: hostItem
        x: -root.bandX
        y: -root.bandY
        width: root.screenWidth
        height: root.screenHeight
    }
}
