pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets

Item {
    id: root

    property alias text: label.text
    property alias font: label.font
    property alias fontToken: label.fontToken
    property alias color: label.color
    property bool active: true
    property real holdStartMs: 2000
    property real holdEndMs: 2000
    property real pxPerMs: 1 / 60
    property int stepInterval: 60
    property bool frameDriven: false
    property real overscroll: 5
    property bool animateTextChange: false
    property bool loop: false
    property bool fadeEdges: false
    property real loopGap: Theme.spacingXL * 2
    property int horizontalAlignment: Text.AlignLeft
    readonly property alias contentWidth: label.contentWidth
    readonly property alias implicitTextWidth: label.implicitWidth
    readonly property alias implicitTextHeight: label.implicitHeight
    readonly property bool scrollEnabled: SettingsData.scrollTitleEnabled && !Theme.reduceMotion
    readonly property bool needsScrolling: label.implicitWidth > width && scrollEnabled
    readonly property bool rightToLeft: label.effectiveHorizontalAlignment === Text.AlignRight
    readonly property bool scrollActive: needsScrolling && visible && (Window.window?.visible ?? false) && active
    readonly property real maxScrollOffset: loop ? label.implicitWidth + loopGap : Math.max(0, label.implicitWidth - width + overscroll)

    property real scrollOffset: 0
    property int scrollDirection: 1
    property real scrollHoldMs: holdStartMs
    property real textShift: 0
    property real lastStepMs: 0
    readonly property bool holding: scrollHoldMs > 0

    function resetScroll() {
        scrollOffset = 0;
        scrollDirection = 1;
        scrollHoldMs = holdStartMs;
    }

    function stepScroll(deltaMs) {
        if (scrollHoldMs > 0) {
            scrollHoldMs -= deltaMs;
            return;
        }
        const next = scrollOffset + scrollDirection * deltaMs * pxPerMs;
        if (loop) {
            scrollOffset = next % maxScrollOffset;
            return;
        }
        if (next >= maxScrollOffset) {
            scrollOffset = maxScrollOffset;
            scrollDirection = -1;
            scrollHoldMs = holdEndMs;
            return;
        }
        if (next <= 0) {
            scrollOffset = 0;
            scrollDirection = 1;
            scrollHoldMs = holdStartMs;
            return;
        }
        scrollOffset = next;
    }

    function syncHold() {
        if (!frameDriven || !scrollActive || !holding) {
            holdTimer.stop();
            return;
        }
        holdTimer.interval = scrollHoldMs;
        holdTimer.restart();
    }

    onHoldingChanged: syncHold()

    onScrollActiveChanged: {
        if (!scrollActive) {
            resetScroll();
            syncHold();
            return;
        }
        lastStepMs = Date.now();
        syncHold();
    }

    clip: true
    implicitHeight: label.implicitHeight
    layer.enabled: fadeEdges && needsScrolling && GraphicsInfo.api !== GraphicsInfo.Software
    layer.smooth: true
    layer.effect: ShaderEffect {
        property Item source
        readonly property real fadeLength: Math.max(1, Math.min(Theme.spacingL, width / 2))
        readonly property real toEnd: root.maxScrollOffset - root.scrollOffset
        readonly property real hiddenAtStart: root.loop ? Math.min(root.scrollOffset, toEnd) : root.scrollOffset
        readonly property real startFade: Math.max(0, Math.min(1, hiddenAtStart / fadeLength))
        readonly property real endFade: root.loop ? 1 : Math.max(0, Math.min(1, toEnd / fadeLength))
        readonly property real leftFade: root.rightToLeft ? endFade : startFade
        readonly property real rightFade: root.rightToLeft ? startFade : endFade
        readonly property real radius: 0
        readonly property size extent: Qt.size(width, height)

        fragmentShader: Qt.resolvedUrl("../DCommon/Shaders/qsb/side_fade.frag.qsb")
    }

    StyledText {
        id: label

        anchors.verticalCenter: parent.verticalCenter
        wrapMode: Text.NoWrap
        width: root.needsScrolling ? implicitWidth : Math.min(implicitWidth, root.width)
        elide: root.scrollEnabled ? Text.ElideNone : Text.ElideRight
        // Whole-pixel x plus NativeRendering's glyph snapping quantises the offset twice, which
        // turns even motion into a 1px/2px stutter. Both go while the text is actually scrolling.
        renderType: root.needsScrolling ? Text.QtRendering : resolvedRenderType
        x: {
            if (root.needsScrolling) {
                const offset = Math.min(root.scrollOffset, root.maxScrollOffset);
                return (root.rightToLeft ? root.width - width + offset : -offset) + root.textShift;
            }
            switch (root.horizontalAlignment) {
            case Text.AlignHCenter:
                return (root.width - width) / 2;
            case Text.AlignRight:
                return root.width - width;
            }
            return root.textShift;
        }
        opacity: 1

        onTextChanged: {
            root.resetScroll();
            root.textShift = 0;
            if (!root.animateTextChange)
                return;
            textChangeAnimation.restart();
        }
    }

    Loader {
        anchors.verticalCenter: parent.verticalCenter
        x: label.x + (root.rightToLeft ? -1 : 1) * root.maxScrollOffset
        active: root.loop && root.needsScrolling

        sourceComponent: StyledText {
            text: label.text
            font: label.font
            color: label.color
            wrapMode: Text.NoWrap
            renderType: Text.QtRendering
            Accessible.ignored: true
        }
    }

    // Timer stepping unless frameDriven: a running animation commits frames every vsync (#2863).
    // When cava frames are already driving renders, scroll steps ride those ticks instead (#2863).
    Timer {
        interval: root.stepInterval
        repeat: true
        running: root.scrollActive && !root.frameDriven
        onTriggered: {
            const now = Date.now();
            const elapsed = Math.min(now - root.lastStepMs, root.stepInterval * 4);
            root.lastStepMs = now;
            if (cavaTickWatch.running)
                return;
            root.stepScroll(elapsed);
        }
    }

    Timer {
        id: cavaTickWatch
        interval: Timing.debounce
    }

    Connections {
        target: CavaService
        enabled: root.scrollActive && !root.frameDriven && SettingsData.audioVisualizerEnabled && CavaService.cavaAvailable
        function onValuesChanged() {
            cavaTickWatch.restart();
            root.stepScroll(40);
        }
    }

    Timer {
        id: holdTimer
        onTriggered: root.scrollHoldMs = 0
    }

    FrameAnimation {
        running: root.frameDriven && root.scrollActive && !root.holding
        onTriggered: root.stepScroll(Math.min(frameTime * 1000, root.stepInterval * 4))
    }

    SequentialAnimation {
        id: textChangeAnimation

        ParallelAnimation {
            NumberAnimation {
                target: label
                property: "opacity"
                from: 0.7
                to: 1
                duration: Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }

            NumberAnimation {
                target: root
                property: "textShift"
                from: 4
                to: 0
                duration: Theme.expressiveDurations.expressiveFastSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
            }
        }
    }
}
