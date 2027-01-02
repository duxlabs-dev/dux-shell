import qs.Common
import qs.Modals.FileBrowser
import qs.Services
import "../../../Common/WallpaperFormats.js" as WallpaperFormats

FileBrowserModal {
    id: root

    // Also takes layouts from the wallpaper creator.
    property bool layouts: false

    signal filePicked(string path)
    signal layoutPicked(string path)
    signal folderPicked

    browserTitle: mode === "openFileOrFolder" ? I18n.tr("Add image or folder", "wallpaper folders page, row that adds a picture or a folder") : I18n.tr("Select Wallpaper", "wallpaper file browser title")
    bucket: "wallpaper"
    showHiddenFiles: true
    // Folders are listed by the DMS background process.
    mode: WallpaperLibraryService.connected ? "openFileOrFolder" : "open"
    filters: WallpaperFormats.nameFilters(true).concat(layouts ? ["*.json"] : [])
    onAccepted: (paths, folder) => {
        const path = paths[0];
        if (folder) {
            WallpaperLibraryService.addFolder(path);
            root.folderPicked();
        } else if (/\.json$/i.test(path)) {
            root.layoutPicked(path);
        } else {
            root.filePicked(path);
        }
    }
}
