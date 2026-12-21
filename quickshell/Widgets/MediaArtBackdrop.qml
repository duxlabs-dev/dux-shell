import QtQuick
import QtQuick.Effects
import Quickshell.Services.Mpris
import Quickshell.Widgets
import qs.Common
import qs.Services

Item {
    id: root

    property MprisPlayer activePlayer
    property real radius: Theme.cornerRadius
    property real artOpacity: 0.7
    property real surfaceTint: 0.3
    property real stableHeight: 0
    property string artUrl: TrackArtService.resolvedArtUrl

    readonly property bool pinned: root.stableHeight > 0
    readonly property real anchorHeight: root.pinned ? root.stableHeight : root.height
    readonly property real blurExtent: Math.max(root.width, root.anchorHeight) * 1.1
    readonly property int blurDecodeSize: Math.min(384, Math.max(128, Math.ceil(root.blurExtent / 128) * 128))

    signal artReady

    readonly property bool hasArt: crossfade.hasArt
    readonly property bool anyReady: crossfade.anyReady
    readonly property bool transitioning: crossfade.transitioning
    readonly property bool onScreen: (parent?.visible ?? true) && (Window.window?.visible ?? false)

    visible: anyReady && (hasArt || opacity > 0)
    opacity: hasArt ? 1 : 0

    Behavior on opacity {
        enabled: root.anyReady && root.onScreen && !Theme.reduceMotion
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }
    }

    onOpacityChanged: crossfade.handleStackFadeOut()
    Component.onCompleted: crossfade.syncArt()

    ArtCrossfade {
        id: crossfade
        layerA: layerA
        layerB: layerB
        curArt: root.artUrl
        animate: root.onScreen && !Theme.reduceMotion
        stackOpacity: root.opacity
        onPromoted: root.artReady()
        onArtErrored: failedUrl => TrackArtService.reportArtError(failedUrl)
    }

    Item {
        anchors.fill: parent
        opacity: root.artOpacity
        layer.enabled: root.visible && root.onScreen

        BgBlurLayer {
            id: layerA
            front: crossfade.showA
        }

        BgBlurLayer {
            id: layerB
            front: !crossfade.showA
        }
    }

    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: Theme.cardSurface
        opacity: root.surfaceTint
    }

    component BgBlurLayer: ClippingRectangle {
        id: blurLayer
        property string art: ""
        property alias imageSource: layerImg.source
        property alias status: layerImg.status
        property string _loadedArt: ""
        readonly property bool ready: _loadedArt !== "" && _loadedArt === art
        readonly property bool revealing: fadeIn.running
        property bool front: false

        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        antialiasing: true
        z: front ? 1 : 0
        visible: ready && (front || root.transitioning)

        function syncLoaded() {
            if (art === "" || (status === Image.Error && imageSource.toString() === art) || (_loadedArt !== "" && _loadedArt !== art))
                _loadedArt = "";
            if (art !== "" && status === Image.Ready && imageSource.toString() === art)
                _loadedArt = art;
        }

        function reveal(fromOpacity) {
            syncLoaded();
            fadeIn.from = fromOpacity !== undefined ? fromOpacity : 0;
            fadeIn.restart();
        }

        function finishReveal() {
            syncLoaded();
            fadeIn.stop();
            opacity = 1;
        }

        NumberAnimation {
            id: fadeIn
            target: blurLayer
            property: "opacity"
            from: 0
            to: 1
            duration: Theme.expressiveDurations.expressiveEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }

        onArtChanged: syncLoaded()

        Image {
            id: layerImg
            width: root.blurExtent
            height: width
            source: blurLayer.art
            fillMode: Image.PreserveAspectCrop
            sourceSize: Qt.size(root.blurDecodeSize, root.blurDecodeSize)
            asynchronous: true
            retainWhileLoading: true
            cache: true
            visible: false
            onStatusChanged: {
                blurLayer.syncLoaded();
                crossfade.notifyLayerStatus(blurLayer);
            }
        }

        MultiEffect {
            x: (parent.width - width) / 2
            y: root.pinned ? 0 : (parent.height - height) / 2
            width: layerImg.width
            height: layerImg.height
            source: layerImg
            blurEnabled: root.visible && root.onScreen
            blurMax: 64
            blur: 0.8
            saturation: -0.2
            brightness: -0.25
        }
    }
}
