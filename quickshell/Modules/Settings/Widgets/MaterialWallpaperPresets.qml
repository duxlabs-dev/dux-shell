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
    readonly property int columns: Math.max(1, Math.min(options.length, Math.floor(width / SettingsMetrics.previewTileMinWidth)))
    readonly property real tileWidth: (width - spacing * (columns - 1)) / columns
    property real labelHeight: 0
    readonly property real tileHeight: (tileWidth - Theme.spacingS * 2) / aspectRatio + labelHeight + Theme.spacingM * 2

    function measureLabels() {
        let tallest = 0;
        for (let i = 0; i < tiles.count; i++)
            tallest = Math.max(tallest, tiles.itemAt(i)?.labelHeight ?? 0);
        labelHeight = tallest;
    }

    signal selected(string preset)
    signal removeRequested(string preset, string label)

    width: parent.width
    spacing: Theme.spacingS

    component PresetTile: Rectangle {
        id: tile

        required property var modelData
        readonly property bool selected: root.preset === modelData.id
        readonly property string label: MaterialWallpaperOptions.profileLabel(modelData)
        readonly property real labelHeight: caption.implicitHeight
        onLabelHeightChanged: Qt.callLater(root.measureLabels)
        readonly property var scene: Art.composition({
            "preset": modelData.id,
            "seed": root.seed
        }, root.profiles)

        width: root.tileWidth
        height: root.tileHeight
        radius: Theme.cornerRadiusM
        color: selected ? Theme.primary : SettingsMetrics.controlColor
        border.width: selected ? 0 : Theme.layerOutlineWidth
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

        RoundedClip {
            id: preview
            x: Theme.spacingS
            y: Theme.spacingS
            width: parent.width - Theme.spacingS * 2
            height: width / root.aspectRatio
            radius: Theme.cornerRadiusS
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
        StyledText {
            id: caption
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
            anchors.top: preview.top
            anchors.right: preview.right
            anchors.margins: Theme.spacingXS
            visible: hover.hovered || tile.activeFocus || activeFocus
            buttonSize: Theme.iconSizeLarge
            width: buttonSize
            iconName: "delete"
            iconSize: Theme.iconSizeMedium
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
}
