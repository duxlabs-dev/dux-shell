pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Settings.Widgets

GridLayout {
    id: root

    property string currentValue: "integrated"
    property bool twoTone: SettingsMetrics.sidebarTwoTone
    readonly property int focusIndex: Math.max(0, options.findIndex(option => option.value === currentValue))
    signal selected(string value)

    readonly property var options: [
        {
            "value": "integrated",
            "label": I18n.tr("Integrated", "settings window layout: window buttons sit in the page title row"),
            "description": I18n.tr("Buttons share the title row", "settings window layout description")
        },
        {
            "value": "handle",
            "label": I18n.tr("Handle", "settings window layout: a thin drag handle replaces the title row"),
            "description": I18n.tr("Thin drag handle, right-click for actions", "settings window layout description")
        },
        {
            "value": "hidden",
            "label": I18n.tr("Hidden"),
            "description": I18n.tr("No title area, close with Esc", "settings window layout description")
        }
    ]

    function choose(index) {
        const count = options.length;
        const target = (index + count) % count;
        selected(options[target].value);
        tiles.itemAt(target)?.forceActiveFocus(Qt.TabFocusReason);
    }

    function chooseInRange(index): bool {
        if (index < 0 || index >= options.length)
            return false;
        choose(index);
        return true;
    }

    width: parent?.width ?? 0
    columns: Math.max(1, Math.min(options.length, Math.floor((width + columnSpacing) / (SettingsMetrics.windowLayoutTileMinWidth + columnSpacing))))
    columnSpacing: SettingsMetrics.tileGap
    rowSpacing: SettingsMetrics.tileGap
    opacity: enabled ? 1 : SettingsMetrics.disabledOpacity
    Accessible.role: Accessible.Grouping
    Accessible.name: I18n.tr("Layout", "noun, settings section title for arrangement options")

    Repeater {
        id: tiles
        model: root.options

        Rectangle {
            id: tile
            required property var modelData
            required property int index

            readonly property bool isActive: root.currentValue === modelData.value

            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumWidth: 0
            implicitWidth: SettingsMetrics.windowLayoutTileMinWidth
            implicitHeight: tileContent.implicitHeight + Theme.spacingS * 2
            radius: Theme.cornerRadiusM
            color: SettingsMetrics.controlColor
            border.width: isActive ? Theme.outlineWidthFocused : Theme.layerOutlineWidth
            border.color: isActive ? Theme.primary : Theme.outlineMedium

            // A radio group is one tab stop; arrows move the choice within it
            activeFocusOnTab: index === root.focusIndex
            Accessible.role: Accessible.RadioButton
            Accessible.name: modelData.label
            Accessible.description: modelData.description
            Accessible.checkable: true
            Accessible.checked: isActive
            Accessible.onPressAction: root.selected(modelData.value)
            Keys.onSpacePressed: root.selected(modelData.value)
            Keys.onEnterPressed: root.selected(modelData.value)
            Keys.onReturnPressed: root.selected(modelData.value)
            Keys.onLeftPressed: root.choose(index + (I18n.isRtl ? 1 : -1))
            Keys.onRightPressed: root.choose(index + (I18n.isRtl ? -1 : 1))
            Keys.onUpPressed: event => event.accepted = root.chooseInRange(index - root.columns)
            Keys.onDownPressed: event => event.accepted = root.chooseInRange(index + root.columns)

            FocusRing {
                id: tileRing
            }

            StateLayer {
                stateColor: Theme.primary
                focused: tileRing.visible
                onClicked: {
                    tileRing.pointerFocused = true;
                    tile.forceActiveFocus(Qt.MouseFocusReason);
                    root.selected(tile.modelData.value);
                }
            }

            Column {
                id: tileContent

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Theme.spacingS
                spacing: Theme.spacingXS

                Rectangle {
                    id: mini

                    readonly property string layout: tile.modelData.value
                    readonly property real inset: Theme.spacingXS
                    readonly property real headerBand: layout === "hidden" ? inset : inset * 2
                    readonly property real split: Math.round(width * SettingsMetrics.windowLayoutPreviewSplit)
                    readonly property real seam: split + inset / 2

                    width: parent.width
                    height: Math.round(width * SettingsMetrics.windowLayoutPreviewRatio)
                    radius: Theme.cornerRadiusS
                    color: Theme.hostSurface
                    clip: true

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: mini.seam
                        color: root.twoTone ? SettingsMetrics.sidebarColor : SettingsMetrics.paneColor
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: mini.width - mini.seam
                        color: SettingsMetrics.paneColor
                    }

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.margins: mini.inset
                        anchors.topMargin: mini.headerBand
                        width: mini.split - mini.inset
                        radius: Theme.cornerRadiusXS
                        color: SettingsMetrics.rowColor
                    }

                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.margins: mini.inset
                        anchors.topMargin: mini.headerBand
                        width: mini.width - mini.split - mini.inset * 2
                        radius: Theme.cornerRadiusXS
                        color: SettingsMetrics.rowColor
                    }

                    // Window buttons in the page title row
                    Rectangle {
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: mini.inset * 2
                        width: Theme.spacingL
                        height: Theme.spacingXS
                        radius: Theme.fullRadius(width, height)
                        color: Theme.primary
                        visible: mini.layout === "integrated"
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (mini.headerBand - height) / 2
                        width: Math.round(mini.width * SettingsMetrics.windowLayoutPreviewSplit)
                        height: Theme.spacingXXS
                        radius: Theme.fullRadius(width, height)
                        color: Theme.surfaceVariantText
                        visible: mini.layout === "handle"
                    }
                }

                StyledText {
                    width: parent.width
                    topPadding: Theme.spacingXS
                    text: tile.modelData.label
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Theme.fontWeightMedium
                    color: tile.isActive ? Theme.primary : Theme.surfaceText
                    horizontalAlignment: Text.AlignLeft
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    text: tile.modelData.description
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    horizontalAlignment: Text.AlignLeft
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
