pragma ComponentBehavior: Bound

import QtQuick
import qs.Common

Item {
    id: root

    required property bool running
    readonly property real duration: Theme.expressiveDurations.expressiveFastEffects
    readonly property int minFrames: 8
    property real elapsed: 0
    property real steppedAt: 0
    // Critically damped, the shape OpacityMotion fades with: under 0.001 from the end at 9.23.
    readonly property real phase: duration > 0 ? 9.23 * elapsed / duration : 9.23
    readonly property real cover: phase < 9.23 ? (1 + phase) * Math.exp(-phase) : 0

    signal finished

    onRunningChanged: {
        if (running)
            Window.window?.update();
    }

    // Paced by presented frames: animation time runs through a slow frame and swallows half the fade.
    Connections {
        target: root.Window.window
        enabled: root.running && root.elapsed < root.duration

        function onFrameSwapped() {
            const now = Date.now();
            root.elapsed += Math.min(now - root.steppedAt, root.duration / root.minFrames);
            root.steppedAt = now;
            if (root.elapsed >= root.duration)
                root.finished();
        }
    }
}
