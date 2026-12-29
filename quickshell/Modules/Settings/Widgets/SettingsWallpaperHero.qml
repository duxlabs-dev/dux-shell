pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

// M3 hero carousel of the home and lock screens: the focused one is large, the other a narrow masked peek.
Item {
    id: root

    property string screenName: ""
    property string homePath: ""
    property var homeComposition: null
    property string homeFillModeName: ""
    property real homePosX: 50
    property real homePosY: 50
    property real homeZoomScale: 1.0
    property bool homeRepositionable: false
    property bool homeCanUndo: false
    property real aspectRatio: 16 / 9
    // false unloads the lock preview's clock widgets.
    property bool active: true
    property int focusedIndex: 0

    signal browse
    signal pickColor
    signal clear
    signal homePositionDragged(real posX, real posY)
    signal homePositionCommitted(real posX, real posY)
    signal homeDragCanceled
    signal homeUndoRequested
    signal openWallpaperSettings
    signal lockActivated(bool keyboard)
    signal browseLock
    signal clearLock

    readonly property real gap: Theme.spacingS
    // Matches the row's top padding, so the caption sits evenly between the card edge and the previews.
    readonly property real captionGap: SettingsMetrics.heroPadding
    readonly property real largeWidth: Math.round((width - gap) * (1 - SettingsMetrics.wallpaperHeroLockShare))
    readonly property real smallWidth: Math.max(0, width - gap - largeWidth)
    readonly property real trackHeight: Math.round(largeWidth / Math.max(0.1, aspectRatio))
    readonly property real progress: motion.value
    readonly property bool settled: !motion.running
    // The pair always spans the same width, so a spring overshoot only trades width between them.
    readonly property real homeWidth: Math.max(0, Math.min(largeWidth + smallWidth, largeWidth - (largeWidth - smallWidth) * progress))
    readonly property real lockWidth: largeWidth + smallWidth - homeWidth
    readonly property string lockPath: SettingsData.lockScreenWallpaperPath

    height: caption.implicitHeight + captionGap + trackHeight

    function focusItem(index, keyboard) {
        focusedIndex = index;
        if (!keyboard)
            return;
        if (index === 0) {
            homeThumb.pointerFocused = false;
            homeThumb.forceActiveFocus(Qt.TabFocusReason);
            return;
        }
        lockSlot.pointerFocused = false;
        lockSlot.forceActiveFocus(Qt.TabFocusReason);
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

    HoverHandler {
        id: hover
    }

    function pointerOver(slot) {
        if (!hover.hovered)
            return false;
        const point = hover.point.position;
        return point.x >= slot.x && point.x < slot.x + slot.width && point.y >= slot.y && point.y < slot.y + slot.height;
    }

    function settledLeft(slot) {
        return (slot.index === 0) !== I18n.isRtl ? 0 : width - largeWidth;
    }

    component Slot: Item {
        id: slot

        required property int index
        property bool clickable: true
        property bool pointerFocused: false
        property bool ringShown: activeFocus && !pointerFocused
        property string label: ""
        property real focusX: root.largeWidth / 2
        default property alias content: holder.data
        readonly property real emphasis: Math.max(0, Math.min(1, index === 0 ? 1 - root.progress : root.progress))
        property bool actionFocused: false
        readonly property bool actionsReady: root.settled && root.focusedIndex === index
        property real actionReveal: actionsReady && (root.pointerOver(slot) || ringShown || actionFocused) ? 1 : 0

        Behavior on actionReveal {
            NumberAnimation {
                duration: SettingsMetrics.fadeDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
            }
        }

        signal activated(bool keyboard)

        x: (index === 0) !== I18n.isRtl ? 0 : root.width - width
        y: caption.implicitHeight + root.captionGap
        width: index === 0 ? root.homeWidth : root.lockWidth
        height: root.trackHeight
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: activated(false)
        Keys.onReturnPressed: activated(true)
        Keys.onEnterPressed: activated(true)
        Keys.onSpacePressed: activated(true)
        Keys.onLeftPressed: event => {
            const mods = event.modifiers & ~Qt.KeypadModifier;
            if (mods !== Qt.NoModifier) {
                event.accepted = false;
                return;
            }
            root.step(-1);
        }
        Keys.onRightPressed: event => {
            const mods = event.modifiers & ~Qt.KeypadModifier;
            if (mods !== Qt.NoModifier) {
                event.accepted = false;
                return;
            }
            root.step(1);
        }
        onActiveFocusChanged: {
            if (!activeFocus)
                pointerFocused = false;
        }

        RoundedClip {
            id: mask

            anchors.fill: parent
            radius: Math.min(Theme.groupedListOuterRadius, width / 2)

            // Content keeps the large size, so the mask reveals it instead of squeezing it.
            Item {
                id: holder
                x: Math.max(mask.width - root.largeWidth, Math.min(0, mask.width / 2 - slot.focusX))
                width: root.largeWidth
                height: mask.height
            }

            StateLayer {
                visible: slot.clickable
                onClicked: {
                    slot.pointerFocused = slot.activeFocus;
                    slot.activated(false);
                }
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

        HoverHandler {
            onHoveredChanged: hovered ? slotTip.schedule() : slotTip.dismiss()
        }

        DTooltipHost {
            id: slotTip
            text: root.focusedIndex !== slot.index ? slot.label : null
            target: slot
        }
    }

    component Shortcut: DActionButton {
        property Slot slot: lockSlot
        property bool leading: false

        x: root.settledLeft(slot) + ((leading !== I18n.isRtl) ? Theme.spacingS : root.largeWidth - width - Theme.spacingS)
        y: slot.y + slot.height - height - Theme.spacingS
        opacity: slot.actionReveal
        visible: slot.actionsReady
        buttonSize: Theme.iconButtonSize
        iconSize: Theme.iconSizeMedium
        backgroundColor: SettingsMetrics.controlSurface
        iconColor: Theme.surfaceText
    }

    StyledText {
        id: caption
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        text: root.focusedIndex === 0 ? homeSlot.label : lockSlot.label
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
        color: Theme.surfaceText
        wrapMode: Text.Wrap
    }

    Slot {
        id: homeSlot
        index: 0
        clickable: root.focusedIndex !== 0
        ringShown: (activeFocus && !pointerFocused) || homeThumb.keyboardFocused
        activeFocusOnTab: root.focusedIndex !== 0
        label: I18n.tr("Desktop")
        onActivated: keyboard => root.focusItem(0, keyboard)

        SettingsWallpaperThumb {
            id: homeThumb
            anchors.fill: parent
            radius: 0
            aspectRatio: root.aspectRatio
            interactive: root.focusedIndex === 0 && root.settled
            showFocusRing: false
            path: root.homePath
            fillModeName: root.homeFillModeName
            posX: root.homePosX
            posY: root.homePosY
            zoomScale: root.homeZoomScale
            monitorKey: root.screenName
            repositionable: root.homeRepositionable
            canUndo: root.homeCanUndo
            showMaterial: true
            materialComposition: root.homeComposition
            activateIcon: "settings"
            activateText: I18n.tr("Wallpapers")
            clickActivates: false
            Keys.onLeftPressed: event => {
                const mods = event.modifiers & ~Qt.KeypadModifier;
                if (mods !== Qt.NoModifier) {
                    event.accepted = false;
                    return;
                }
                root.step(-1);
            }
            Keys.onRightPressed: event => {
                const mods = event.modifiers & ~Qt.KeypadModifier;
                if (mods !== Qt.NoModifier) {
                    event.accepted = false;
                    return;
                }
                root.step(1);
            }
            onPositionDragged: (x, y) => root.homePositionDragged(x, y)
            onPositionCommitted: (x, y) => root.homePositionCommitted(x, y)
            onDragCanceled: root.homeDragCanceled()
            onUndoRequested: root.homeUndoRequested()
            onBrowse: root.browse()
            onPickColor: root.pickColor()
            onClear: root.clear()
            onActivated: root.openWallpaperSettings()
        }
    }

    Slot {
        id: lockSlot
        actionFocused: lockSettings.visualFocus || lockBrowse.visualFocus || lockUseDesktop.visualFocus

        index: 1
        activeFocusOnTab: true
        label: I18n.tr("Lock screen")
        Accessible.description: root.lockPath ? root.lockPath.split("/").pop() : I18n.tr("Use desktop wallpaper")
        onActivated: keyboard => {
            if (root.focusedIndex === 1)
                root.lockActivated(keyboard);
            else
                root.focusItem(1, keyboard);
        }

        focusX: lockPreview.focusX

        SettingsLockPreview {
            id: lockPreview
            anchors.fill: parent
            radius: 0
            screenName: root.screenName
            active: root.active
            showAllWidgets: lockSlot.actionsReady
        }
    }

    Shortcut {
        id: lockSettings
        leading: true
        iconName: "settings"
        tooltipText: I18n.tr("Lock screen")
        onClicked: root.lockActivated(visualFocus)
    }

    Shortcut {
        id: lockBrowse
        iconName: "folder_open"
        Accessible.name: I18n.tr("Browse")
        onClicked: root.browseLock()
    }

    DButton {
        id: lockUseDesktop

        readonly property real edgeOffset: Theme.spacingS * 2 + Theme.iconButtonSize

        x: root.settledLeft(lockSlot) + (I18n.isRtl ? edgeOffset : root.largeWidth - width - edgeOffset)
        y: lockSlot.y + lockSlot.height - height - Theme.spacingS
        maximumWidth: Math.max(0, root.largeWidth - edgeOffset * 2 - Theme.spacingS)
        wrapText: true
        buttonHeight: Theme.iconButtonSize
        opacity: lockSlot.actionReveal
        visible: root.lockPath !== "" && lockSlot.actionsReady
        variant: "tonal"
        backgroundColor: SettingsMetrics.controlSurface
        textColor: Theme.surfaceText
        iconName: "sync"
        text: I18n.tr("Use desktop wallpaper")
        onClicked: root.clearLock()
    }
}
