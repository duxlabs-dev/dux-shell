pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

// The shell's MultimediaService as a sandboxed plugin sees it: a worker has no sound to play.
Singleton {
    readonly property bool available: false
    readonly property bool unavailable: true

    function ensureProbed() {
    }
}
