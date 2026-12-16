pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Widgets

Item {
    id: root

    property string artUrl: ""
    property int fillMode: Image.PreserveAspectCrop
    property bool keepLoaded: false
    property bool freezePixelSize: false
    property real placeholderIconSize: Math.min(width, height) * 0.46
    property real cornerRadius: Math.min(width, height) * 0.22
    readonly property real renderScale: Window.window?.devicePixelRatio ?? Screen.devicePixelRatio
    property int artPixelSize: 1
    readonly property bool hasRenderedImage: artwork.status === Image.Ready || (artwork.status === Image.Loading && artwork.implicitWidth > 0)
    readonly property bool showPlaceholder: !hasRenderedImage && (root.artUrl === "" || artwork.status === Image.Error)
    readonly property real aspectRatio: hasRenderedImage && artwork.implicitWidth > 0 && artwork.implicitHeight > 0 ? artwork.implicitWidth / artwork.implicitHeight : 1

    Binding {
        target: root
        property: "artPixelSize"
        value: Math.max(1, Math.round(Math.max(root.width, root.height) * root.renderScale))
        when: !root.freezePixelSize && root.width > 0 && artwork.status !== Image.Loading
        restoreMode: Binding.RestoreNone
    }

    ClippingRectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: root.showPlaceholder ? Theme.primaryContainer : "transparent"
        antialiasing: true

        DIcon {
            anchors.centerIn: parent
            name: "music_note"
            size: root.placeholderIconSize
            color: Theme.accentOnPrimaryContainer
            visible: root.showPlaceholder
        }

        Image {
            id: artwork

            anchors.fill: parent
            source: (root.visible || root.keepLoaded) && root.width > 0 ? root.artUrl : ""
            asynchronous: true
            retainWhileLoading: true
            cache: true
            fillMode: root.fillMode
            sourceSize: Qt.size(root.artPixelSize, root.artPixelSize)
        }
    }
}
