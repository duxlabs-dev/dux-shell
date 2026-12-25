pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// Toasts are shown by the shell, under the plugin's name, a few a minute. The shell keeps
// those of one worker in one category, whatever category a plugin names.
Singleton {
    readonly property int levelInfo: 0
    readonly property int levelWarn: 1
    readonly property int levelError: 2
    // What the shell is showing, which is not the plugin's to know.
    readonly property bool toastVisible: false
    readonly property string currentCategory: ""
    readonly property var toastQueue: []

    function stopTimer() {
    }

    function _show(level, message, details) {
        Bridge.send("toast", {
            level: level,
            message: String(message ?? ""),
            details: String(details ?? "")
        });
    }

    function showToast(message, level = levelInfo, details = "", command = "", category = "") {
        _show(level === levelError ? "error" : level === levelWarn ? "warning" : "info", message, details);
    }

    function showInfo(message, details = "", command = "", category = "") {
        _show("info", message, details);
    }

    function showWarning(message, details = "", command = "", category = "") {
        _show("warning", message, details);
    }

    function showError(message, details = "", command = "", category = "") {
        _show("error", message, details);
    }

    function dismissCategory(category) {
        if (category)
            Bridge.send("toast.dismiss", null);
    }
}
