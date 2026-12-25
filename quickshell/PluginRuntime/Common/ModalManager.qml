pragma Singleton

import Quickshell

// The shell's ModalManager as a sandboxed plugin sees it: none of the shell's is open.
Singleton {
    readonly property var currentModalsByScreen: ({})
}
