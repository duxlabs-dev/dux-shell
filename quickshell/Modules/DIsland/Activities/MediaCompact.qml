pragma ComponentBehavior: Bound

import QtQuick
import qs.Modules.SurfaceWidgets

MediaActivityFace {
    id: root
    required property var controller
    dense: controller.compactDense
    isVertical: controller.isVertical
    artworkSize: controller.compactIconSize
    clockVisible: controller.mediaClockVisible
    controlsVisible: controller.mediaControls
    lyricsEnabled: controller.mediaLyrics
    scrollLyrics: controller.mediaScrollLyrics
    // Around a camera notch the artwork takes the left ear and the rest the right.
    readonly property bool ears: !isVertical && artworkVisible && controller.notchGap > 0
    notchGap: ears ? controller.notchGap : 0
    maxLength: controller.mediaCompactMaxLength + notchGap
    readonly property real splitOffset: ears ? Math.round(notchGapCentre - width / 2) : NaN
    onSplitOffsetChanged: controller.setFaceSplit("media", splitOffset)
    function updateLength() {
        controller.setMediaContentLength(isVertical ? implicitHeight : implicitWidth);
    }
    onImplicitWidthChanged: updateLength()
    onImplicitHeightChanged: updateLength()
    onIsVerticalChanged: updateLength()
    Component.onCompleted: {
        updateLength();
        controller.setFaceSplit("media", splitOffset);
    }
    onClockClicked: controller.requestActivity("home", false, false)
    // Hovering a control must not let the island expand out from under the pointer.
    readonly property bool hoverSuppressed: clockHovered || controlsHovered
    property bool hoverCounted: false
    onHoverSuppressedChanged: {
        if (hoverCounted === hoverSuppressed)
            return;
        hoverCounted = hoverSuppressed;
        if (hoverSuppressed)
            controller.slotHoverEntered();
        else
            controller.slotHoverExited();
    }
    Component.onDestruction: if (hoverCounted)
        controller.slotHoverExited()
}
