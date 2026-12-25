pragma Singleton

import Quickshell

// The shell's IslandHostRegistry as a sandboxed plugin sees it: the island is the shell's, and
// a plugin that would draw in it has its own window instead.
Singleton {
    readonly property var hosts: ({})
}
