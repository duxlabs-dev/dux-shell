.pragma library

.import "WallpaperFormats.js" as WallpaperFormats

function source(customPath, desktopPath) {
    return customPath !== "" ? customPath : (desktopPath || "");
}

function usesVideo(customPath, desktopPath) {
    return WallpaperFormats.isVideo(source(customPath, desktopPath));
}
