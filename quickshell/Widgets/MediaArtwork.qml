pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Widgets

Item {
    id: root

    property string artUrl: ""
    property int fillMode: Image.PreserveAspectCrop
    property real placeholderIconSize: Math.min(width, height) * 0.46
    property real cornerRadius: Math.min(width, height) * 0.22
    readonly property real renderScale: Window.window?.devicePixelRatio ?? Screen.devicePixelRatio
    readonly property int artPixelSize: Math.max(1, Math.round(Math.max(width, height) * renderScale))
    readonly property bool hasRenderedImage: artwork.status === Image.Ready || (artwork.status === Image.Loading && artwork.implicitWidth > 0)
    readonly property real aspectRatio: hasRenderedImage && artwork.implicitWidth > 0 && artwork.implicitHeight > 0 ? artwork.implicitWidth / artwork.implicitHeight : 1

    ClippingRectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: root.fillMode === Image.PreserveAspectFit && root.hasRenderedImage ? "transparent" : Theme.primaryContainer
        antialiasing: true

        DIcon {
            anchors.centerIn: parent
            name: "music_note"
            size: root.placeholderIconSize
            color: Theme.accentOnPrimaryContainer
            visible: !root.hasRenderedImage
        }

        Image {
            id: artwork

            anchors.fill: parent
            source: root.visible && root.width > 0 ? root.artUrl : ""
            asynchronous: true
            retainWhileLoading: true
            cache: true
            fillMode: root.fillMode
            sourceSize: Qt.size(root.artPixelSize, root.artPixelSize)
        }
    }
}
