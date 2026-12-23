import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets

Loader {
    id: root

    property string iconName: ""
    property string iconSource: ""
    readonly property bool hasImage: iconSource !== ""
    property string label: ""
    property color iconColor: Theme.onSecondaryContainer
    property color backgroundColor: Theme.secondaryContainer
    property bool filled: false
    property bool tonal: true
    property bool interactive: false
    property bool available: true
    readonly property bool hovered: item?.hovered ?? false
    readonly property real glyphSize: Math.min(Theme.iconSize, width)

    signal clicked

    width: Theme.buttonHeightS
    height: width
    sourceComponent: interactive ? action : hasImage ? imageIndicator : indicator

    Component {
        id: action

        DActionButton {
            buttonSize: root.width
            iconName: root.iconName
            iconSize: root.glyphSize
            iconColor: root.iconColor
            backgroundColor: !root.tonal ? "transparent" : enabled ? root.backgroundColor : Theme.onSurface_12
            Accessible.name: root.label
            enabled: root.available
            onClicked: root.clicked()
        }
    }

    Component {
        id: indicator

        Rectangle {
            radius: Theme.fullRadius(width, height)
            color: !root.tonal ? "transparent" : root.available ? root.backgroundColor : Theme.onSurface_12

            DIcon {
                anchors.centerIn: parent
                name: root.iconName
                size: root.glyphSize
                color: root.available ? root.iconColor : Theme.onSurface_38
                filled: root.filled
            }
        }
    }

    Component {
        id: imageIndicator

        Rectangle {
            id: imageFrame

            property bool hasSettledImage: false

            radius: Theme.fullRadius(width, height)
            color: !root.tonal ? "transparent" : root.available ? root.backgroundColor : Theme.onSurface_12

            IconImage {
                id: imageIcon

                anchors.centerIn: parent
                width: root.glyphSize
                height: root.glyphSize
                source: TrayMenuManager.coloredIcon(root.iconSource, root.iconColor)
                backer.sourceSize: {
                    const size = DCommon.Paths.iconLoadSize(imageIcon.source, imageIcon.width, Screen.devicePixelRatio);
                    return Qt.size(size, size);
                }
                asynchronous: true
                // Pixmap-backed items get a new URL on every icon update; keep the old frame instead of flashing the fallback.
                backer.retainWhileLoading: true
                onStatusChanged: {
                    if (status !== Image.Loading)
                        imageFrame.hasSettledImage = status === Image.Ready;
                }
                smooth: true
                mipmap: true
                visible: status === Image.Ready || (status === Image.Loading && imageFrame.hasSettledImage)
            }

            DIcon {
                anchors.centerIn: parent
                name: root.iconName
                size: root.glyphSize
                color: root.available ? root.iconColor : Theme.onSurface_38
                filled: root.filled
                visible: !imageIcon.visible
            }
        }
    }
}
