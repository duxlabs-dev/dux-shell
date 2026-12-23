import QtQuick
import QtQuick.Effects
import qs.Common
import qs.Services
import qs.Widgets

Item {
    id: root

    readonly property var log: Log.scoped("BlurredWallpaperLive")

    required property string wallpaperSource
    required property string initialSource
    required property string screenName
    required property size blurTextureSize

    readonly property string activeFillMode: SessionData.getMonitorWallpaperFillMode(root.screenName)
    readonly property bool currentFailed: currentWallpaper.status === Image.Error
    readonly property bool displayableNow: currentWallpaper.readyForDisplay || currentWallpaper.status === Image.Error
    readonly property bool stable: isInitialized && !effectActive && !transitionAnimation.running && !transitionDelayTimer.running && currentWallpaper.readyForDisplay && currentWallpaper.source.toString() === wallpaperSource && !nextWallpaper.source.toString()

    signal becameDisplayable

    property bool isInitialized: false
    property real transitionProgress: 0
    readonly property bool transitioning: transitionAnimation.running
    property bool effectActive: false
    property bool useNextForEffect: false

    Component.onCompleted: {
        if (initialSource && initialSource !== wallpaperSource && !(CompositorService.isNiri && SessionData.isSwitchingMode) && !ConfigProfileService.switching) {
            currentWallpaper.source = initialSource;
            isInitialized = true;
            changeWallpaper(wallpaperSource);
            return;
        }
        currentWallpaper.source = wallpaperSource;
        isInitialized = true;
    }

    onWallpaperSourceChanged: {
        if (!isInitialized)
            return;
        if (!wallpaperSource) {
            setWallpaperImmediate("");
            return;
        }
        if (!currentWallpaper.source.toString()) {
            setWallpaperImmediate(wallpaperSource);
            return;
        }
        if ((CompositorService.isNiri && SessionData.isSwitchingMode) || ConfigProfileService.switching) {
            setWallpaperImmediate(wallpaperSource);
            return;
        }
        changeWallpaper(wallpaperSource);
    }

    function handleTransitionLoadError(failedSource) {
        log.warn("failed to load candidate wallpaper for", screenName + ":", failedSource);
        transitionDelayTimer.stop();
        transitionAnimation.stop();
        useNextForEffect = false;
        effectActive = false;
        transitionProgress = 0.0;
        nextWallpaper.source = "";
    }

    function finishTransition() {
        if (root.transitioning)
            return;
        root.useNextForEffect = false;
        nextWallpaper.source = "";
        root.transitionProgress = 0.0;
        root.effectActive = false;
    }

    function setWallpaperImmediate(newSource) {
        transitionDelayTimer.stop();
        transitionAnimation.stop();
        useNextForEffect = false;
        transitionProgress = 0.0;
        effectActive = false;
        currentWallpaper.source = newSource;
        nextWallpaper.source = "";
    }

    function startTransition() {
        useNextForEffect = true;
        effectActive = true;
        if (srcNext.scheduleUpdate)
            srcNext.scheduleUpdate();
        transitionDelayTimer.start();
    }

    function changeWallpaper(newPath) {
        if (!newPath)
            return;
        if (transitioning || effectActive) {
            transitionDelayTimer.stop();
            transitionAnimation.stop();
            useNextForEffect = false;
            transitionProgress = 0;
            effectActive = false;
            if (nextWallpaper.source.toString()) {
                currentWallpaper.source = nextWallpaper.source;
                nextWallpaper.source = "";
            }
        }
        if (newPath === currentWallpaper.source.toString()) {
            if (nextWallpaper.source.toString() || effectActive)
                setWallpaperImmediate(newPath);
            return;
        }
        if (!currentWallpaper.source.toString()) {
            setWallpaperImmediate(newPath);
            return;
        }

        nextWallpaper.source = newPath;

        if (nextWallpaper.readyForDisplay && !root.transitioning && !root.effectActive)
            startTransition();
    }

    Timer {
        id: transitionDelayTimer
        interval: Timing.frame
        repeat: false
        onTriggered: transitionAnimation.start()
    }

    PositionedWallpaper {
        id: currentWallpaper

        readonly property string currentPath: source.toString() || root.wallpaperSource
        readonly property var wallpaperPos: {
            SessionData.wallpaperPositions;
            SessionData.perMonitorWallpaper;
            return SessionData.getWallpaperPosition(root.screenName, currentPath);
        }

        anchors.fill: parent
        visible: true
        opacity: 1
        asynchronous: true
        retainWhileLoading: true
        smooth: true
        cache: true
        viewportWidth: root.width > 0 ? root.width : root.blurTextureSize.width
        viewportHeight: root.height > 0 ? root.height : root.blurTextureSize.height
        pixelRatio: (width > 0 && root.blurTextureSize.width > 0) ? (root.blurTextureSize.width / width) : 1
        maxTextureSize: 4096
        fillModeName: root.activeFillMode
        posX: wallpaperPos.x
        posY: wallpaperPos.y
        zoomScale: wallpaperPos.scale

        onReadyForDisplayChanged: {
            if (!readyForDisplay)
                return;
            if (root.effectActive && !root.transitioning && !transitionDelayTimer.running && nextWallpaper.source.toString() !== "" && source.toString() === nextWallpaper.source.toString())
                root.finishTransition();
            root.becameDisplayable();
        }

        onStatusChanged: {
            if (status === Image.Error) {
                root.log.warn("failed to load active wallpaper for", root.screenName + ":", source);
                if (!root.effectActive && nextWallpaper.source.toString() !== "") {
                    root.setWallpaperImmediate(nextWallpaper.source.toString());
                    return;
                }
                if (root.effectActive && !root.transitioning && !transitionDelayTimer.running && nextWallpaper.source.toString() !== "" && source.toString() === nextWallpaper.source.toString())
                    root.finishTransition();
                root.becameDisplayable();
            }
        }
    }

    PositionedWallpaper {
        id: nextWallpaper

        readonly property string nextPath: source.toString() || root.wallpaperSource
        readonly property var wallpaperPos: {
            SessionData.wallpaperPositions;
            SessionData.perMonitorWallpaper;
            return SessionData.getWallpaperPosition(root.screenName, nextPath);
        }

        anchors.fill: parent
        visible: root.effectActive
        opacity: 1
        asynchronous: true
        retainWhileLoading: true
        smooth: true
        cache: true
        viewportWidth: root.width > 0 ? root.width : root.blurTextureSize.width
        viewportHeight: root.height > 0 ? root.height : root.blurTextureSize.height
        pixelRatio: (width > 0 && root.blurTextureSize.width > 0) ? (root.blurTextureSize.width / width) : 1
        maxTextureSize: 4096
        fillModeName: root.activeFillMode
        posX: wallpaperPos.x
        posY: wallpaperPos.y
        zoomScale: wallpaperPos.scale

        onReadyForDisplayChanged: {
            if (!readyForDisplay)
                return;
            if (!root.transitioning && !root.effectActive)
                root.startTransition();
        }

        onStatusChanged: {
            if (status === Image.Error)
                root.handleTransitionLoadError(source);
        }
    }

    ShaderEffectSource {
        id: srcCurrent
        sourceItem: currentWallpaper
        hideSource: true
        live: true
        mipmap: false
        recursive: false
        textureSize: root.blurTextureSize
    }

    ShaderEffectSource {
        id: srcNext
        sourceItem: root.effectActive ? nextWallpaper : null
        hideSource: true
        live: root.effectActive
        mipmap: false
        recursive: false
        textureSize: root.blurTextureSize
    }

    Rectangle {
        id: dummyRect
        width: 1
        height: 1
        visible: false
        color: "transparent"
    }

    ShaderEffectSource {
        id: srcDummy
        sourceItem: dummyRect
        hideSource: true
        live: false
        mipmap: false
        recursive: false
    }

    Item {
        id: blurredLayer
        anchors.fill: parent

        MultiEffect {
            anchors.fill: parent
            source: srcCurrent
            visible: currentWallpaper.source !== ""
            blurEnabled: true
            blur: 0.8
            blurMax: 75
            opacity: 1 - root.transitionProgress
            autoPaddingEnabled: false
        }

        MultiEffect {
            anchors.fill: parent
            source: root.useNextForEffect ? srcNext : srcDummy
            visible: nextWallpaper.source !== "" && root.useNextForEffect
            blurEnabled: true
            blur: 0.8
            blurMax: 75
            opacity: root.transitionProgress
            autoPaddingEnabled: false
        }
    }

    NumberAnimation {
        id: transitionAnimation
        target: root
        property: "transitionProgress"
        from: 0.0
        to: 1.0
        duration: SessionData.wallpaperTransitionDuration
        easing.type: Easing.InOutCubic
        onFinished: {
            if (!nextWallpaper.source.toString() || nextWallpaper.status === Image.Error) {
                root.finishTransition();
                return;
            }
            currentWallpaper.source = nextWallpaper.source;
            if (currentWallpaper.readyForDisplay)
                root.finishTransition();
        }
    }
}
