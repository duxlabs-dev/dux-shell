import QtQuick
import Quickshell
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings

// The lock wallpaper, unblurred, with the lock screen's clock and date, or every lock widget once shown large.
Item {
    id: root

    property string screenName: ""
    // false unloads the clock widgets, so nothing ticks while the preview is off screen.
    property bool active: true
    property real radius: Theme.cornerRadiusM
    // Hover and keyboard focus reveal the lock settings and change actions.
    property bool interactive: false
    property bool showAllWidgets: false

    readonly property var display: Quickshell.screens.find(screen => screen.name === screenName) ?? Quickshell.screens[0] ?? null
    readonly property string displayName: display?.name ?? ""
    readonly property string lockPath: SettingsData.lockScreenWallpaperPath
    readonly property bool hasCustomLockWallpaper: lockPath !== ""
    readonly property real aspect: display ? display.width / display.height : Math.max(1, width) / Math.max(1, height)
    readonly property real focusX: thumb.x + minimap.focusX
    readonly property var wallpaperPos: {
        if (hasCustomLockWallpaper)
            return {
                x: 50,
                y: 50,
                scale: 1
            };
        SessionData.wallpaperPositions;
        SettingsUiState.liveWallpaperPosition;
        SessionData.perMonitorWallpaper;
        return SettingsUiState.getLiveWallpaperPosition(displayName, thumb.path);
    }

    signal openSettings
    signal browse

    Accessible.role: Accessible.Graphic
    Accessible.name: I18n.tr("Lock screen")

    RoundedClip {
        anchors.fill: parent
        radius: root.radius

        SettingsWallpaperThumb {
            id: thumb
            anchors.centerIn: parent
            height: Math.max(root.width / root.aspect, root.height)
            width: height * root.aspect
            aspectRatio: root.aspect
            radius: 0
            interactive: root.interactive
            showFocusRing: false
            allowColor: false
            clearable: false
            activateIcon: "settings"
            activateText: I18n.tr("Lock screen")
            placeholderIcon: "lock"
            showMaterial: !root.hasCustomLockWallpaper
            materialComposition: SessionData.getMonitorMaterialWallpaper(root.displayName)
            path: root.lockPath || SessionData.getMonitorWallpaperImage(root.displayName) || ""
            fillModeName: SettingsData.lockScreenWallpaperFillMode || (root.hasCustomLockWallpaper ? "Fill" : SessionData.getMonitorWallpaperFillMode(root.displayName))
            posX: root.wallpaperPos.x
            posY: root.wallpaperPos.y
            zoomScale: root.wallpaperPos.scale
            onActivated: root.openSettings()
            onBrowse: root.browse()

            LockScreenMinimap {
                id: minimap
                anchors.fill: parent
                screen: root.display
                scrimAlpha: 0
                widgetTypes: root.showAllWidgets ? [] : ["desktopClock", "lockDate"]
                active: root.active && root.visible && root.width > 0
            }
        }
    }

    FocusRing {
        visible: thumb.keyboardFocused
    }
}
