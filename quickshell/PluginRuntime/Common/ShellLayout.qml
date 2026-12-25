pragma Singleton

import Quickshell
import qs.Runtime

// The shell's ShellLayout as a sandboxed plugin sees it: how much of each edge of a screen
// the bars take, to keep clear of them.
Singleton {
    id: root

    readonly property var d: Bridge.shared.ShellLayout ?? ({})
    readonly property var layouts: Object.keys(d.edges ?? {}).map(name => ({
                screen: Quickshell.screens.find(screen => screen.name === name) ?? {
                    name: name
                },
                edges: d.edges[name]
            }))

    function forScreen(screen) {
        const name = typeof screen === "string" ? screen : screen?.name;
        return layouts.find(layout => layout.screen.name === name) ?? null;
    }

    function edge(screen, side) {
        return forScreen(screen)?.edges[side] ?? null;
    }
}
