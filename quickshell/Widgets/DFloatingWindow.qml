pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../DCommon/Common/WindowFit.js" as WindowFit

FloatingWindow {
    id: root

    readonly property bool isFloatingWindowSurface: true

    default property alias content: contentItem.data

    property color surfaceColor: Theme.floatingWindowSurface
    property bool contentVisible: true
    readonly property var openingScreen: parentWindow ? null : CompositorService.getFocusedScreen()

    function widthWithin(preferred, inset) {
        return WindowFit.bounded(preferred, WindowFit.openingExtent(root, "width", openingScreen), inset);
    }

    function heightWithin(preferred, inset) {
        return WindowFit.bounded(preferred, WindowFit.openingExtent(root, "height", openingScreen), inset);
    }

    function fittedWidth(preferred) {
        return WindowFit.width(root, preferred, openingScreen);
    }

    function fittedHeight(preferred) {
        return WindowFit.height(root, preferred, openingScreen);
    }

    function fittedMinimumSize(width, height) {
        return WindowFit.minimumSize(root, width, height);
    }

    color: "transparent"

    Rectangle {
        anchors.fill: parent
        color: root.surfaceColor
        visible: root.contentVisible
    }

    // No surfaceColor gate: compositor window rules can make this window translucent.
    WindowBlur {
        targetWindow: root
        blurEnabled: root.contentVisible
        blurX: 0
        blurY: 0
        blurWidth: root.visible ? root.width : 0
        blurHeight: root.visible ? root.height : 0
    }

    Item {
        id: contentItem

        readonly property bool isFloatingWindowSurface: true
        property bool disablePopupTransparency: true

        anchors.fill: parent
        visible: root.contentVisible

        Component.onCompleted: Smoke.mark(root.objectName, contentItem)
    }
}
