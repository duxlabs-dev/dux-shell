pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Services
import qs.Runtime

// The shell's ClipboardService as a sandboxed plugin sees it: the keys that paste what is
// copied, in the way a plugin's own command would press them.
Singleton {
    id: root

    readonly property var terminalAppIds: ["kitty", "foot", "footclient", "alacritty", "st", "org.wezfurlong.wezterm", "ghostty", "com.mitchellh.ghostty", "konsole", "org.kde.konsole", "gnome-terminal-server", "org.gnome.console", "kgx", "tilix", "com.gexperts.tilix", "terminator", "rio", "contour", "wayst", "urxvt", "rxvt"]

    function isTerminalFocused() {
        const appId = (CompositorService.sortedToplevels.find(toplevel => toplevel.activated)?.appId ?? "").toLowerCase();
        return terminalAppIds.indexOf(appId) !== -1 || appId.endsWith("term") || appId.indexOf("terminal") !== -1;
    }

    function sendPasteKeystroke() {
        Quickshell.execDetached(["dms", "cl", "send-paste"].concat(isTerminalFocused() ? ["--shift"] : []));
    }
}
