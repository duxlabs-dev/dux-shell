pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Widgets

Item {
    id: root

    property string artUrl: ""
    property int fillMode: Image.PreserveAspectCrop
    property bool keepLoaded: false
    property bool freezePixelSize: false
    property real placeholderIconSize: Math.min(width, height) * 0.46
    property real cornerRadius: Math.min(width, height) * 0.22
    property bool animated: false
    readonly property real renderScale: Window.window?.devicePixelRatio ?? Screen.devicePixelRatio
    property int artPixelSize: 1
    readonly property string curArt: (root.visible || root.keepLoaded) && root.artPixelSize > 1 ? root.artUrl : ""
    property bool placeholderLatched: artUrl === ""
    readonly property bool hasArt: crossfade.hasArt
    readonly property bool anyReady: crossfade.anyReady
    readonly property bool transitioning: crossfade.transitioning
    readonly property bool effectiveAnimated: root.animated && !Theme.reduceMotion && root.visible && (Window.window?.visible ?? false)
    readonly property bool coverOpaque: artStack.visible && artStack.opacity >= 1 && ((layerA.visible && !layerA.revealing) || (layerB.visible && !layerB.revealing))
    readonly property bool showPlaceholder: !root.coverOpaque && root.placeholderLatched
    readonly property real aspectRatio: {
        const front = crossfade.front;
        return front.ready && front.implicitWidth > 0 && front.implicitHeight > 0 ? front.implicitWidth / front.implicitHeight : 1;
    }

    function syncArtPixelSize() {
        if (width <= 0 || layerA.status === Image.Loading || layerB.status === Image.Loading)
            return;
        if (freezePixelSize && artPixelSize > 1)
            return;
        artPixelSize = Math.max(1, Math.round(Math.max(width, height) * renderScale));
    }

    function syncPlaceholderLatch() {
        if (root.visible || root.keepLoaded) {
            if (root.artUrl === "" || !root.anyReady || crossfade.artFailed || crossfade.retiring)
                root.placeholderLatched = true;
            else if (root.coverOpaque)
                root.placeholderLatched = false;
        } else {
            root.placeholderLatched = (root.artUrl === "" || !root.anyReady);
        }
    }

    onWidthChanged: Qt.callLater(syncArtPixelSize)
    onHeightChanged: Qt.callLater(syncArtPixelSize)
    onRenderScaleChanged: syncArtPixelSize()
    onFreezePixelSizeChanged: syncArtPixelSize()
    onArtUrlChanged: syncPlaceholderLatch()
    onAnyReadyChanged: syncPlaceholderLatch()
    onCoverOpaqueChanged: {
        if (coverOpaque)
            placeholderLatched = false;
    }

    onVisibleChanged: {
        if (visible) {
            syncArtPixelSize();
            syncPlaceholderLatch();
            return;
        }
        crossfade.settle();
        syncPlaceholderLatch();
    }

    Component.onCompleted: {
        syncArtPixelSize();
        syncPlaceholderLatch();
        crossfade.syncArt();
    }

    ArtCrossfade {
        id: crossfade
        layerA: layerA
        layerB: layerB
        curArt: root.curArt
        animate: root.effectiveAnimated
        unloadOnSettle: !root.visible && !root.keepLoaded
        stackOpacity: artStack.opacity
        skipInitialReveal: !root.placeholderLatched
        onArtFailedChanged: root.syncPlaceholderLatch()
        onRetiringChanged: root.syncPlaceholderLatch()
        onArtErrored: failedUrl => TrackArtService.reportArtError(failedUrl)
    }

    ClippingRectangle {
        anchors.fill: parent
        radius: root.cornerRadius
        color: root.showPlaceholder ? Theme.primaryContainer : "transparent"
        antialiasing: true

        Behavior on color {
            enabled: root.effectiveAnimated
            ColorAnimation {
                duration: Theme.expressiveDurations.expressiveEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }

        DIcon {
            anchors.centerIn: parent
            name: "music_note"
            size: root.placeholderIconSize
            color: Theme.accentOnPrimaryContainer
            visible: root.showPlaceholder
        }

        Item {
            id: artStack

            anchors.fill: parent
            visible: root.anyReady && (root.hasArt || opacity > 0)
            opacity: root.hasArt ? 1 : 0

            Behavior on opacity {
                enabled: root.effectiveAnimated && root.anyReady
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                }
            }

            ArtLayer {
                id: layerA
                front: crossfade.showA
            }

            ArtLayer {
                id: layerB
                front: !crossfade.showA
            }
        }
    }

    component ArtLayer: Image {
        id: artLayer

        property bool front: false
        property string art: ""
        property alias imageSource: artLayer.source
        property string _loadedArt: ""
        readonly property bool ready: _loadedArt !== "" && _loadedArt === art
        readonly property bool revealing: fadeIn.running

        anchors.fill: parent
        source: root.artPixelSize > 1 ? art : ""
        asynchronous: true
        retainWhileLoading: true
        cache: true
        fillMode: root.fillMode
        sourceSize: Qt.size(root.artPixelSize, root.artPixelSize)
        z: front ? 1 : 0
        visible: ready && (front || root.transitioning)

        function syncLoaded() {
            if (art === "" || (status === Image.Error && source.toString() === art) || (_loadedArt !== "" && _loadedArt !== art))
                _loadedArt = "";
            if (art !== "" && status === Image.Ready && source.toString() === art)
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
            target: artLayer
            property: "opacity"
            from: 0
            to: 1
            duration: Theme.expressiveDurations.expressiveEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }

        onArtChanged: syncLoaded()

        onStatusChanged: {
            root.syncArtPixelSize();
            syncLoaded();
            crossfade.notifyLayerStatus(artLayer);
        }
    }
}
