import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings

// The lock wallpaper, unblurred, with only the lock screen's own clock and date widgets on it.
Item {
    id: root

    property string screenName: ""
    // false unloads the clock widgets, so nothing ticks while the preview is off screen.
    property bool active: true
    property real radius: Theme.cornerRadiusM
    // Hover and keyboard focus reveal the lock settings, change and clear actions.
    property bool interactive: false

    readonly property var display: Quickshell.screens.find(screen => screen.name === screenName) ?? Quickshell.screens[0] ?? null
    readonly property string displayName: display?.name ?? ""
    readonly property string lockPath: SettingsData.lockScreenWallpaperPath
    readonly property real aspect: display ? display.width / display.height : Math.max(1, width) / Math.max(1, height)

    signal openSettings
    signal browse
    signal clear

    Accessible.role: Accessible.Graphic
    Accessible.name: I18n.tr("Lock screen")

    ClippingRectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"

        SettingsWallpaperThumb {
            id: thumb
            anchors.centerIn: parent
            height: Math.max(root.width / root.aspect, root.height)
            width: height * root.aspect
            radius: 0
            interactive: root.interactive
            showFocusRing: false
            allowColor: false
            clearable: root.lockPath !== ""
            activateIcon: "lock"
            activateText: I18n.tr("Lock screen")
            placeholderIcon: "lock"
            showMaterial: root.lockPath === ""
            materialComposition: SessionData.getMonitorMaterialWallpaper(root.displayName)
            path: root.lockPath || SessionData.getMonitorWallpaperImage(root.displayName) || ""
            fillModeName: SettingsData.lockScreenWallpaperFillMode || (root.lockPath !== "" ? "Fill" : SessionData.getMonitorWallpaperFillMode(root.displayName))
            onActivated: root.openSettings()
            onBrowse: root.browse()
            onClear: root.clear()

            LockScreenMinimap {
                anchors.fill: parent
                screen: root.display
                scrimAlpha: 0
                widgetTypes: ["desktopClock", "lockDate"]
                active: root.active && root.visible && root.width > 0
            }
        }
    }

    FocusRing {
        visible: thumb.activeFocus
    }
}
