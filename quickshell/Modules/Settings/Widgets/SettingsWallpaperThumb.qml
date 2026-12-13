import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets

Rectangle {
    id: root

    property string path: ""
    property string placeholderIcon: "image"
    property string emptyText: I18n.tr("Not set", "wallpaper not set label")
    property bool showMaterial: false
    property var materialComposition: null
    property bool allowColor: true
    property bool clearable: path !== ""
    property string fillModeName: ""
    property real blur: 0
    property real blurMax: 0
    // Set to make a body click emit activated() instead of browse(); the icon joins the hover actions.
    property string activateIcon: ""
    property string activateText: ""
    // false shows the picture only: no actions, no click target, no Tab stop.
    property bool interactive: true
    property bool showFocusRing: true
    default property alias overlay: overlayLayer.data

    readonly property bool isColor: path.startsWith("#")
    readonly property bool isImage: path !== "" && !isColor
    readonly property bool isMaterial: showMaterial && path === ""
    readonly property string fileName: path !== "" ? path.split("/").pop() : (showMaterial ? I18n.tr("Material", "wallpaper type") : emptyText)
    readonly property bool keyboardInside: activeFocus || activateButton.activeFocus || browseButton.activeFocus || colorButton.activeFocus || clearButton.activeFocus
    readonly property bool actionsShown: interactive && (hoverArea.containsMouse || keyboardInside)

    signal browse
    signal pickColor
    signal clear
    signal activated

    height: width * SettingsMetrics.wallpaperThumbRatio
    radius: Theme.cornerRadiusM
    color: isColor ? path : SettingsMetrics.controlColor
    activeFocusOnTab: interactive
    Accessible.role: interactive ? Accessible.Button : Accessible.Graphic
    Accessible.name: activateIcon !== "" ? activateText : fileName
    Accessible.onPressAction: activate()
    Keys.onSpacePressed: activate()
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()

    function activate() {
        if (!interactive)
            return;
        if (activateIcon !== "")
            activated();
        else
            browse();
    }

    ClippingRectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"

        Item {
            anchors.fill: parent

            layer.enabled: root.blur > 0
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                blurEnabled: true
                blur: root.blur
                blurMax: root.blurMax
                blurMultiplier: 1
            }

            Loader {
                anchors.fill: parent
                active: root.showMaterial && !root.isColor && (!root.isImage || imageLoader.item?.status === Image.Error)
                sourceComponent: MaterialWallpaper {
                    composition: root.materialComposition
                }
            }

            Loader {
                id: imageLoader
                anchors.fill: parent
                active: root.isImage
                sourceComponent: root.fillModeName !== "" ? fittedImage : cachedImage
            }
        }

        Item {
            id: overlayLayer
            anchors.fill: parent
        }
    }

    Component {
        id: cachedImage

        CachingImage {
            imagePath: VideoWallpaperService.imageFor(root.path)
            maxCacheSize: SettingsMetrics.wallpaperThumbCache
            asynchronous: false
            animate: false
        }
    }

    // The thumb cache stores a cropped render keyed by path, so another fill mode would read the wrong crop.
    Component {
        id: fittedImage

        Image {
            source: "file://" + VideoWallpaperService.imageFor(root.path).split("/").map(encodeURIComponent).join("/")
            sourceSize: Qt.size(imageLoader.width * Screen.devicePixelRatio, imageLoader.height * Screen.devicePixelRatio)
            fillMode: Theme.getFillMode(root.fillModeName)
            asynchronous: true
            retainWhileLoading: true
        }
    }

    DIcon {
        anchors.centerIn: parent
        name: root.placeholderIcon
        size: Theme.iconSizeLarge
        color: Theme.surfaceVariantText
        visible: !root.showMaterial && !root.isColor && (!root.isImage || imageLoader.item?.status === Image.Error)
    }

    MouseArea {
        anchors.fill: parent
        enabled: root.interactive
        onClicked: root.activate()
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: Theme.withAlpha(Theme.scrimColor, Theme.scrimAlpha)
        // Focus on the thumb reveals the actions, so Tab can reach them.
        opacity: root.actionsShown ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: SettingsMetrics.fadeDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }

        Row {
            anchors.centerIn: parent
            spacing: Theme.spacingS

            DActionButton {
                id: activateButton
                buttonSize: Theme.iconButtonSize
                iconName: root.activateIcon
                iconSize: Theme.iconSizeMedium
                backgroundColor: SettingsMetrics.controlSurface
                iconColor: Theme.surfaceText
                visible: root.activateIcon !== ""
                tooltipText: root.activateText
                onClicked: root.activated()
            }

            DActionButton {
                id: browseButton
                buttonSize: Theme.iconButtonSize
                iconName: "folder_open"
                iconSize: Theme.iconSizeMedium
                backgroundColor: SettingsMetrics.controlSurface
                iconColor: Theme.surfaceText
                Accessible.name: I18n.tr("Browse")
                onClicked: root.browse()
            }

            DActionButton {
                id: colorButton
                buttonSize: Theme.iconButtonSize
                iconName: "palette"
                iconSize: Theme.iconSizeMedium
                backgroundColor: SettingsMetrics.controlSurface
                iconColor: Theme.surfaceText
                visible: root.allowColor
                tooltipText: I18n.tr("Custom")
                onClicked: root.pickColor()
            }

            DActionButton {
                id: clearButton
                buttonSize: Theme.iconButtonSize
                iconName: "close"
                iconSize: Theme.iconSizeMedium
                backgroundColor: SettingsMetrics.controlSurface
                iconColor: Theme.error
                visible: root.clearable
                Accessible.name: I18n.tr("Clear")
                onClicked: root.clear()
            }
        }
    }

    FocusRing {
        visible: root.showFocusRing && root.activeFocus
    }

    MouseArea {
        id: hoverArea
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        cursorShape: Qt.PointingHandCursor
    }
}
