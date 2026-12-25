pragma Singleton

import Quickshell

// What the shared widgets read of the shell's MediaOptions, with the shell's defaults.
Singleton {
    readonly property bool waveProgress: true
    readonly property bool albumArtBackdrop: true
    readonly property bool albumArtAccent: true
    readonly property bool animatedArt: false
}
