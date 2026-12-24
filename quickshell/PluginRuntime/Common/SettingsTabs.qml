pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

// The shell's SettingsTabs as a sandboxed plugin sees it: how a plugin's page in Settings is
// named, which is what a plugin opens Settings with. The pages themselves are the shell's.
Singleton {
    readonly property string pluginPrefix: "plugin:"

    function isPluginPage(id) {
        return String(id).startsWith(pluginPrefix);
    }

    function pluginIdOf(id) {
        return String(id).slice(pluginPrefix.length);
    }
}
