pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Window
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Widgets
import "../../../Common/WallpaperPosition.js" as WallpaperPosition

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
    property real posX: 50
    property real posY: 50
    property real zoomScale: 1.0
    property bool repositionable: false
    property bool canUndo: false
    property string monitorKey: ""
    property real blur: 0
    property real blurMax: 0
    property string activateIcon: ""
    property string activateText: ""
    property bool clickActivates: activateIcon !== ""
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
    readonly property string activeOverflowAxis: imageLoader.item?.overflowAxis ?? "none"
    readonly property bool usesPositionedPreview: isImage && !VideoWallpaperService.isVideo(path) && (repositionable || !WallpaperPosition.isDefault(posX, posY, zoomScale))
    readonly property bool useCachedThumb: (fillModeName === "" || fillModeName === "Fill") && !usesPositionedPreview
    readonly property bool canDrag: interactive && repositionable && isImage && (imageLoader.item?.interactionReady ?? false) && activeOverflowAxis !== "none"
    readonly property bool dragging: dragArea.dragging
    readonly property bool keyboardFocused: activeFocus && !pointerFocused
    readonly property string cropAspect: {
        if (aspectRatio > 0)
            return aspectRatio.toFixed(2);
        if (width <= 0 || height <= 0)
            return "";
        return (width / height).toFixed(2);
    }
    readonly property bool keyboardInside: keyboardFocused || undoButton.visualFocus || browseButton.visualFocus || colorButton.visualFocus || activateButton.visualFocus || clearButton.visualFocus
    readonly property bool actionsShown: interactive && !dragArea.dragging && (hover.hovered || keyboardInside)

    signal browse
    signal pickColor
    signal clear
    signal activated
    signal positionDragged(real posX, real posY)
    signal positionCommitted(real posX, real posY)
    signal dragCanceled
    signal undoRequested

    height: width * SettingsMetrics.wallpaperThumbRatio
    activeFocusOnTab: interactive
    Accessible.role: interactive ? Accessible.Button : Accessible.Graphic
    Accessible.name: clickActivates ? activateText : fileName
    Accessible.onPressAction: activate()
    Keys.onSpacePressed: activate()
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()
    onActiveFocusChanged: {
        if (!activeFocus)
            pointerFocused = false;
    }

    Keys.onPressed: event => {
        const mods = event.modifiers & ~Qt.KeypadModifier;
        if (!root.canDrag || mods !== Qt.ShiftModifier)
            return;
        const canX = root.activeOverflowAxis === "x" || root.activeOverflowAxis === "both";
        const canY = root.activeOverflowAxis === "y" || root.activeOverflowAxis === "both";
        let nextX = root.posX;
        let nextY = root.posY;
        if (event.key === Qt.Key_Left && canX)
            nextX = WallpaperPosition.clamp(root.posX - 5, root.posX);
        else if (event.key === Qt.Key_Right && canX)
            nextX = WallpaperPosition.clamp(root.posX + 5, root.posX);
        else if (event.key === Qt.Key_Up && canY)
            nextY = WallpaperPosition.clamp(root.posY - 5, root.posY);
        else if (event.key === Qt.Key_Down && canY)
            nextY = WallpaperPosition.clamp(root.posY + 5, root.posY);
        else
            return;
        event.accepted = true;
        if (nextX !== root.posX || nextY !== root.posY)
            root.positionCommitted(nextX, nextY);
    }

    function activate() {
        if (!interactive)
            return;
        if (clickActivates)
            activated();
        else
            browse();
    }

    function cancelDrag() {
        if (dragArea.dragging || dragArea.pressed) {
            dragArea.dragging = false;
            dragArea.aborted = true;
            dragArea.snappedCenterX = false;
            dragArea.snappedCenterY = false;
            root.dragCanceled();
        }
    }

    onPathChanged: {
        cancelDrag();
        imageLoader.item?.requestSync?.();
    }
    onFillModeNameChanged: {
        cancelDrag();
        imageLoader.item?.requestSync?.();
    }
    onMonitorKeyChanged: {
        cancelDrag();
        imageLoader.item?.requestSync?.();
    }
    onPosXChanged: imageLoader.item?.requestSync?.()
    onPosYChanged: imageLoader.item?.requestSync?.()
    onZoomScaleChanged: imageLoader.item?.requestSync?.()
    onCanDragChanged: {
        if (!canDrag)
            cancelDrag();
    }
    onVisibleChanged: {
        if (!visible)
            cancelDrag();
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
                sourceComponent: root.useCachedThumb ? cachedImage : fittedImage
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
            visible: !root.showMaterial && !root.isColor && (!root.isImage || imageLoader.item?.status === Image.Error || (imageLoader.item?.emptyResolved ?? false))
        }

        Rectangle {
            visible: dragArea.dragging && dragArea.snappedCenterX
            x: Math.round(parent.width / 2)
            y: 0
            width: Theme.dividerWidth
            height: parent.height
            color: Theme.withAlpha(Theme.contrastLight, 0.7)
        }

        Rectangle {
            visible: dragArea.dragging && dragArea.snappedCenterY
            x: 0
            y: Math.round(parent.height / 2)
            width: parent.width
            height: Theme.dividerWidth
            color: Theme.withAlpha(Theme.contrastLight, 0.7)
        }

        MouseArea {
            id: dragArea

            property bool dragging: false
            property bool aborted: false
            property real pressX: 0
            property real pressY: 0
            property real startPosX: 50
            property real startPosY: 50
            property real livePosX: 50
            property real livePosY: 50
            property bool snappedCenterX: false
            property bool snappedCenterY: false

            anchors.fill: parent
            enabled: root.interactive
            preventStealing: root.canDrag
            cursorShape: dragging ? Qt.ClosedHandCursor : (root.canDrag ? Qt.OpenHandCursor : Qt.PointingHandCursor)

            onPressed: mouse => {
                if (root.canDrag) {
                    root.pointerFocused = true;
                    root.forceActiveFocus(Qt.MouseFocusReason);
                } else {
                    root.pointerFocused = root.activeFocus;
                }
                pressX = mouse.x;
                pressY = mouse.y;
                startPosX = root.posX;
                startPosY = root.posY;
                livePosX = root.posX;
                livePosY = root.posY;
                dragging = false;
                aborted = false;
                snappedCenterX = false;
                snappedCenterY = false;
            }

            onPositionChanged: mouse => {
                if (!pressed || aborted || !root.canDrag)
                    return;
                const dx = mouse.x - pressX;
                const dy = mouse.y - pressY;
                if (!dragging) {
                    if (Math.hypot(dx, dy) < Qt.styleHints.startDragDistance)
                        return;
                    dragging = true;
                }
                const geom = imageLoader.item?.geom;
                const paintedW = geom?.width ?? width;
                const paintedH = geom?.height ?? height;
                const nextX = WallpaperPosition.dragDelta(startPosX, dx, paintedW, width, 1.5, 5);
                const nextY = WallpaperPosition.dragDelta(startPosY, dy, paintedH, height, 1.5, 5);
                livePosX = nextX;
                livePosY = nextY;
                snappedCenterX = paintedW > width + 0.5 && Math.abs(nextX - 50) < 0.05;
                snappedCenterY = paintedH > height + 0.5 && Math.abs(nextY - 50) < 0.05;
                root.positionDragged(nextX, nextY);
            }

            onReleased: mouse => {
                if (aborted) {
                    aborted = false;
                    return;
                }
                if (dragging) {
                    dragging = false;
                    snappedCenterX = false;
                    snappedCenterY = false;
                    root.positionCommitted(livePosX, livePosY);
                    return;
                }
                if (mouse.x < 0 || mouse.x > width || mouse.y < 0 || mouse.y > height)
                    return;
                root.activate();
            }

            onCanceled: {
                if (aborted || !visible) {
                    aborted = false;
                    if (dragging) {
                        dragging = false;
                        snappedCenterX = false;
                        snappedCenterY = false;
                        root.dragCanceled();
                    }
                    return;
                }
                if (!dragging)
                    return;
                dragging = false;
                snappedCenterX = false;
                snappedCenterY = false;
                root.positionCommitted(livePosX, livePosY);
            }
        }

        Rectangle {
            anchors.fill: parent
            color: root.canDrag ? "transparent" : Theme.withAlpha(Theme.scrimColor, Theme.scrimAlpha)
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
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Theme.spacingS
                spacing: Theme.spacingS

                HoverHandler {
                    enabled: parent.visible
                    cursorShape: Qt.PointingHandCursor
                }

                DActionButton {
                    id: undoButton
                    buttonSize: Theme.iconButtonSize
                    iconName: "undo"
                    iconSize: Theme.iconSizeMedium
                    backgroundColor: SettingsMetrics.controlSurface
                    iconColor: Theme.surfaceText
                    visible: root.canUndo && root.repositionable
                    Accessible.name: I18n.tr("Undo", "revert last wallpaper position change")
                    onClicked: root.undoRequested()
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

        Rectangle {
            id: dragBadge

            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.spacingS
            width: Theme.iconSize
            height: Theme.iconSize
            radius: Theme.cornerRadiusS
            color: Theme.withAlpha(Theme.scrimColor, Theme.scrimAlpha)
            visible: root.canDrag && hover.hovered && !dragArea.dragging

            DIcon {
                anchors.centerIn: parent
                name: "open_with"
                size: Theme.iconSizeSmall
                color: Theme.contrastLight
            }
        }

        Rectangle {
            id: posBadge

            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.spacingS
            width: posBadgeText.implicitWidth + Theme.spacingS * 2
            height: posBadgeText.implicitHeight + Theme.spacingXS * 2
            radius: Theme.cornerRadiusS
            color: Theme.withAlpha(Theme.scrimColor, Theme.scrimAlpha)
            visible: dragArea.dragging

            StyledText {
                id: posBadgeText
                anchors.centerIn: parent
                text: {
                    if (root.activeOverflowAxis === "both")
                        return Math.round(root.posX) + "% · " + Math.round(root.posY) + "%";
                    if (root.activeOverflowAxis === "y")
                        return Math.round(root.posY) + "%";
                    return Math.round(root.posX) + "%";
                }
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.contrastLight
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

        Item {
            id: stage

            readonly property string resolvedPath: VideoWallpaperService.imageFor(root.path)
            readonly property bool emptyResolved: resolvedPath === "" && !VideoWallpaperService.framePending(root.path)
            readonly property url targetUrl: resolvedPath ? "file://" + resolvedPath.split("/").map(encodeURIComponent).join("/") : ""
            readonly property string targetUrlKey: targetUrl.toString()
            readonly property int thumbDecodeDim: Math.min(8192, Math.max(1024, Math.round(SettingsMetrics.wallpaperThumbCache * Screen.devicePixelRatio)))
            property int activeSlot: 0
            property bool _completed: false
            property bool _syncQueued: false
            property string _pendingUrlKey: ""
            readonly property var activeItem: activeSlot === 0 ? slotA : slotB
            readonly property var stagingItem: activeSlot === 0 ? slotB : slotA
            readonly property bool interactionReady: _pendingUrlKey === "" && activeItem.readyForDisplay
            readonly property string overflowAxis: activeItem.overflowAxis
            readonly property int status: activeItem.status
            readonly property var geom: activeItem.geom

            onTargetUrlKeyChanged: requestSync()

            function _applyConfig(slot) {
                slot.fillModeName = root.fillModeName || "Fill";
                slot.posX = root.posX;
                slot.posY = root.posY;
                slot.zoomScale = root.zoomScale;
            }

            function requestSync() {
                if (!_completed)
                    return;
                if (dragArea.dragging && _pendingUrlKey === "" && activeItem.source.toString() === targetUrlKey) {
                    _applyConfig(activeItem);
                    return;
                }
                if (_syncQueued)
                    return;
                _syncQueued = true;
                Qt.callLater(_flushSync);
            }

            function _onSlotSettled(slotIndex, slot) {
                if (!_pendingUrlKey || activeSlot === slotIndex || slot.source.toString() !== _pendingUrlKey)
                    return;
                if (slot.status === Image.Error) {
                    _pendingUrlKey = "";
                    activeSlot = slotIndex;
                    activeItem.opacity = 1;
                    activeItem.z = 1;
                    stagingItem.opacity = 0;
                    stagingItem.z = 0;
                    stagingItem.source = "";
                    return;
                }
                if (!slot.readyForDisplay)
                    return;
                _pendingUrlKey = "";
                activeSlot = slotIndex;
                _applyConfig(activeItem);
                crossfadeAnim.from = 0;
                crossfadeAnim.duration = SettingsMetrics.fadeDuration;
                crossfadeAnim.target = activeItem;
                crossfadeAnim.restart();
            }

            function _finishCrossfade() {
                activeItem.opacity = 1;
                activeItem.z = 1;
                stagingItem.opacity = 0;
                stagingItem.z = 0;
                stagingItem.source = "";
            }

            function _finishFadeOut() {
                stagingItem.opacity = 0;
                stagingItem.z = 0;
                stagingItem.source = "";
                activeItem.opacity = 1;
                activeItem.z = 1;
            }

            function _flushSync() {
                _syncQueued = false;
                if (!targetUrlKey) {
                    crossfadeAnim.stop();
                    fadeOutAnim.stop();
                    _pendingUrlKey = "";
                    activeSlot = 0;
                    slotA.source = "";
                    slotA.opacity = 1;
                    slotA.z = 1;
                    slotB.source = "";
                    slotB.opacity = 0;
                    slotB.z = 0;
                    return;
                }

                if (targetUrlKey === activeItem.source.toString()) {
                    crossfadeAnim.stop();
                    _pendingUrlKey = "";
                    _applyConfig(activeItem);
                    if (activeItem.status === Image.Error) {
                        activeItem.source = "";
                        activeItem.source = targetUrl;
                    }
                    activeItem.opacity = 1;
                    activeItem.z = 1;
                    if (!fadeOutAnim.running) {
                        stagingItem.opacity = 0;
                        stagingItem.z = 0;
                        stagingItem.source = "";
                    }
                    return;
                }

                if (targetUrlKey === stagingItem.source.toString() && stagingItem.readyForDisplay) {
                    if (stagingItem.opacity >= 0.99) {
                        crossfadeAnim.stop();
                        fadeOutAnim.stop();
                        _pendingUrlKey = "";
                        activeSlot = activeSlot === 0 ? 1 : 0;
                        _applyConfig(activeItem);
                        if (stagingItem.opacity <= 0) {
                            _finishFadeOut();
                            return;
                        }
                        activeItem.opacity = 1;
                        activeItem.z = 1;
                        stagingItem.z = 2;
                        fadeOutAnim.from = stagingItem.opacity;
                        fadeOutAnim.duration = Math.max(1, Math.round(SettingsMetrics.fadeDuration * stagingItem.opacity));
                        fadeOutAnim.target = stagingItem;
                        fadeOutAnim.restart();
                        return;
                    }
                    if (fadeOutAnim.running && activeItem.opacity >= 0.99) {
                        crossfadeAnim.stop();
                        fadeOutAnim.stop();
                        _pendingUrlKey = "";
                        activeSlot = activeSlot === 0 ? 1 : 0;
                        _applyConfig(activeItem);
                        activeItem.z = 2;
                        stagingItem.opacity = 1;
                        stagingItem.z = 1;
                        crossfadeAnim.from = activeItem.opacity;
                        crossfadeAnim.duration = Math.max(1, Math.round(SettingsMetrics.fadeDuration * (1 - activeItem.opacity)));
                        crossfadeAnim.target = activeItem;
                        crossfadeAnim.restart();
                        return;
                    }
                }

                crossfadeAnim.stop();
                fadeOutAnim.stop();
                if (!activeItem.source.toString()) {
                    _pendingUrlKey = "";
                    _applyConfig(activeItem);
                    activeItem.opacity = 1;
                    activeItem.z = 1;
                    activeItem.source = targetUrl;
                    stagingItem.opacity = 0;
                    stagingItem.z = 0;
                    stagingItem.source = "";
                    return;
                }

                activeItem.opacity = 1;
                activeItem.z = 1;
                const nextSlot = stagingItem;
                const nextIdx = activeSlot === 0 ? 1 : 0;
                _pendingUrlKey = targetUrlKey;
                _applyConfig(nextSlot);
                nextSlot.opacity = 0;
                nextSlot.z = 2;
                if (nextSlot.source.toString() && (nextSlot.source.toString() !== targetUrlKey || nextSlot.status === Image.Error))
                    nextSlot.source = "";
                if (nextSlot.source.toString() !== targetUrlKey)
                    nextSlot.source = targetUrl;
                if (_pendingUrlKey === targetUrlKey && (nextSlot.readyForDisplay || nextSlot.status === Image.Error))
                    _onSlotSettled(nextIdx, nextSlot);
            }

            Component.onCompleted: {
                _completed = true;
                activeSlot = 0;
                slotA.opacity = 1;
                slotA.z = 1;
                slotB.opacity = 0;
                slotB.z = 0;
                if (targetUrlKey) {
                    _applyConfig(slotA);
                    slotA.source = targetUrl;
                }
            }

            NumberAnimation {
                id: crossfadeAnim
                property: "opacity"
                from: 0
                to: 1
                duration: SettingsMetrics.fadeDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                onFinished: stage._finishCrossfade()
            }

            NumberAnimation {
                id: fadeOutAnim
                property: "opacity"
                to: 0
                duration: SettingsMetrics.fadeDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                onFinished: stage._finishFadeOut()
            }

            PositionedWallpaper {
                id: slotA

                anchors.fill: parent
                fixedSourceSize: Qt.size(stage.thumbDecodeDim, stage.thumbDecodeDim)
                pixelRatio: Screen.devicePixelRatio
                asynchronous: true
                retainWhileLoading: true

                onReadyForDisplayChanged: stage._onSlotSettled(0, slotA)
                onStatusChanged: stage._onSlotSettled(0, slotA)
            }

            PositionedWallpaper {
                id: slotB

                anchors.fill: parent
                fixedSourceSize: Qt.size(stage.thumbDecodeDim, stage.thumbDecodeDim)
                pixelRatio: Screen.devicePixelRatio
                asynchronous: true
                retainWhileLoading: true

                onReadyForDisplayChanged: stage._onSlotSettled(1, slotB)
                onStatusChanged: stage._onSlotSettled(1, slotB)
            }
        }
    }

    FocusRing {
        visible: root.showFocusRing && root.keyboardFocused
    }

    // A MouseArea misses the hover enter when its page arrives under a resting pointer.
    HoverHandler {
        id: hover
        enabled: root.interactive
    }
}
