import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins

Scope {
    Variants {
        model: DesktopWidgetRegistry.editing || DesktopWidgetRegistry.restoring || DesktopWidgetRegistry.pendingRestores > 0 ? ShellLayout.realScreens : []

        PanelWindow {
            id: editorWindow

            required property var modelData

            screen: modelData
            visible: true

            anchors {
                top: true
                bottom: true
                left: true
                right: true
            }

            WlrLayershell.namespace: "dms:desktop-widget-editor"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.exclusiveZone: -1
            WlrLayershell.keyboardFocus: !DesktopWidgetRegistry.editing || PopoutManager.screenshotActive ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive

            color: "transparent"

            FocusScope {
                anchors.fill: parent
                focus: !PopoutManager.screenshotActive

                Keys.onPressed: event => {
                    if (PopoutManager.screenshotActive) {
                        event.accepted = false;
                        return;
                    }
                    if (widgetLayer.handleKey(event))
                        event.accepted = true;
                }
                Keys.onEscapePressed: event => {
                    if (PopoutManager.screenshotActive) {
                        event.accepted = false;
                        return;
                    }
                    overlay.dismiss();
                }

                Rectangle {
                    anchors.fill: parent
                    visible: DesktopWidgetRegistry.editing
                    color: Theme.backdropColor
                    opacity: Theme.scrimAlpha
                }

                SurfaceFrameGate {
                    surfaceVisible: DesktopWidgetRegistry.editing
                    onReadyChanged: {
                        if (!ready)
                            return;
                        const screenName = editorWindow.screen?.name ?? "";
                        if (screenName && !DesktopWidgetRegistry.readyEditorScreens[screenName]) {
                            const next = Object.assign({}, DesktopWidgetRegistry.readyEditorScreens);
                            next[screenName] = true;
                            DesktopWidgetRegistry.readyEditorScreens = next;
                        }
                    }
                }

                WidgetEditLayer {
                    id: widgetLayer
                    anchors.fill: parent
                    screenName: editorWindow.screen?.name ?? ""
                    editMode: DesktopWidgetRegistry.editing
                    bottomInset: overlay.fabReserved
                    onOptionsRequested: instanceId => overlay.showOptions(instanceId)
                }

                WidgetEditorOverlay {
                    id: overlay
                    anchors.fill: parent
                    visible: DesktopWidgetRegistry.editing
                    editLayer: widgetLayer
                    onFinished: DesktopWidgetRegistry.finishEditing()
                }
            }
        }
    }
}
