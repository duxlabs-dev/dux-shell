pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Modals.Common
import qs.Modals.FileBrowser
import qs.Services
import "../../../Common/IconFolders.js" as IconFolders

// Installs, lists and removes icon or cursor theme packs through `dms icon-theme` and `dms cursor-theme`.
Item {
    id: root

    property string kind: "icon"
    property var parentModal: null
    readonly property bool isCursor: kind === "cursor"
    // Theme name -> { removable, icons } and cursor theme name -> { removable, pointer, cursors, sizes }.
    property var iconLibrary: ({})
    property var cursorLibrary: ({})
    property bool installing: false
    property bool themesLoaded: false
    property bool libraryLoaded: false
    readonly property bool loaded: themesLoaded && libraryLoaded
    property bool installFolder: false

    function loadLibrary() {
        Proc.runCommand(null, [Proc.dmsBin, "icon-theme", "list", "--state-dir", Theme.stateDir], (output, exitCode) => {
            root.iconLibrary = IconFolders.parseLibrary(output);
            root.cursorLibrary = IconFolders.parseCursorLibrary(output);
            root.libraryLoaded = true;
        }, 0, undefined, root);
    }

    function refresh() {
        const detected = () => root.themesLoaded = true;
        if (isCursor)
            SettingsData.detectAvailableCursorThemes(detected);
        else
            SettingsData.detectAvailableIconThemes(detected);
        loadLibrary();
    }

    function browse(folder) {
        installFolder = folder;
        browserLoader.active = true;
        if (browserLoader.item)
            browserLoader.item.open();
    }

    function refusalText(reply) {
        switch (reply.code) {
        case "no-theme":
            return isCursor ? I18n.tr("No cursor theme found there", "cursor theme install error, the picked archive or folder holds no theme") : I18n.tr("No icon theme found there", "icon theme install error, the picked archive or folder holds no theme");
        case "in-use":
            return I18n.tr("%1 still uses it", "icon theme remove error, %1 is a list of icon theme names").arg(reply.themes.map(IconFolders.label).join(", "));
        case "not-removable":
            return I18n.tr("Only themes in your own icon folder can be removed", "icon theme remove error");
        }
        return reply.reason;
    }

    function install(path, replace) {
        installing = true;
        const args = [Proc.dmsBin, isCursor ? "cursor-theme" : "icon-theme", "install"].concat(replace ? ["--replace"] : [], ["--", path]);
        Proc.runCommand(null, args, (output, exitCode) => {
            root.installing = false;
            const reply = IconFolders.parseReply(output);
            if (exitCode === 0) {
                ToastService.showInfo(I18n.tr("Installed: %1", "theme install toast, %1 is a list of theme names").arg(reply.themes.join(", ")));
                root.refresh();
                return;
            }
            if (reply.code !== "exists") {
                const title = root.isCursor ? I18n.tr("Cursor theme not installed", "cursor theme install error toast title") : I18n.tr("Icon theme not installed", "icon theme install error toast title");
                ToastService.showError(title, root.refusalText(reply));
                return;
            }
            confirm.showWithOptions({
                "title": root.isCursor ? I18n.tr("Replace cursor theme", "cursor theme install dialog title") : I18n.tr("Replace icon theme", "icon theme install dialog title"),
                "message": I18n.tr("%1 is already installed. Replace it?", "icon theme install confirmation, %1 is a list of icon theme names").arg(reply.themes.join(", ")),
                "confirmText": I18n.tr("Replace"),
                "cancelText": I18n.tr("Cancel"),
                "danger": true,
                "onConfirm": () => root.install(path, true)
            });
        }, 0, Proc.noTimeout, root);
    }

    function confirmRemove(name) {
        confirm.showWithOptions({
            "title": isCursor ? I18n.tr("Remove cursor theme", "cursor theme remove dialog title") : I18n.tr("Remove icon theme", "icon theme remove dialog title"),
            "message": I18n.tr("Remove '%1' from your icon folder?", "icon theme remove confirmation, %1 is an icon theme name").arg(name),
            "confirmText": I18n.tr("Remove"),
            "cancelText": I18n.tr("Cancel"),
            "danger": true,
            "onConfirm": () => root.remove(name)
        });
    }

    function remove(name) {
        const args = [Proc.dmsBin, isCursor ? "cursor-theme" : "icon-theme", "remove", "--state-dir", Theme.stateDir];
        for (const used of [SettingsData.iconThemeDark, SettingsData.iconThemeLight, SettingsData.systemDefaultIconTheme, SettingsData.cursorSettings?.theme, SettingsData.systemDefaultCursorTheme]) {
            if (used)
                args.push("--in-use", used);
        }
        Proc.runCommand(null, args.concat(["--", name]), (output, exitCode) => {
            if (exitCode === 0) {
                root.refresh();
                return;
            }
            ToastService.showError(I18n.tr("%1 not removed", "icon theme remove error toast title, %1 is an icon theme name").arg(name), root.refusalText(IconFolders.parseReply(output)));
        }, 0, Proc.noTimeout, root);
    }

    ConfirmModal {
        id: confirm
    }

    LazyLoader {
        id: browserLoader
        active: false

        FileBrowserModal {
            parentModal: root.parentModal
            browserTitle: root.isCursor ? I18n.tr("Install cursor theme", "cursor theme file browser title") : I18n.tr("Install icon theme", "icon theme file browser title")
            bucket: root.isCursor ? "cursorTheme" : "iconTheme"
            mode: root.installFolder ? "openFolder" : "open"
            filters: root.installFolder ? [] : ["*.tar.gz", "*.tgz", "*.tar.xz", "*.txz", "*.tar.zst", "*.tar", "*.zip"]
            onAccepted: paths => root.install(paths[0], false)
        }
    }
}
