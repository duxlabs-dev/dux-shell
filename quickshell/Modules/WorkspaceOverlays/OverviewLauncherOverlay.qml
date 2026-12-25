import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Modals.DLauncherV2
import qs.Modals.DLauncherV2.Components
import qs.Services
import qs.Widgets

Scope {
    id: overviewScope

    required property bool overviewOpen
    required property string activeOutput
    required property string launcherStyle
    required property string lastMode
    required property string layerNamespace
    property bool typeInOverview: false
    property bool captureOverviewTyping: false
    property bool spreadMode: false
    // An overview that takes the seat leaves a mapped launcher modal without keys.
    property bool dismissModalOnOpen: false
    // An overview that stays up when a window is focused hides the launched app.
    property bool closeOnItemExecuted: false

    signal closeOverviewRequested
    signal cancelOverviewRequested
    signal focusLeftRequested
    signal focusRightRequested
    signal focusUpRequested
    signal focusDownRequested
    signal nextWindowRequested
    signal closeWindowRequested
    signal lastModeChosen(string mode)

    property bool searchActive: false
    property string searchActiveScreen: ""
    property bool isClosing: false
    property bool releaseKeyboard: false
    readonly property bool spotlightModalOpen: PopoutService.dankLauncherV2Modal?.spotlightOpen ?? false
    readonly property bool overlayActive: overviewOpen || searchActive

    function showSpotlight(screenName) {
        isClosing = false;
        releaseKeyboard = false;
        searchActive = true;
        searchActiveScreen = screenName;
    }

    function hideSpotlight() {
        if (!searchActive)
            return;
        isClosing = true;
    }

    function hideAndReleaseKeyboard() {
        releaseKeyboard = true;
        hideSpotlight();
    }

    function resetState() {
        searchActive = false;
        searchActiveScreen = "";
        isClosing = false;
        releaseKeyboard = false;
    }

    onOverviewOpenChanged: {
        if (overviewOpen) {
            if (dismissModalOnOpen && spotlightModalOpen)
                PopoutService.closeDankLauncherV2();
            resetState();
            return;
        }
        if (!searchActive) {
            resetState();
            return;
        }
        isClosing = true;
    }

    onActiveOutputChanged: {
        if (!overviewOpen || !searchActive || searchActiveScreen === "" || searchActiveScreen === activeOutput)
            return;
        hideSpotlight();
    }

    onSpotlightModalOpenChanged: {
        if (spotlightModalOpen && searchActive)
            hideSpotlight();
    }

    Loader {
        active: overlayActive || isClosing
        asynchronous: false
        sourceComponent: Variants {
            model: ShellLayout.realScreens

            PanelWindow {
                id: overlayWindow
                required property var modelData

                readonly property real dpr: CompositorService.getScreenScale(screen)
                readonly property bool isActiveScreen: screen.name === overviewScope.activeOutput
                readonly property bool shouldShowSpotlight: overviewScope.searchActive && screen.name === overviewScope.searchActiveScreen && !overviewScope.isClosing
                readonly property bool isSpotlightScreen: screen.name === overviewScope.searchActiveScreen
                readonly property bool overlayVisible: overviewScope.overviewOpen || overviewScope.isClosing
                property bool hasActivePopout: !!PopoutManager.currentPopoutsByScreen[screen.name]
                property bool hasActiveModal: !!ModalManager.currentModalsByScreen[screen.name]
                readonly property bool useSpotlightStyle: overviewScope.launcherStyle === "spotlight"
                readonly property var launcherContent: useSpotlightStyle ? spotlightLauncherLoader.item : fullLauncherLoader.item
                readonly property bool spotlightShown: shouldShowSpotlight || (overviewScope.isClosing && isSpotlightScreen)
                readonly property string searchText: launcherContent?.searchField?.text ?? ""
                readonly property bool typeInOverview: overviewScope.typeInOverview

                function releaseIdleKeyboardFocus(ignoreWindowActive) {
                    if (!typeInOverview || spotlightShown || searchText)
                        return;
                    if (ignoreWindowActive || launcherContent?.searchField?.Window.active)
                        WlrLayershell.releaseKeyboardFocus();
                }

                function handleOverviewKey(event) {
                    if (overviewScope.captureOverviewTyping && (event.modifiers & (Qt.ControlModifier | Qt.MetaModifier | Qt.AltModifier | Qt.ShiftModifier)))
                        return false;
                    switch (event.key) {
                    case Qt.Key_Return:
                        overviewScope.closeOverviewRequested();
                        event.accepted = true;
                        return true;
                    case Qt.Key_Left:
                        overviewScope.focusLeftRequested();
                        event.accepted = true;
                        return true;
                    case Qt.Key_Right:
                        overviewScope.focusRightRequested();
                        event.accepted = true;
                        return true;
                    case Qt.Key_Up:
                        overviewScope.focusUpRequested();
                        event.accepted = true;
                        return true;
                    case Qt.Key_Down:
                        overviewScope.focusDownRequested();
                        event.accepted = true;
                        return true;
                    }
                    return false;
                }

                function handleCapturedKey(event) {
                    const blockedModifiers = event.modifiers & (Qt.ControlModifier | Qt.MetaModifier | Qt.AltModifier);
                    switch (event.key) {
                    case Qt.Key_Tab:
                        event.accepted = true;
                        if (blockedModifiers || (event.modifiers & Qt.ShiftModifier) || !overviewScope.spreadMode)
                            return;
                        overviewScope.nextWindowRequested();
                        return;
                    case Qt.Key_Backtab:
                        event.accepted = true;
                        return;
                    case Qt.Key_Delete:
                        event.accepted = true;
                        if (blockedModifiers || (event.modifiers & Qt.ShiftModifier))
                            return;
                        if (overviewScope.spreadMode)
                            overviewScope.closeWindowRequested();
                        return;
                    }
                    if (blockedModifiers || event.key === Qt.Key_Backspace)
                        return;
                    if (event.isAutoRepeat || !event.text)
                        return;
                    const trimmedText = event.text.trim();
                    if (!trimmedText || /[\x00-\x1F\x7F]/.test(trimmedText))
                        return;
                    if (!launcherContent?.searchField)
                        return;
                    launcherContent.searchField.text = trimmedText;
                    launcherContent.controller.setSearchQuery(trimmedText);
                    overviewScope.showSpotlight(screen.name);
                    Qt.callLater(() => launcherContent.searchField.forceActiveFocus());
                    event.accepted = true;
                }

                readonly property QtObject fakeParentModal: QtObject {
                    readonly property var effectiveScreen: overlayWindow.screen
                    readonly property bool spotlightOpen: overlayWindow.spotlightShown
                    readonly property bool searchAlwaysEnabled: true
                    readonly property bool isClosing: overviewScope.isClosing
                    readonly property real alignedX: spotlightContainer.x
                    readonly property real alignedY: spotlightContainer.y
                    readonly property real screenHeight: overlayWindow.screen?.height ?? 1080
                    readonly property real frameBottomRadius: spotlightContainer.bottomRadius
                    function hide() {
                        if (overviewScope.searchActive) {
                            overviewScope.hideSpotlight();
                            return;
                        }
                        overviewScope.closeOverviewRequested();
                    }
                }

                Connections {
                    target: PopoutManager
                    function onPopoutChanged() {
                        overlayWindow.hasActivePopout = !!PopoutManager.currentPopoutsByScreen[overlayWindow.screen.name];
                    }
                }

                Connections {
                    target: ModalManager
                    function onModalChanged() {
                        overlayWindow.hasActiveModal = !!ModalManager.currentModalsByScreen[overlayWindow.screen.name];
                    }
                }

                screen: modelData
                visible: overlayVisible
                color: "transparent"

                WlrLayershell.namespace: overviewScope.layerNamespace
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.exclusiveZone: -1
                WlrLayershell.keyboardFocus: {
                    if (PopoutManager.screenshotActive)
                        return WlrKeyboardFocus.None;
                    if (!overviewScope.overviewOpen)
                        return WlrKeyboardFocus.None;
                    if (!isActiveScreen)
                        return WlrKeyboardFocus.None;
                    if (overviewScope.releaseKeyboard)
                        return WlrKeyboardFocus.None;
                    if (hasActivePopout || hasActiveModal)
                        return WlrKeyboardFocus.None;
                    if (!typeInOverview)
                        return WlrKeyboardFocus.Exclusive;

                    return WlrKeyboardFocus.OnDemand;
                }

                function updateFocusOnMap() {
                    WlrLayershell.focusOnMap = !typeInOverview;
                }

                property bool _releaseFocusPending: false
                property bool _releaseFocusFramePassed: false

                function queueReleaseIdleKeyboardFocus() {
                    _releaseFocusFramePassed = false;
                    _releaseFocusPending = true;
                }

                // Wait a frame for the OnDemand keyboardFocus commit before releasing focus.
                FrameAnimation {
                    running: overlayWindow._releaseFocusPending
                    onTriggered: {
                        if (!overlayWindow._releaseFocusFramePassed) {
                            overlayWindow._releaseFocusFramePassed = true;
                            return;
                        }
                        overlayWindow._releaseFocusPending = false;
                        overlayWindow.releaseIdleKeyboardFocus(true);
                    }
                }

                Component.onCompleted: updateFocusOnMap()
                onTypeInOverviewChanged: {
                    updateFocusOnMap();
                    if (typeInOverview)
                        queueReleaseIdleKeyboardFocus();
                    else
                        _releaseFocusPending = false;
                }

                mask: Region {
                    item: overlayVisible && spotlightShown ? spotlightContainer : null
                }

                WindowBlur {
                    targetWindow: overlayWindow
                    surfaceColor: Theme.floatingWindowSurface
                    readonly property real s: Math.min(1, spotlightContainer.scale)
                    readonly property bool active: overlayWindow.shouldShowSpotlight && spotlightContainer.opacity > 0
                    blurX: spotlightContainer.x + spotlightContainer.width * (1 - s) * 0.5
                    blurY: spotlightContainer.y + spotlightContainer.height * (1 - s) * 0.5
                    blurWidth: active ? spotlightContainer.width * s : 0
                    blurHeight: active ? spotlightContainer.height * s : 0
                    blurRadius: spotlightContainer.cornerRadius
                    blurBottomRadius: spotlightContainer.bottomRadius
                }

                onShouldShowSpotlightChanged: {
                    scaleMorph.retarget(shouldShowSpotlight ? 1 : 0);
                    slideMorph.retarget(shouldShowSpotlight ? 1 : 0);
                    if (shouldShowSpotlight) {
                        if (launcherContent?.controller) {
                            launcherContent.controller.searchMode = overviewScope.lastMode || "apps";
                            launcherContent.controller.performSearch();
                        }
                        return;
                    }
                    if (!isActiveScreen)
                        return;
                    if (launcherContent?.searchField?.Window.active)
                        WlrLayershell.releaseKeyboardFocus();
                    Qt.callLater(() => launcherContent?.searchField?.forceActiveFocus());
                }

                onHasActiveModalChanged: {
                    if (hasActiveModal && shouldShowSpotlight)
                        overviewScope.hideSpotlight();
                }

                onHasActivePopoutChanged: {
                    if (hasActivePopout && shouldShowSpotlight)
                        overviewScope.hideSpotlight();
                }

                onSpotlightShownChanged: {
                    if (!spotlightShown && searchText)
                        launcherContent.searchField.text = "";
                }

                // Opening a folder clears the query before it sets activeFolderId.
                function hideIfSearchCleared() {
                    if (searchText || !overviewScope.searchActive || launcherContent?.controller?.activeFolderId)
                        return;
                    overviewScope.hideSpotlight();
                }

                onSearchTextChanged: {
                    if (searchText && isActiveScreen && !overviewScope.searchActive)
                        overviewScope.showSpotlight(screen.name);
                    else if (!searchText && overviewScope.searchActive)
                        Qt.callLater(hideIfSearchCleared);
                }

                onLauncherContentChanged: Qt.callLater(() => launcherContent?.searchField?.forceActiveFocus())

                // Qt only gives an unfocused window an active focus item while no shell window is focused.
                readonly property bool shellWindowFocused: Application.state === Qt.ApplicationActive
                onShellWindowFocusedChanged: launcherContent?.searchField?.forceActiveFocus()

                anchors {
                    top: true
                    left: true
                    right: true
                    bottom: true
                }

                Item {
                    id: spotlightContainer

                    readonly property string connectedEmergeSide: SettingsData.frameLauncherEmergeSide || "bottom"
                    readonly property real _centerY: overlayWindow.useSpotlightStyle ? LauncherMetrics.spotlightY(parent.height, 0, 0) : (parent.height - height) / 2
                    readonly property real _connectedRestY: {
                        if (!Theme.isConnectedEffect || !overlayWindow.screen)
                            return _centerY;
                        const inset = SettingsData.frameEdgeInsetForSide(overlayWindow.screen, connectedEmergeSide);
                        return connectedEmergeSide === "top" ? inset : parent.height - height - inset;
                    }
                    readonly property real _connectedCollapsedY: connectedEmergeSide === "top" ? -height : parent.height

                    x: Theme.snap((parent.width - width) / 2, overlayWindow.dpr)
                    y: {
                        if (!Theme.isConnectedEffect)
                            return Theme.snap(_centerY, overlayWindow.dpr);
                        const rest = _connectedRestY;
                        const collapsed = _connectedCollapsedY;
                        return Theme.snap(collapsed + (rest - collapsed) * slideMorph.value, overlayWindow.dpr);
                    }

                    readonly property int baseWidth: overlayWindow.useSpotlightStyle ? LauncherMetrics.spotlightWidth : LauncherMetrics.sizeWidth(SettingsData.dankLauncherV2Size)
                    readonly property int baseHeight: LauncherMetrics.sizeHeight(SettingsData.dankLauncherV2Size, Theme.outlineWidth, LauncherMetrics.footerShown(SettingsData.dankLauncherV2Size))
                    readonly property real cornerRadius: overlayWindow.useSpotlightStyle ? LauncherMetrics.spotlightRadius(width) : Theme.windowRadius
                    readonly property real bottomRadius: overlayWindow.useSpotlightStyle ? LauncherMetrics.spotlightBottomRadius(width, height) : cornerRadius
                    width: Math.min(baseWidth, overlayWindow.screen.width - LauncherMetrics.screenMargin)
                    height: overlayWindow.useSpotlightStyle ? Math.ceil(overlayWindow.launcherContent?.implicitHeight ?? LauncherMetrics.pillHeight) : Math.min(baseHeight, overlayWindow.screen.height - LauncherMetrics.screenMargin)

                    readonly property bool animatingOut: overviewScope.isClosing && overlayWindow.isSpotlightScreen
                    readonly property bool exitSettled: animatingOut && (Theme.isConnectedEffect ? slideMorph.value === 0 : opacity <= 0)
                    onExitSettledChanged: {
                        if (exitSettled)
                            Qt.callLater(overviewScope.resetState);
                    }

                    readonly property var scaleSpringParams: Theme.springPreset("fastSpatial")
                    readonly property var slideSpringParams: Theme.springPreset("defaultSpatial")

                    SpringMotion {
                        id: scaleMorph
                        enabled: !Theme.isConnectedEffect
                        positionEpsilon: 0.001
                        velocityEpsilon: 0.001
                        stiffness: spotlightContainer.scaleSpringParams.stiffness
                        damping: spotlightContainer.scaleSpringParams.damping
                        value: overlayWindow.shouldShowSpotlight ? 1 : 0

                        Component.onCompleted: snapTo(overlayWindow.shouldShowSpotlight ? 1 : 0)
                    }

                    SpringMotion {
                        id: slideMorph
                        enabled: Theme.isConnectedEffect
                        positionEpsilon: 0.05
                        velocityEpsilon: 0.05
                        stiffness: spotlightContainer.slideSpringParams.stiffness
                        damping: spotlightContainer.slideSpringParams.damping
                        value: overlayWindow.shouldShowSpotlight ? 1 : 0

                        Component.onCompleted: snapTo(overlayWindow.shouldShowSpotlight ? 1 : 0)
                    }

                    scale: Theme.isConnectedEffect ? 1.0 : (0.96 + 0.04 * scaleMorph.value)
                    opacity: overlayWindow.spotlightShown && (Theme.isConnectedEffect || overlayWindow.shouldShowSpotlight) ? 1 : 0

                    layer.enabled: overlayWindow.spotlightShown
                    layer.smooth: false
                    layer.textureSize: layer.enabled ? Qt.size(Math.round(width * overlayWindow.dpr), Math.round(height * overlayWindow.dpr)) : Qt.size(0, 0)

                    Behavior on opacity {
                        enabled: !Theme.isConnectedEffect
                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                        }
                    }

                    Rectangle {
                        anchors.fill: parent
                        color: Theme.floatingWindowSurface
                        radius: spotlightContainer.cornerRadius
                        bottomLeftRadius: spotlightContainer.bottomRadius
                        bottomRightRadius: spotlightContainer.bottomRadius
                        border.color: Theme.outlineMedium
                        border.width: overlayWindow.useSpotlightStyle ? 0 : 1
                    }

                    FocusScope {
                        id: overviewKeys
                        anchors.fill: parent
                        focus: true

                        Window.onActiveChanged: overlayWindow.launcherContent?.searchField?.forceActiveFocus()

                        // Unfocus if the text input is still empty after a key released (for example, an empty ctrl+v)
                        Keys.onReleased: overlayWindow.releaseIdleKeyboardFocus()

                        Keys.onPressed: event => {
                            if (overlayWindow.spotlightShown) {
                                overlayWindow.launcherContent?.activeContextMenu?.handleKey(event);
                                return;
                            }
                            if (overlayWindow.typeInOverview)
                                return;
                            if (overlayWindow.handleOverviewKey(event))
                                return;
                            if (overviewScope.captureOverviewTyping)
                                overlayWindow.handleCapturedKey(event);
                        }

                        Keys.onEscapePressed: event => {
                            event.accepted = false;
                            overlayWindow.launcherContent?.activeContextMenu?.handleKey(event);
                            if (event.accepted)
                                return;
                            event.accepted = true;
                            if (overviewScope.captureOverviewTyping && !overviewScope.searchActive) {
                                overviewScope.cancelOverviewRequested();
                                return;
                            }
                            overlayWindow.launcherContent?.parentModal?.hide();
                        }

                        Loader {
                            id: fullLauncherLoader
                            anchors.fill: parent
                            active: !overlayWindow.useSpotlightStyle
                            sourceComponent: LauncherContent {
                                parentModal: overlayWindow.fakeParentModal
                            }
                        }

                        Loader {
                            id: spotlightLauncherLoader
                            anchors.fill: parent
                            active: overlayWindow.useSpotlightStyle
                            sourceComponent: SpotlightLauncherContent {
                                parentModal: overlayWindow.fakeParentModal
                            }
                        }

                        Binding {
                            target: overlayWindow.launcherContent?.searchField ?? null
                            property: "placeholderText"
                            value: ""
                        }

                        // Tab would otherwise move focus along the hidden launcher's results before this scope sees it.
                        Binding {
                            target: overlayWindow.launcherContent?.searchField ?? null
                            property: "keyForwardTargets"
                            value: [overviewKeys]
                            when: overviewScope.captureOverviewTyping && !overlayWindow.shouldShowSpotlight
                        }

                        Connections {
                            target: overlayWindow.launcherContent?.controller ?? null
                            function onItemExecuted() {
                                overviewScope.releaseKeyboard = true;
                                if (overviewScope.closeOnItemExecuted)
                                    overviewScope.closeOverviewRequested();
                            }
                            function onModeChanged(mode) {
                                if (overlayWindow.launcherContent.controller.autoSwitchedToFiles)
                                    return;
                                overviewScope.lastModeChosen(mode);
                            }
                        }
                    }
                }
            }
        }
    }
}
