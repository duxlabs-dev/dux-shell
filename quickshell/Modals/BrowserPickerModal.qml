import QtQuick
import Quickshell
import qs.Common
import qs.Modals
import qs.Services
import "../Common/DesktopExec.js" as DesktopExec

AppPickerModal {
    id: root
    readonly property var log: Log.scoped("BrowserPickerModal")

    property string url: ""

    title: I18n.tr("Open with", "app picker title, followed by a list of apps") + "…"
    targetData: url
    targetDataLabel: ""
    categoryFilter: ["WebBrowser", "X-WebBrowser"]
    viewMode: SettingsData.browserPickerViewMode || "grid"
    usageHistoryKey: "browserUsageHistory"
    showTargetData: true
    mimeType: url.startsWith("https://") ? "x-scheme-handler/https" : (url.startsWith("http://") ? "x-scheme-handler/http" : "")
    rememberMimeTypes: ["x-scheme-handler/http", "x-scheme-handler/https", "text/html", "application/xhtml+xml"]

    onApplicationSelected: (app, url) => {
        if (!app)
            return;
        const script = DesktopExec.shellScript(app.exec, {
            "u": 1,
            "U": 1,
            "f": 1,
            "F": 1
        });

        log.debug("BrowserPicker: Launching", script, url);

        Quickshell.execDetached({
            command: ["sh", "-c", script, "sh", url],
            xdgActivation: true
        });
    }

    onViewModeChanged: {
        SettingsData.set("browserPickerViewMode", viewMode);
    }
}
