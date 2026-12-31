pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services

Variants {
    model: ShellLayout.realScreens

    delegate: PanelWindow {
        id: win

        required property var modelData

        readonly property var cornerState: ShellLayout.notchCornersForScreen(modelData)
        readonly property bool activeOnScreen: cornerState !== null
        readonly property bool fullscreenOnScreen: CompositorService.fullscreenToplevelOnScreen(modelData) || CompositorService.visibleNiriFullscreenToplevelOnScreen(modelData)
        readonly property bool usesOverlayLayer: activeOnScreen && SettingsData.barLayer(cornerState.barConfig) === WlrLayer.Overlay
        readonly property int cornerLayer: LayerShell.fromEnv("DMS_DANKBAR_LAYER", usesOverlayLayer ? WlrLayer.Overlay : WlrLayer.Top)

        screen: modelData
        visible: activeOnScreen && !fullscreenOnScreen && (cornerState?.radius ?? 0) > 0
        color: "transparent"
        mask: Region {}

        WlrLayershell.namespace: "dms:notch-corners"
        WlrLayershell.layer: cornerLayer
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        NotchCornerOverlay {
            anchors.fill: parent
            topInset: win.cornerState?.topInset ?? 0
            radius: win.cornerState?.radius ?? 0
            showTopCorners: win.cornerState?.showTopCorners ?? true
            color: Theme.notchSurface
        }
    }
}
