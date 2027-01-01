.pragma library

.import "WallpaperFormats.js" as WallpaperFormats

function source(customPath, desktopPath) {
    return customPath !== "" ? customPath : (desktopPath || "");
}

function usesVideo(customPath, desktopPath) {
    return WallpaperFormats.isVideo(source(customPath, desktopPath));
}

function shouldPlayVideo(settingEnabled, allowVideo, asynchronous, isVideo, path) {
    return settingEnabled === true && allowVideo === true && !asynchronous && isVideo === true && path !== "";
}
