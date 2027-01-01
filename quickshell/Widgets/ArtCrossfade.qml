pragma ComponentBehavior: Bound

import QtQuick

QtObject {
    id: root

    required property Item layerA
    required property Item layerB

    property string curArt: ""
    property bool animate: true
    property bool unloadOnSettle: false
    property real stackOpacity: 1
    property bool skipInitialReveal: false

    property bool showA: true
    property bool artFailed: false
    property bool retiring: false
    property Item _pendingLayer: null

    readonly property Item front: showA ? layerA : layerB
    readonly property Item back: showA ? layerB : layerA
    readonly property bool hasArt: curArt !== "" && !artFailed && !retiring
    readonly property bool anyReady: layerA.ready || layerB.ready
    readonly property bool transitioning: layerA.revealing || layerB.revealing

    signal promoted
    signal artErrored(string failedUrl)

    function _layerSourceMatches(layer) {
        if (!layer || layer.art === "")
            return false;
        const src = layer.imageSource !== undefined ? layer.imageSource : layer.source;
        return src === undefined || src.toString() === layer.art;
    }

    function _isImageReady(layer) {
        return _layerSourceMatches(layer) && layer.status === Image.Ready;
    }

    function _isErrored(layer) {
        return _layerSourceMatches(layer) && layer.status === Image.Error;
    }

    property Timer _promoteTimer: Timer {
        interval: 0
        onTriggered: {
            const target = root._pendingLayer;
            root._pendingLayer = null;
            if (target)
                root.promote(target);
        }
    }

    onCurArtChanged: {
        artFailed = false;
        syncArt();
    }

    onTransitioningChanged: {
        if (transitioning)
            return;
        if (back.art !== curArt)
            back.art = "";
    }

    onAnimateChanged: {
        if (!animate)
            settle();
    }

    onStackOpacityChanged: handleStackFadeOut()

    function settle() {
        _promoteTimer.stop();
        _pendingLayer = null;
        layerA.finishReveal();
        layerB.finishReveal();
        if (unloadOnSettle || curArt === "" || artFailed) {
            layerA.art = "";
            layerB.art = "";
            retiring = false;
            return;
        }
        if (front.art !== curArt) {
            if (back.art === curArt && _isImageReady(back)) {
                promote(back, false);
                return;
            }
            if (!front.ready && !_isImageReady(front))
                front.art = "";
            if (back.art !== curArt)
                back.art = curArt;
            if (_isImageReady(back)) {
                promote(back, false);
                return;
            }
            if (_isErrored(back)) {
                handleLayerError(back);
                return;
            }
            retiring = false;
            return;
        }
        retiring = false;
        if (back.art !== curArt)
            back.art = "";
    }

    function handleStackFadeOut() {
        if (stackOpacity > 0 || hasArt)
            return;
        if (curArt === "" || artFailed) {
            layerA.art = "";
            layerB.art = "";
            retiring = false;
            return;
        }
        if (back.art === curArt && _isImageReady(back)) {
            promote(back, false);
            return;
        }
        front.art = "";
        if (back.art !== curArt)
            back.art = "";
        if (!anyReady)
            retiring = false;
    }

    function retireArt() {
        if (!animate || !anyReady || stackOpacity <= 0) {
            layerA.art = "";
            layerB.art = "";
            retiring = false;
            return;
        }
        retiring = true;
        if (!transitioning)
            back.art = "";
    }

    function syncArt() {
        if (curArt === "") {
            _promoteTimer.stop();
            _pendingLayer = null;
            retireArt();
            return;
        }
        if (front.art === curArt) {
            _promoteTimer.stop();
            _pendingLayer = null;
            if (front.ready || _isImageReady(front)) {
                retiring = false;
                if (!transitioning)
                    back.art = "";
                return;
            }
            if (_isErrored(front))
                front.art = "";
            else
                return;
        }
        if (back.art === curArt) {
            if (_isImageReady(back))
                promote(back);
            else if (_isErrored(back))
                handleLayerError(back);
            return;
        }
        _promoteTimer.stop();
        _pendingLayer = null;
        if (transitioning)
            front.finishReveal();
        back.art = curArt;
        if (_isImageReady(back))
            schedulePromote(back);
        else if (_isErrored(back))
            handleLayerError(back);
    }

    function schedulePromote(layer) {
        _pendingLayer = layer;
        _promoteTimer.restart();
    }

    function notifyLayerStatus(layer) {
        if (_isImageReady(layer)) {
            if (layer === back && layer.art === curArt)
                schedulePromote(layer);
            return;
        }
        if (_pendingLayer === layer) {
            _promoteTimer.stop();
            _pendingLayer = null;
        }
        if (_isErrored(layer))
            handleLayerError(layer);
    }

    function handleLayerError(layer) {
        if (layer.art !== curArt || curArt === "" || !_isErrored(layer))
            return;
        const failed = layer.art;
        if (layer !== front)
            layer.art = "";
        artFailed = true;
        retireArt();
        artErrored(failed);
    }

    function promote(layer, allowAnimate) {
        if (curArt === "" || layer !== back || !_isImageReady(layer) || layer.art !== curArt)
            return;
        _promoteTimer.stop();
        _pendingLayer = null;
        const shouldAnimate = allowAnimate !== false;
        const oldFront = front;
        const resumeOpacity = oldFront.revealing ? Math.max(0, Math.min(1, 1 - oldFront.opacity)) : 0;
        const stackReveals = !oldFront.ready && (stackOpacity < 1 || skipInitialReveal);
        artFailed = false;
        retiring = false;
        oldFront.finishReveal();
        if (shouldAnimate && animate && !stackReveals) {
            layer.reveal(resumeOpacity);
            showA = (layer === layerA);
        } else {
            showA = (layer === layerA);
            layer.finishReveal();
            oldFront.art = "";
        }
        promoted();
    }
}
