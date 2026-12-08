pragma ComponentBehavior: Bound

import QtQuick
import qs.Services
import "../../../DCommon/Common/WheelInput.js" as WheelInput

MouseArea {
    id: root

    required property var player
    required property Item button
    property real wheelDistance: 0

    anchors.fill: parent
    acceptedButtons: Qt.RightButton
    cursorShape: Qt.PointingHandCursor
    onClicked: root.player.toggleMute()
    onWheel: wheel => {
        wheel.accepted = true;
        const res = WheelInput.verticalNotchSteps(wheel, wheelDistance);
        wheelDistance = res.distance;
        if (res.steps === 0)
            return;
        root.player.adjustVolume(res.steps * AudioService.wheelVolumeStep);
        root.button.showTooltip();
    }
}
