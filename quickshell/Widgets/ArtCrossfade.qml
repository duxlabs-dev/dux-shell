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

    function _isImageReady(layer) {
        return !!layer && layer.art !== "" && layer.status === Image.Ready;
    }

    function _isErrored(layer) {
        return !!layer && layer.art !== "" && layer.status === Image.Error;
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
                promote(back);
                return;
            }
            front.art = "";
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
        front.art = "";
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
        if (layer.art !== curArt)
            return;
        if (layer !== front)
            layer.art = "";
        artFailed = true;
        retireArt();
    }

    function promote(layer) {
        if (curArt === "" || layer !== back || !_isImageReady(layer) || layer.art !== curArt)
            return;
        const oldFront = front;
        const resumeOpacity = oldFront.revealing ? Math.max(0, Math.min(1, 1 - oldFront.opacity)) : 0;
        const stackReveals = !oldFront.ready && (stackOpacity < 1 || skipInitialReveal);
        artFailed = false;
        retiring = false;
        oldFront.finishReveal();
        showA = (layer === layerA);
        if (animate && !stackReveals) {
            layer.reveal(resumeOpacity);
        } else {
            layer.finishReveal();
            oldFront.art = "";
        }
        promoted();
    }
}
