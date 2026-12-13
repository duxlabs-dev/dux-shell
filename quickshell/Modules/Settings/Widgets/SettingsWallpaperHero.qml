pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

// M3 hero carousel of the home and lock screens: the focused one is large, the other a narrow masked peek.
Item {
    id: root

    property string screenName: ""
    property string homePath: ""
    property var homeComposition: null
    property real aspectRatio: 16 / 9
    // false unloads the lock preview's clock widgets.
    property bool active: true
    property int focusedIndex: 0
    // Shows profile and wallpaper settings shortcuts on the home preview.
    property bool shortcutsShown: false

    signal browse
    signal pickColor
    signal clear
    signal lockActivated(bool keyboard)
    signal openProfiles
    signal openWallpaperSettings
    signal browseLock
    signal clearLock

    readonly property real gap: Theme.spacingS
    // Matches the row's top padding, so the caption sits evenly between the card edge and the previews.
    readonly property real captionGap: SettingsMetrics.heroPadding
    readonly property real largeWidth: Math.round((width - gap) * (1 - SettingsMetrics.wallpaperHeroLockShare))
    readonly property real smallWidth: Math.max(0, width - gap - largeWidth)
    readonly property real trackHeight: Math.round(largeWidth / Math.max(0.1, aspectRatio))
    readonly property real progress: motion.value
    // The pair always spans the same width, so a spring overshoot only trades width between them.
    readonly property real homeWidth: Math.max(0, Math.min(largeWidth + smallWidth, largeWidth - (largeWidth - smallWidth) * progress))
    readonly property real lockWidth: largeWidth + smallWidth - homeWidth
    readonly property string lockPath: SettingsData.lockScreenWallpaperPath

    height: caption.implicitHeight + captionGap + trackHeight

    function focusItem(index, keyboard) {
        focusedIndex = index;
        if (keyboard)
            (index === 0 ? homeThumb : lockSlot).forceActiveFocus();
    }

    function step(delta) {
        focusItem((I18n.isRtl ? -delta : delta) > 0 ? 1 : 0, true);
    }

    onFocusedIndexChanged: motion.retarget(focusedIndex)
    Component.onCompleted: motion.snapTo(focusedIndex)

    SpringMotion {
        id: motion

        readonly property var spring: Theme.springPreset("defaultSpatial")

        stiffness: spring.stiffness
        damping: spring.damping
        positionEpsilon: 1 / Math.max(1, root.largeWidth)
        velocityEpsilon: positionEpsilon * damping / (2 * mass)
    }

    component Slot: Item {
        id: slot

        required property int index
        property bool clickable: true
        property bool ringShown: activeFocus
        default property alias content: holder.data
        readonly property real emphasis: Math.max(0, Math.min(1, index === 0 ? 1 - root.progress : root.progress))

        signal activated(bool keyboard)

        x: (index === 0) !== I18n.isRtl ? 0 : root.width - width
        y: caption.implicitHeight + root.captionGap
        width: index === 0 ? root.homeWidth : root.lockWidth
        height: root.trackHeight
        Accessible.role: Accessible.Button
        Accessible.onPressAction: activated(false)
        Keys.onReturnPressed: activated(true)
        Keys.onEnterPressed: activated(true)
        Keys.onSpacePressed: activated(true)
        Keys.onLeftPressed: root.step(-1)
        Keys.onRightPressed: root.step(1)

        ClippingRectangle {
            id: mask

            anchors.fill: parent
            radius: Math.min(Theme.groupedListOuterRadius, width / 2)
            color: "transparent"

            // Content keeps the large size and stays centered, so the mask reveals it instead of squeezing it.
            Item {
                id: holder
                x: (mask.width - root.largeWidth) / 2
                width: root.largeWidth
                height: mask.height
            }

            StateLayer {
                visible: slot.clickable
                onClicked: slot.activated(false)
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: mask.radius
            color: "transparent"

            FocusRing {
                visible: slot.ringShown
            }
        }
    }

    component Shortcut: DActionButton {
        property Slot slot: homeSlot
        property bool leading: false
        property bool shown: true
        // Count of buttons between this one and the slot's corner.
        property int order: 0
        readonly property real edgeOffset: Theme.spacingS + order * (width + Theme.spacingS)

        x: slot.x + ((leading !== I18n.isRtl) ? edgeOffset : slot.width - width - edgeOffset)
        y: slot.y + slot.height - height - Theme.spacingS
        // Only the large preview has room for them; they fade out as it shrinks.
        opacity: Math.max(0, Math.min(1, slot.emphasis * 2 - 1))
        visible: shown && opacity > 0
        buttonSize: Theme.iconButtonSize
        iconSize: Theme.iconSizeMedium
        backgroundColor: SettingsMetrics.controlSurface
        iconColor: Theme.surfaceText
    }

    StyledText {
        id: caption
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: root.focusedIndex === 0 ? I18n.tr("Home screen", "wallpaper settings preview caption for the desktop wallpaper") : I18n.tr("Lock screen")
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
        color: Theme.surfaceText
        elide: Text.ElideRight
    }

    Slot {
        id: homeSlot

        index: 0
        clickable: root.focusedIndex !== 0
        ringShown: activeFocus || homeThumb.activeFocus
        activeFocusOnTab: root.focusedIndex !== 0
        Accessible.name: I18n.tr("Home screen", "wallpaper settings preview caption for the desktop wallpaper")
        onActivated: keyboard => root.focusItem(0, keyboard)

        SettingsWallpaperThumb {
            id: homeThumb
            anchors.fill: parent
            radius: 0
            interactive: root.focusedIndex === 0
            showFocusRing: false
            path: root.homePath
            showMaterial: true
            materialComposition: root.homeComposition
            Keys.onLeftPressed: root.step(-1)
            Keys.onRightPressed: root.step(1)
            onBrowse: root.browse()
            onPickColor: root.pickColor()
            onClear: root.clear()
        }
    }

    Shortcut {
        leading: true
        shown: root.shortcutsShown
        iconName: "style"
        tooltipText: I18n.tr("Profiles", "settings page for saved setups of DMS settings")
        onClicked: root.openProfiles()
    }

    Shortcut {
        shown: root.shortcutsShown
        iconName: "wallpaper"
        tooltipText: I18n.tr("Wallpaper settings", "button opening the wallpaper folders and gallery page")
        onClicked: root.openWallpaperSettings()
    }

    Slot {
        id: lockSlot

        index: 1
        activeFocusOnTab: true
        Accessible.name: I18n.tr("Lock screen")
        Accessible.description: root.lockPath ? root.lockPath.split("/").pop() : I18n.tr("Use desktop wallpaper")
        onActivated: keyboard => {
            if (root.focusedIndex === 1)
                root.lockActivated(keyboard);
            else
                root.focusItem(1, keyboard);
        }

        SettingsLockPreview {
            anchors.fill: parent
            radius: 0
            screenName: root.screenName
            active: root.active
        }
    }

    Shortcut {
        slot: lockSlot
        leading: true
        iconName: "lock"
        tooltipText: I18n.tr("Lock screen")
        onClicked: root.lockActivated(visualFocus)
    }

    Shortcut {
        slot: lockSlot
        iconName: "folder_open"
        tooltipText: I18n.tr("Browse")
        onClicked: root.browseLock()
    }

    Shortcut {
        slot: lockSlot
        order: 1
        shown: root.lockPath !== ""
        iconName: "close"
        iconColor: Theme.error
        tooltipText: I18n.tr("Clear")
        onClicked: root.clearLock()
    }
}
