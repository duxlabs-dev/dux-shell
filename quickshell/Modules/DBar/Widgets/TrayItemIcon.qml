import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets

Item {
    id: root

    property var tray: null
    property var trayItem: null
    property bool onNotch: tray?.notchBlackoutActive ?? false
    property string source: ""
    property real iconSize: tray ? tray.trayIconSize : 16
    property bool iconTintEnabled: tray ? tray.trayIconTintEnabled : false
    property real iconSaturation: tray ? tray.trayIconSaturation : 0
    property real iconColorization: tray ? tray.trayIconColorization : 0
    property color iconTintColor: tray ? (onNotch ? tray.trayIconTintColor : (tray.plainTrayIconTintColor ?? tray.trayIconTintColor)) : "transparent"
    property color iconColor: tray ? (onNotch ? (tray.trayIconColor ?? Theme.widgetIconColor) : Theme.widgetIconColor) : Theme.widgetIconColor
    // The tint modes tint a neutral icon, and a near-black one would hide the tint on a light surface.
    readonly property color drawnIconColor: {
        if (!iconTintEnabled)
            return iconColor;
        if (onNotch)
            return Theme.notchSurfaceText;
        return iconColorization > 0 && Theme.lightSurfaces ? Theme.surfaceVariantText : Theme.surfaceText;
    }
    property color fallbackTextColor: tray ? (onNotch ? (tray.trayTextColor ?? Theme.widgetTextColor) : Theme.widgetTextColor) : Theme.widgetTextColor
    property real fallbackTextSize: 10
    property string fallbackSource: ""
    property bool hasImage: false
    property real loadScale: 1

    onSourceChanged: fallbackSource = ""

    IconImage {
        id: iconImg
        anchors.centerIn: parent
        width: root.iconSize
        height: root.iconSize
        source: TrayMenuManager.coloredIcon(root.fallbackSource || root.source, root.drawnIconColor)
        asynchronous: true
        // Pixmap-backed items get a new URL on every icon update; keep the old frame instead of flashing the fallback.
        backer.retainWhileLoading: true
        backer.sourceSize: {
            const size = root.loadScale > 1 ? DCommon.Paths.iconSourceSize(iconImg.source, root.iconSize, Screen.devicePixelRatio, root.loadScale) : DCommon.Paths.iconLoadSize(iconImg.source, root.iconSize, Screen.devicePixelRatio);
            return Qt.size(size, size);
        }
        onStatusChanged: {
            if (status !== Image.Loading)
                root.hasImage = status === Image.Ready;
            if (status !== Image.Error || root.fallbackSource)
                return;
            const requested = root.source;
            TrayMenuManager.resolveIconFallback(root.trayItem?.icon, url => {
                if (root.source !== requested)
                    return;
                root.fallbackSource = url;
            });
        }
        smooth: true
        mipmap: true
        visible: status === Image.Ready || (status === Image.Loading && root.hasImage)
        layer.enabled: root.iconTintEnabled
        layer.textureSize: root.loadScale > 1 ? Qt.size(Math.ceil(width * root.loadScale * Screen.devicePixelRatio), Math.ceil(height * root.loadScale * Screen.devicePixelRatio)) : Qt.size(0, 0)
        layer.effect: MultiEffect {
            saturation: root.iconSaturation
            colorization: root.iconColorization
            colorizationColor: root.iconTintColor
        }
    }

    StyledText {
        anchors.centerIn: parent
        visible: !iconImg.visible
        text: {
            const itemId = root.trayItem?.id || "";
            if (!itemId)
                return "?";
            return itemId.charAt(0).toUpperCase();
        }
        font.pixelSize: root.fallbackTextSize
        color: root.fallbackTextColor
    }
}
