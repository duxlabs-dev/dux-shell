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
            bottom: true
            left: true
            right: true
        }

        implicitHeight: Math.ceil(win.cornerState?.radius ?? 0)

        NotchCornerOverlay {
            anchors.fill: parent
            radius: win.cornerState?.radius ?? 0
            color: Theme.notchSurface
        }
    }
}
