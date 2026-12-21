import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "../Common/DesktopExec.js" as DesktopExec

AppPickerModal {
    id: root

    title: I18n.tr("Open with", "app picker title, followed by a list of apps") + "…"
    viewMode: SettingsData.appPickerViewMode || "grid"

    onViewModeChanged: {
        SettingsData.set("appPickerViewMode", viewMode);
    }

    onApplicationSelected: (app, filePath) => {
        if (!app)
            return;
        const entry = SessionService.resolveDesktopId(app.appId);
        if (entry) {
            SessionService.launchDesktopEntry(entry, false, [filePath]);
            return;
        }
        const script = DesktopExec.shellScript(app.exec, {
            "f": 1,
            "F": 1,
            "u": 2,
            "U": 2
        });

        log.debug("FilePicker: Launching", script, filePath);

        Quickshell.execDetached({
            command: ["sh", "-c", script, "sh", filePath, "file://" + filePath],
            xdgActivation: true
        });
    }
}
