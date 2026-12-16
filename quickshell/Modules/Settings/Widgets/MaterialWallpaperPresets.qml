pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets
import "../../../DCommon/Common/MaterialWallpaper.js" as Art

Flow {
    id: root

    property string preset: Art.defaultPreset
    property string seed: Art.defaultSeed
    property real aspectRatio: Art.designWidth / Art.designHeight
    property bool light: Theme.isLightMode
    readonly property var profiles: SessionData.materialWallpaperProfiles
    readonly property var options: Art.profiles(profiles)
    // One row of unlabeled tiles sized for viewWidth, for a horizontal scroller.
    property bool strip: false
    property real viewWidth: parent?.width ?? 0
    property int stripColumns: Math.max(2, Math.min(SettingsMetrics.wallpaperStripColumns, Math.floor(viewWidth / SettingsMetrics.wallpaperStripTileMinWidth)))
    property bool showImport: true
    readonly property bool showRestore: strip && Art.hiddenBuiltins(profiles).length > 0
    readonly property int columns: strip ? stripColumns : Math.max(1, Math.min(tileCount, Math.floor(width / SettingsMetrics.previewTileMinWidth)))
    readonly property real tileWidth: ((strip ? viewWidth : width) - spacing * (columns - 1)) / columns
    readonly property real labelHeight: {
        let tallest = 0;
        for (let i = 0; i < tiles.count; i++)
            tallest = Math.max(tallest, (tiles.itemAt(i) as PresetTile)?.labelHeight ?? 0);
        return tallest;
    }
    readonly property real tileHeight: strip ? Math.round(tileWidth / aspectRatio) : (tileWidth - Theme.spacingS * 2) / aspectRatio + labelHeight + Theme.spacingM * 2
    readonly property real tileRadius: strip ? Math.min(Theme.cornerRadiusXL, tileHeight / 2) : Theme.cornerRadiusM
    readonly property int tileCount: options.length + (showImport ? 1 : 0) + (showRestore ? 1 : 0)
    signal selected(string preset)
    signal removeRequested(string preset, string label)
    signal importRequested
    signal restoreRequested
    signal tileFocused(real x, real width)

    width: strip ? tileCount * (tileWidth + spacing) - spacing : parent.width
    spacing: Theme.spacingS

    component PresetTile: Rectangle {
        id: tile

        required property var modelData
        readonly property bool selected: root.preset === modelData.id
        readonly property string label: MaterialWallpaperOptions.profileLabel(modelData)
        readonly property real labelHeight: root.strip ? 0 : caption.implicitHeight
        readonly property var scene: Art.composition({
            "preset": modelData.id,
            "seed": root.seed
        }, root.profiles)
        readonly property real inset: root.strip ? 0 : Theme.spacingS

        width: root.tileWidth
        height: root.tileHeight
        radius: root.tileRadius
        color: root.strip ? "transparent" : selected ? Theme.primary : SettingsMetrics.controlColor
        border.width: root.strip || selected ? 0 : Theme.layerOutlineWidth
        border.color: selected ? Theme.primary : Theme.outlineMedium
        activeFocusOnTab: true
        Accessible.role: Accessible.RadioButton
        Accessible.name: label
        Accessible.checked: selected
        Accessible.onPressAction: root.selected(modelData.id)
        Keys.onSpacePressed: root.selected(modelData.id)
        Keys.onReturnPressed: root.selected(modelData.id)
        Keys.onEnterPressed: root.selected(modelData.id)
        Keys.onDeletePressed: root.removeRequested(modelData.id, label)
        onActiveFocusChanged: {
            if (activeFocus)
                root.tileFocused(x, width);
        }

        RoundedClip {
            id: preview
            x: tile.inset
            y: tile.inset
            width: parent.width - tile.inset * 2
            height: root.strip ? parent.height : width / root.aspectRatio
            radius: root.strip ? tile.radius : Theme.cornerRadiusS
            StyledRect {
                anchors.fill: parent
                radius: 0
                color: Theme.surface
            }
            MaterialWallpaper {
                anchors.fill: parent
                composition: tile.scene
                light: root.light
            }
        }
        StyledRect {
            anchors.fill: parent
            visible: root.strip && tile.selected
            radius: tile.radius
            border.width: Theme.outlineWidthFocused
            border.color: Theme.primary
        }
        StyledText {
            id: caption
            visible: !root.strip
            anchors.top: preview.bottom
            anchors.topMargin: Theme.spacingS
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - Theme.spacingM * 2
            text: tile.label
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            color: tile.selected ? Theme.primaryText : Theme.surfaceText
            font.pixelSize: Theme.fontSizeSmall
        }
        FocusRing {
            id: ring
        }
        HoverHandler {
            id: hover
        }
        StateLayer {
            anchors.fill: parent
            cornerRadius: tile.radius
            stateColor: Theme.primary
            focused: ring.visible
            onClicked: {
                ring.pointerFocused = true;
                tile.forceActiveFocus(Qt.MouseFocusReason);
                root.selected(tile.modelData.id);
            }
        }
        DIconButton {
            anchors.top: root.strip ? undefined : preview.top
            anchors.verticalCenter: root.strip ? preview.verticalCenter : undefined
            anchors.right: preview.right
            anchors.margins: Theme.spacingXS
            visible: hover.hovered || tile.activeFocus || activeFocus
            iconName: "delete"
            variant: "tonal"
            Accessible.name: I18n.tr("Delete")
            onClicked: root.removeRequested(tile.modelData.id, tile.label)
        }
    }

    Repeater {
        id: tiles
        model: root.options

        PresetTile {}
    }

    SettingsActionTile {
        visible: root.showImport
        width: root.tileWidth
        height: root.tileHeight
        radius: root.tileRadius
        border.width: root.strip ? 0 : Theme.layerOutlineWidth
        border.color: Theme.outlineMedium
        iconName: root.strip ? "add_photo_alternate" : "add"
        iconSize: root.strip ? Theme.iconSize : Theme.iconSizeLarge
        iconColor: root.strip ? Theme.surfaceText : Theme.primary
        text: I18n.tr("Import")
        labelSize: root.strip ? Theme.fontSizeMedium : Theme.fontSizeSmall
        onActivated: root.importRequested()
        onActiveFocusChanged: {
            if (activeFocus)
                root.tileFocused(x, width);
        }
    }

    SettingsActionTile {
        visible: root.showRestore
        width: root.tileWidth
        height: root.tileHeight
        radius: root.tileRadius
        iconName: "restore"
        iconColor: Theme.surfaceText
        text: I18n.tr("Restore")
        labelSize: Theme.fontSizeMedium
        onActivated: root.restoreRequested()
        onActiveFocusChanged: {
            if (activeFocus)
                root.tileFocused(x, width);
        }
    }
}
