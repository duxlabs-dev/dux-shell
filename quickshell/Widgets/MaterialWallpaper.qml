import QtQuick
import qs.Common
import qs.DCommon.Widgets as Shared

Shared.DMaterialWallpaper {
    property bool light: Theme.isLightMode

    palette: Theme.wallpaperPalette(light)
}
