pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.OSD

Item {
    id: root

    required property var systemModel
    required property var controller
    property alias foreground: content.foreground

    readonly property bool isVertical: root.controller.isVertical
    // The controller skips length changes under 2px, so the slack keeps the text from eliding when it does.
    readonly property real contentLength: root.isVertical ? content.naturalHeight : Math.max(1, content.naturalWidth) + Theme.spacingXS

    onContentLengthChanged: root.controller.setMediaPlaybackContentLength(root.contentLength)
    Component.onCompleted: root.controller.setMediaPlaybackContentLength(root.contentLength)

    IslandSlotHoverArea {
        anchors.fill: parent
        controller: root.controller
        cursorShape: Qt.ArrowCursor
        onClicked: {
            if (!root.controller.requestActivity("media", true, true))
                root.controller.requestCollapse();
        }
    }

    MediaPlaybackContent {
        id: content

        anchors.fill: parent
        watcher: root.systemModel.mediaPlayback
        vertical: root.isVertical
        innerHeight: root.height
        edge: Theme.spacingXS
        trailingEdge: Theme.spacingM
        controlPadding: Theme.spacingXS
        inlineText: true
        backgroundRadius: Math.min(root.height / 2, root.controller.pillRadius)
    }
}
