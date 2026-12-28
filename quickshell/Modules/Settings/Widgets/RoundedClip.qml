pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Window

Item {
    id: root

    property real radius: 0
    default property alias content: contentItem.data

    readonly property bool rounded: radius > 0

    clip: !rounded

    Item {
        id: contentItem
        anchors.fill: parent
    }

    Loader {
        anchors.fill: parent
        active: root.rounded
        sourceComponent: ShaderEffect {
            readonly property ShaderEffectSource source: ShaderEffectSource {
                sourceItem: contentItem
                hideSource: true
            }
            readonly property real widthPx: width * Screen.devicePixelRatio
            readonly property real heightPx: height * Screen.devicePixelRatio
            readonly property real radiusPx: root.radius * Screen.devicePixelRatio

            fragmentShader: Qt.resolvedUrl("../../../Shaders/qsb/rounded_clip.frag.qsb")
        }
    }
}
