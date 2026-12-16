pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets

Item {
    id: root

    property real radius: Theme.cornerRadiusM
    property string path: ""
    property string placeholderIcon: "image"
    property string emptyText: I18n.tr("Not set", "wallpaper not set label")
    property bool showMaterial: false
    property var materialComposition: null
    property bool materialLight: Theme.isLightMode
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
    property bool pointerFocused: false
    // Set when width / height follows a display, so the crop cache key stays put while the size settles.
    property real aspectRatio: 0
    default property alias overlay: overlayLayer.data

    readonly property bool isColor: path.startsWith("#")
    readonly property bool isImage: path !== "" && !isColor
    readonly property bool isMaterial: showMaterial && path === ""
    readonly property string fileName: {
        if (path !== "")
            return path.split("/").pop();
        if (showMaterial)
            return I18n.tr("Material", "wallpaper type");
        return emptyText;
    }
    readonly property bool keyboardFocused: activeFocus && !pointerFocused
    readonly property string cropAspect: {
        if (aspectRatio > 0)
            return aspectRatio.toFixed(2);
        if (width <= 0 || height <= 0)
            return "";
        return (width / height).toFixed(2);
    }
    readonly property bool keyboardInside: activeFocus || activateButton.visualFocus || browseButton.visualFocus || colorButton.visualFocus || clearButton.visualFocus
    readonly property bool actionsShown: interactive && (hover.hovered || keyboardInside)

    signal browse
    signal pickColor
    signal clear
    signal activated

    height: width * SettingsMetrics.wallpaperThumbRatio
    activeFocusOnTab: interactive
    Accessible.role: interactive ? Accessible.Button : Accessible.Graphic
    Accessible.name: activateIcon !== "" ? activateText : fileName
    Accessible.onPressAction: activate()
    Keys.onSpacePressed: activate()
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()
    onActiveFocusChanged: {
        if (!activeFocus)
            pointerFocused = false;
    }

    function activate() {
        if (!interactive)
            return;
        if (activateIcon !== "")
            activated();
        else
            browse();
    }

    RoundedClip {
        anchors.fill: parent
        radius: root.radius

        StyledRect {
            anchors.fill: parent
            radius: 0
            color: root.isColor ? root.path : SettingsMetrics.controlColor
        }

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
                    light: root.materialLight
                }
            }

            Loader {
                id: imageLoader
                anchors.fill: parent
                active: root.isImage
                sourceComponent: root.fillModeName === "" || root.fillModeName === "Fill" ? cachedImage : fittedImage
            }
        }

        Item {
            id: overlayLayer
            anchors.fill: parent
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
            onClicked: {
                root.pointerFocused = root.activeFocus;
                root.activate();
            }
        }

        Rectangle {
            anchors.fill: parent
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
    }

    Component {
        id: cachedImage

        CachingImage {
            imagePath: cacheVariant !== "" ? VideoWallpaperService.imageFor(root.path) : ""
            maxCacheSize: SettingsMetrics.wallpaperThumbCache
            cacheVariant: root.cropAspect
            syncCacheHits: true
            cacheOpaque: true
            retainWhileLoading: true
            animate: false
        }
    }

    // The thumb cache stores a cropped render keyed by path and aspect, so another fill mode would read the wrong crop.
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

    FocusRing {
        visible: root.showFocusRing && root.keyboardFocused
    }

    // A MouseArea misses the hover enter when its page arrives under a resting pointer.
    HoverHandler {
        id: hover
        enabled: root.interactive
        cursorShape: Qt.PointingHandCursor
    }
}
