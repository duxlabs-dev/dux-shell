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
    readonly property real progress: duration > 0 ? Math.min(1, elapsed / duration) : 1
    // Eased in and out: a front-loaded curve spends most of the duration in a tail nobody sees.
    readonly property real cover: 1 - progress * progress * (3 - 2 * progress)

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
