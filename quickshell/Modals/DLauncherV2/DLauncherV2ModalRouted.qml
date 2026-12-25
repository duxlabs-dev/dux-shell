pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modals.DLauncherV2.Components

Item {
    id: root

    property var modalHandle: root
    property bool triggerUsesOverlayLayer: false
    property bool hostOpen: false
    property var openHost: null
    property var toggleHost: null
    property var closeHost: null
    property var shouldBypassHost: null
    property var onBeforeFallback: null

    property bool usingFallback: false
    property bool _hostWasOpen: false

    readonly property bool spotlightOpen: usingFallback ? fallback.spotlightOpen : hostOpen
    readonly property bool shouldBeVisible: usingFallback ? fallback.shouldBeVisible : false
    readonly property string layerNamespace: usingFallback ? fallback.layerNamespace : "dms:launcher"
    readonly property bool isClosing: usingFallback ? fallback.isClosing : false
    readonly property bool keyboardActive: usingFallback ? fallback.keyboardActive : spotlightOpen
    readonly property bool contentVisible: usingFallback ? fallback.contentVisible : spotlightOpen
    readonly property var spotlightContent: usingFallback ? fallback.spotlightContent : null
    readonly property bool openedFromOverview: usingFallback ? fallback.openedFromOverview : false
    readonly property var effectiveScreen: usingFallback ? fallback.effectiveScreen : null
    readonly property real screenWidth: usingFallback ? fallback.screenWidth : Theme.mediumBreakpoint * 2
    readonly property real screenHeight: usingFallback ? fallback.screenHeight : Theme.mediumBreakpoint
    readonly property real dpr: usingFallback ? fallback.dpr : 1
    readonly property int modalWidth: usingFallback ? fallback.modalWidth : LauncherMetrics.sizeWidth(SettingsData.dankLauncherV2Size)
    readonly property int modalHeight: usingFallback ? fallback.modalHeight : LauncherMetrics.sizeHeight(SettingsData.dankLauncherV2Size, 0, false)
    readonly property real modalX: usingFallback ? fallback.modalX : 0
    readonly property real modalY: usingFallback ? fallback.modalY : 0
    readonly property real alignedX: usingFallback ? fallback.alignedX : 0
    readonly property real alignedY: usingFallback ? fallback.alignedY : 0
    readonly property real alignedWidth: usingFallback ? fallback.alignedWidth : 0
    readonly property real alignedHeight: usingFallback ? fallback.alignedHeight : 0
    readonly property bool frameOwnsConnectedChrome: false
    readonly property string resolvedConnectedBarSide: ""
    readonly property bool launcherArcExtenderActive: false

    signal dialogClosed

    function _useFallback() {
        onBeforeFallback?.();
        usingFallback = true;
    }

    function _openOnHost(query, mode) {
        if (shouldBypassHost?.()) {
            _useFallback();
            return false;
        }
        if (openHost?.(query || "", mode || "") === true) {
            usingFallback = false;
            return true;
        }
        _useFallback();
        return false;
    }

    function show() {
        if (!_openOnHost("", ""))
            fallback.show();
    }

    function showWithQuery(query) {
        if (!_openOnHost(query, ""))
            fallback.showWithQuery(query);
    }

    function showWithMode(mode) {
        if (!_openOnHost("", mode))
            fallback.showWithMode(mode);
    }

    function hide() {
        if (usingFallback) {
            fallback.hide();
            return;
        }
        closeHost?.();
    }

    function toggle() {
        if (usingFallback && fallback.spotlightOpen) {
            fallback.toggle();
            return;
        }
        if (shouldBypassHost?.()) {
            _useFallback();
            fallback.toggle();
            return;
        }
        if (toggleHost?.("", "") === true) {
            usingFallback = false;
            return;
        }
        _useFallback();
        fallback.toggle();
    }

    function toggleWithQuery(query) {
        if (spotlightOpen) {
            hide();
            return;
        }
        showWithQuery(query);
    }

    function toggleWithMode(mode) {
        if (spotlightOpen) {
            hide();
            return;
        }
        showWithMode(mode);
    }

    onSpotlightOpenChanged: {
        if (usingFallback)
            return;
        if (spotlightOpen) {
            _hostWasOpen = true;
            return;
        }
        if (!_hostWasOpen)
            return;
        _hostWasOpen = false;
        dialogClosed();
    }

    DLauncherV2ModalHost {
        id: fallback

        connected: root.modalHandle?._resolvedConnected ?? false
        spotlight: !connected
        modalHandle: root.modalHandle
        triggerUsesOverlayLayer: root.triggerUsesOverlayLayer
    }

    Connections {
        target: fallback

        function onDialogClosed() {
            root.usingFallback = false;
            root.dialogClosed();
        }
    }
}
