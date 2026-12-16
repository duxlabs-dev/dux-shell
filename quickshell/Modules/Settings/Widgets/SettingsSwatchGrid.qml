pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Settings.Widgets

Flow {
    id: root

    property var options: []
    property string currentValue: ""
    property bool compact: false
    // Bare round swatches for a one-line row; they wrap only past availableWidth
    property bool dots: false
    property real availableWidth: 0
    readonly property real dotSize: Theme.minimumTouchTargetSize
    property color dotColor: "transparent"
    property real maxHeight: 0
    property real minTileWidth: compact ? Theme.minimumTouchTargetSize + Theme.spacingM : SettingsMetrics.swatchTileMinWidth
    // option => {preview, badge, primary, secondary, tertiary}, re-evaluated per tile so `options` stays stable across theme changes
    property var resolveOption: null
    signal selected(string value)
    signal deleteRequested(string value)

    readonly property int columns: {
        if (dots)
            return Math.max(1, availableWidth > 0 ? Math.min(shownOptions.length, Math.floor((availableWidth + spacing) / (dotSize + spacing))) : shownOptions.length);
        return Math.max(1, Math.floor((width + spacing) / (minTileWidth + spacing)));
    }
    readonly property real tileWidth: dots ? dotSize : Math.floor((width - spacing * (columns - 1)) / columns)
    readonly property real compactTileHeight: Theme.minimumTouchTargetSize + Theme.spacingS * 2
    readonly property int maxRows: maxHeight > 0 && compact ? Math.max(1, Math.floor((maxHeight + spacing) / (compactTileHeight + spacing))) : 0
    readonly property var shownOptions: maxRows > 0 ? options.slice(0, columns * maxRows) : options

    function focusTile(index) {
        if (index < 0 || index >= repeater.count)
            return;
        repeater.itemAt(index)?.forceActiveFocus(Qt.TabFocusReason);
    }

    width: dots ? columns * tileWidth + spacing * (columns - 1) : parent?.width ?? 0
    spacing: dots ? Theme.spacingXS : Theme.spacingS

    Repeater {
        id: repeater
        model: root.shownOptions

        Rectangle {
            id: tile
            required property var modelData
            required property int index

            readonly property var option: root.resolveOption ? Object.assign({}, modelData, root.resolveOption(modelData)) : modelData
            readonly property bool isActive: root.currentValue === modelData.value
            readonly property bool hasPreview: !root.compact && !!option.preview
            readonly property bool deletable: !!modelData.deletable

            width: root.tileWidth
            height: root.dots ? root.dotSize : root.compact ? root.compactTileHeight : media.height + label.implicitHeight + Theme.spacingS * 3
            radius: root.dots ? Theme.fullRadius(width, height) : Theme.cornerRadiusM
            color: root.dots ? root.dotColor : SettingsMetrics.controlColor
            border.width: isActive ? Theme.outlineWidthFocused : root.dots ? 0 : Theme.layerOutlineWidth
            border.color: isActive ? Theme.primary : Theme.outlineMedium

            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.name: modelData.label
            Accessible.checkable: true
            Accessible.checked: isActive
            Accessible.onPressAction: root.selected(modelData.value)
            Keys.onSpacePressed: root.selected(modelData.value)
            Keys.onEnterPressed: root.selected(modelData.value)
            Keys.onReturnPressed: root.selected(modelData.value)
            Keys.onLeftPressed: event => tile.step(event, -1)
            Keys.onRightPressed: event => tile.step(event, 1)
            Keys.onDeletePressed: event => {
                if (!tile.deletable)
                    return;
                root.deleteRequested(tile.modelData.value);
                event.accepted = true;
            }

            function step(event, direction) {
                if (!root.dots) {
                    event.accepted = false;
                    return;
                }
                root.focusTile(index + (root.effectiveLayoutDirection === Qt.RightToLeft ? -direction : direction));
            }

            FocusRing {
                id: tileRing
            }

            StateLayer {
                id: tileState
                anchors.fill: parent
                stateColor: Theme.primary
                focused: tileRing.visible
                tooltipText: root.compact ? tile.modelData.label : null
                onClicked: {
                    tileRing.pointerFocused = true;
                    tile.forceActiveFocus(Qt.MouseFocusReason);
                    root.selected(tile.modelData.value);
                }
            }

            Item {
                id: media
                anchors.top: parent.top
                anchors.topMargin: Theme.spacingS
                anchors.horizontalCenter: parent.horizontalCenter
                width: tile.hasPreview ? parent.width - Theme.spacingS * 2 : root.dots ? root.dotSize - Theme.spacingS * 2 : Theme.minimumTouchTargetSize
                height: tile.hasPreview ? Math.round(width * SettingsMetrics.choiceCardPreviewRatio) : width

                Rectangle {
                    anchors.fill: parent
                    visible: tile.hasPreview
                    radius: Theme.cornerRadiusS
                    color: Theme.foregroundColor(Theme.chipSurfaceNested, true)
                    clip: true

                    Image {
                        id: previewImage
                        anchors.fill: parent
                        source: tile.hasPreview ? "file://" + tile.option.preview : ""
                        fillMode: Image.PreserveAspectFit
                        asynchronous: true
                        smooth: true
                        mipmap: true
                    }
                }

                DPaletteSwatch {
                    anchors.centerIn: parent
                    width: tile.hasPreview ? Theme.minimumTouchTargetSize : parent.width
                    height: width
                    visible: !tile.hasPreview || previewImage.status !== Image.Ready
                    primaryColor: tile.option.primary
                    secondaryColor: tile.option.secondary ?? tile.option.primary
                    tertiaryColor: tile.option.tertiary ?? tile.option.secondary ?? tile.option.primary
                }
            }

            DBadge {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: Theme.spacingXS
                visible: !root.compact && !!tile.option.badge
                text: tile.option.badge ?? ""
                color: Theme.secondaryContainer
                textColor: Theme.onSecondaryContainer
            }

            DActionButton {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Theme.spacingXS
                visible: tile.deletable && !root.compact && (tile.activeFocus || activeFocus || hovered || tileState.containsMouse)
                iconName: "delete"
                iconColor: Theme.error
                backgroundColor: SettingsMetrics.controlSurface
                Accessible.name: I18n.tr("Delete")
                onClicked: root.deleteRequested(tile.modelData.value)
            }

            StyledText {
                id: label
                visible: !root.compact
                anchors.top: media.bottom
                anchors.topMargin: Theme.spacingS
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: Theme.spacingXS
                anchors.rightMargin: Theme.spacingXS
                text: tile.modelData.label
                font.pixelSize: Theme.fontSizeSmall
                font.weight: tile.isActive ? Theme.fontWeightMedium : Theme.fontWeight
                color: tile.isActive ? Theme.primary : Theme.surfaceText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
    }
}
