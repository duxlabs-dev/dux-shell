import QtQuick
import qs.Common
import "../Common/WallpaperPosition.js" as WallpaperPosition

Item {
    id: root

    clip: !bypassPosition
    smooth: true

    property url source: ""
    property string fillModeName: "Fill"
    property real posX: 50
    property real posY: 50
    property real zoomScale: 1.0
    property size fixedSourceSize: Qt.size(0, 0)
    property bool deferSourceResize: false
    property real pixelRatio: 1
    property int maxTextureSize: 8192
    property real viewportWidth: width
    property real viewportHeight: height
    property bool bypassPosition: false
    property bool asynchronous: true
    property bool retainWhileLoading: true
    property bool cache: true

    readonly property alias status: img.status
    readonly property string _sourceKey: source.toString()
    readonly property var _cachedDims: _sourceKey ? SessionData.getWallpaperDimensions(_sourceKey) : null
    readonly property real nativeWidth: _measuredSource === _sourceKey && _nativeWidth > 0 ? _nativeWidth : (_cachedDims?.width ?? 0)
    readonly property real nativeHeight: _measuredSource === _sourceKey && _nativeHeight > 0 ? _nativeHeight : (_cachedDims?.height ?? 0)
    readonly property bool hasNativeSize: nativeWidth > 0 && nativeHeight > 0
    readonly property real _effW: width > 0 ? width : viewportWidth
    readonly property real _effH: height > 0 ? height : viewportHeight
    readonly property string overflowAxis: WallpaperPosition.overflowAxis(nativeWidth, nativeHeight, _effW, _effH, zoomScale)

    readonly property var geom: WallpaperPosition.stageGeometry(hasNativeSize ? nativeWidth : 0, hasNativeSize ? nativeHeight : 0, _effW, _effH, posX, posY, bypassPosition ? "Fit" : fillModeName, pixelRatio, maxTextureSize, zoomScale)
    readonly property bool _retainingOldTexture: retainWhileLoading && img.status === Image.Loading && _displayedSource !== "" && _displayedSource !== _sourceKey && _displayedWidth > 0 && _displayedHeight > 0
    readonly property var _paintGeom: _retainingOldTexture ? WallpaperPosition.stageGeometry(_displayedWidth, _displayedHeight, _effW, _effH, _displayedPosX, _displayedPosY, bypassPosition ? "Fit" : fillModeName, pixelRatio, maxTextureSize, _displayedZoomScale) : geom

    property size targetSourceSize: Qt.size(0, 0)

    function _computeTargetSourceSize() {
        const srcKey = source.toString();
        if (!srcKey)
            return Qt.size(0, 0);
        const isVector = WallpaperPosition.isVectorPath(source);
        const dims = SessionData.getWallpaperDimensions(srcKey);
        const natW = (_measuredSource === srcKey && _nativeWidth > 0) ? _nativeWidth : (dims?.width ?? 0);
        const natH = (_measuredSource === srcKey && _nativeHeight > 0) ? _nativeHeight : (dims?.height ?? 0);
        const hasNat = natW > 0 && natH > 0;

        if (!hasNat && isVector && !bypassPosition)
            return Qt.size(0, 0);
        if (fixedSourceSize.width > 0 && fixedSourceSize.height > 0) {
            if (isVector && hasNat) {
                const s = Math.min(fixedSourceSize.width / natW, fixedSourceSize.height / natH);
                return Qt.size(Math.max(1, Math.round(natW * s)), Math.max(1, Math.round(natH * s)));
            }
            return fixedSourceSize;
        }
        if (deferSourceResize && _loadedSource === srcKey && _loadedSourceSize.width > 0 && _loadedSourceSize.height > 0)
            return _loadedSourceSize;

        const g = WallpaperPosition.stageGeometry(hasNat ? natW : 0, hasNat ? natH : 0, _effW, _effH, posX, posY, bypassPosition ? "Fit" : fillModeName, pixelRatio, maxTextureSize, zoomScale);
        if (bypassPosition || hasNat)
            return Qt.size(g.sourceWidth, g.sourceHeight);
        const maxDim = Math.max(g.sourceWidth, g.sourceHeight);
        if (maxDim >= 512)
            return Qt.size(g.sourceWidth, g.sourceHeight);
        const scaleUp = 1024 / Math.max(1, maxDim);
        return Qt.size(Math.round(g.sourceWidth * scaleUp), Math.round(g.sourceHeight * scaleUp));
    }

    // Not a binding: change handlers can resize or reload this item, which would re-enter it.
    property bool readyForDisplay: false

    function _syncReadyForDisplay() {
        const imageCurrent = _sourceKey !== "" && img.status === Image.Ready && _loadedSource === _sourceKey;
        readyForDisplay = imageCurrent && _loadedSourceSize.width === targetSourceSize.width && _loadedSourceSize.height === targetSourceSize.height;
    }

    property bool _completed: false
    property bool _syncingSourceSize: false
    property string _measuredSource: ""
    property string _loadedSource: ""
    property string _displayedSource: ""
    property real _nativeWidth: 0
    property real _nativeHeight: 0
    property real _displayedWidth: 0
    property real _displayedHeight: 0
    property real _displayedPosX: 50
    property real _displayedPosY: 50
    property real _displayedZoomScale: 1.0
    property size _loadedSourceSize: Qt.size(0, 0)

    function _syncSourceSize() {
        if (_syncingSourceSize)
            return;
        _syncingSourceSize = true;
        try {
            const srcKey = source.toString();
            for (let pass = 0; pass < 2; pass++) {
                const nextSS = _computeTargetSourceSize();
                if (targetSourceSize.width !== nextSS.width || targetSourceSize.height !== nextSS.height)
                    targetSourceSize = nextSS;
                if (_completed && srcKey && img.source.toString() === srcKey) {
                    if (img.sourceSize.width !== nextSS.width || img.sourceSize.height !== nextSS.height) {
                        _loadedSourceSize = Qt.size(0, 0);
                        img.sourceSize = nextSS;
                        _syncImageState();
                    }
                }
                const settled = _computeTargetSourceSize();
                const imgMatches = !_completed || !srcKey || img.source.toString() !== srcKey || (img.sourceSize.width === settled.width && img.sourceSize.height === settled.height);
                if (settled.width === targetSourceSize.width && settled.height === targetSourceSize.height && imgMatches)
                    break;
            }
        } finally {
            _syncingSourceSize = false;
        }
    }

    onSourceChanged: {
        const srcKey = source.toString();
        if (!_completed) {
            targetSourceSize = _computeTargetSourceSize();
            return;
        }
        _measuredSource = "";
        _nativeWidth = 0;
        _nativeHeight = 0;
        _loadedSource = "";
        _loadedSourceSize = Qt.size(0, 0);
        if (!srcKey) {
            targetSourceSize = Qt.size(0, 0);
            img.source = "";
            _syncImageState();
            return;
        }
        const nextSS = _computeTargetSourceSize();
        targetSourceSize = nextSS;
        if (!img.source.toString() || !retainWhileLoading) {
            if (img.sourceSize.width !== nextSS.width || img.sourceSize.height !== nextSS.height) {
                if (img.source.toString())
                    img.source = "";
                img.sourceSize = nextSS;
            }
        }
        img.source = source;
        if (img.sourceSize.width !== nextSS.width || img.sourceSize.height !== nextSS.height)
            img.sourceSize = nextSS;
        _syncImageState();
        _syncSourceSize();
    }

    on_SourceKeyChanged: _syncReadyForDisplay()
    on_LoadedSourceChanged: _syncReadyForDisplay()
    on_LoadedSourceSizeChanged: _syncReadyForDisplay()
    onTargetSourceSizeChanged: _syncReadyForDisplay()

    onBypassPositionChanged: _syncSourceSize()
    onFillModeNameChanged: _syncSourceSize()
    onFixedSourceSizeChanged: _syncSourceSize()
    onDeferSourceResizeChanged: _syncSourceSize()
    onPixelRatioChanged: _syncSourceSize()
    onMaxTextureSizeChanged: _syncSourceSize()
    on_EffWChanged: _syncSourceSize()
    on_EffHChanged: _syncSourceSize()
    // A cached image loads in place, which would write the size this change is still delivering
    on_CachedDimsChanged: Qt.callLater(_syncSourceSize)
    onPosXChanged: {
        if (_displayedSource === _sourceKey && img.status === Image.Ready)
            _displayedPosX = posX;
        _syncSourceSize();
    }
    onPosYChanged: {
        if (_displayedSource === _sourceKey && img.status === Image.Ready)
            _displayedPosY = posY;
        _syncSourceSize();
    }
    onZoomScaleChanged: {
        if (_displayedSource === _sourceKey && img.status === Image.Ready)
            _displayedZoomScale = zoomScale;
        _syncSourceSize();
    }

    Component.onCompleted: {
        _completed = true;
        const nextSS = _computeTargetSourceSize();
        targetSourceSize = nextSS;
        img.sourceSize = nextSS;
        img.source = source;
        _syncImageState();
        _syncSourceSize();
    }

    function _syncImageState() {
        const imgSource = img.source.toString();
        if (!imgSource) {
            _measuredSource = "";
            _loadedSource = "";
            _displayedSource = "";
            _nativeWidth = 0;
            _nativeHeight = 0;
            _displayedWidth = 0;
            _displayedHeight = 0;
            _displayedPosX = 50;
            _displayedPosY = 50;
            _displayedZoomScale = 1.0;
            _loadedSourceSize = Qt.size(0, 0);
            return;
        }
        const measuredW = img.implicitWidth;
        const measuredH = img.implicitHeight;
        // Changing sourceSize while a load finishes makes Qt report Ready before the reload has any pixels.
        if (img.status !== Image.Ready || measuredW <= 0 || measuredH <= 0)
            return;

        _displayedSource = imgSource;
        _displayedWidth = measuredW;
        _displayedHeight = measuredH;
        _displayedPosX = posX;
        _displayedPosY = posY;
        _displayedZoomScale = zoomScale;

        const unconstrainedVector = !WallpaperPosition.isVectorPath(imgSource) || (img.sourceSize.width <= 0 && img.sourceSize.height <= 0);
        const cached = SessionData.getWallpaperDimensions(imgSource);
        if (_measuredSource !== imgSource && (unconstrainedVector || cached)) {
            if (!unconstrainedVector && cached) {
                _nativeWidth = cached.width;
                _nativeHeight = cached.height;
            } else {
                _nativeWidth = measuredW;
                _nativeHeight = measuredH;
            }
            _measuredSource = imgSource;
            if (unconstrainedVector)
                SessionData.recordWallpaperDimensions(imgSource, measuredW, measuredH);
        }
        if (root.bypassPosition || _measuredSource === imgSource || hasNativeSize) {
            const expectedSS = _computeTargetSourceSize();
            if (img.sourceSize.width === expectedSS.width && img.sourceSize.height === expectedSS.height) {
                if (targetSourceSize.width !== expectedSS.width || targetSourceSize.height !== expectedSS.height)
                    targetSourceSize = expectedSS;
                _loadedSource = imgSource;
                _loadedSourceSize = Qt.size(expectedSS.width, expectedSS.height);
            } else if (!_syncingSourceSize && imgSource === _sourceKey) {
                _syncSourceSize();
            }
        }
    }

    Image {
        id: img

        x: root.bypassPosition ? 0 : root._paintGeom.x
        y: root.bypassPosition ? 0 : root._paintGeom.y
        width: root.bypassPosition ? root._effW : root._paintGeom.width
        height: root.bypassPosition ? root._effH : root._paintGeom.height
        fillMode: Theme.getFillMode(root.fillModeName)
        asynchronous: root.asynchronous
        retainWhileLoading: root.retainWhileLoading
        smooth: root.smooth
        cache: root.cache

        onStatusChanged: {
            root._syncImageState();
            root._syncReadyForDisplay();
        }
    }
}
