pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell

// The shell's AppSearchService as a sandboxed plugin sees it: the programs that are installed.
// What the user hides or renames, and searching all of it, are the launcher's.
Singleton {
    readonly property var applications: DesktopEntries.applications.values

    function getVisibleApplications() {
        return applications.filter(app => !app.noDisplay);
    }

    // The shell has pictures for windows of its own.
    function windowIcon(appId, window) {
        return "";
    }
}
