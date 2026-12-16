pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Settings.Widgets

// Installed icon or cursor themes as preview cards: pick one, install from the header, remove from a card.
SettingsRow {
    id: root

    required property ThemePackManager packs
    property var themes: []
    property string currentValue: ""
    property var labelOf: name => name
    property var detailOf: name => ""
    property var previewsOf: name => []
    // Small icons on a card, such as the modes that use it.
    property var marksOf: name => []
    property var removableOf: name => false
    property string fallbackIcon: "palette"
    property bool previewsActive: true
    // [{value, text, icon}] for a segmented target above the cards; empty hides it.
    property var targetOptions: []
    property var targetValue
    property int focusedIndex: -1
    readonly property int currentIndex: themes.indexOf(currentValue)
    readonly property int focusIndex: Math.max(0, Math.min(focusedIndex >= 0 ? focusedIndex : currentIndex, themes.length - 1))
    readonly property real stripHeight: Theme.iconSizeLarge + Theme.spacingS * 2
    readonly property real labelLineHeight: Math.max(Theme.iconSizeSmall, Math.ceil(labelMetrics.height))

    signal picked(string name)
    signal targetPicked(var value)

    function pick(name) {
        if (name === currentValue)
            return;
        picked(name);
    }

    function focusCard(index) {
        if (index < 0 || index >= cards.count)
            return false;
        focusedIndex = index;
        cards.itemAt(index)?.forceActiveFocus(Qt.TabFocusReason);
        return true;
    }

    DButton {
        text: I18n.tr("Archive", "button, picks an archive file to install a theme from")
        iconName: "folder_zip"
        variant: "tonal"
        busy: root.packs.installing && !root.packs.installFolder
        enabled: !root.packs.installing
        tooltipText: I18n.tr("Install theme")
        onClicked: root.packs.browse(false)
    }

    DButton {
        text: I18n.tr("Folder", "button, picks a folder to install a theme from")
        iconName: "folder_open"
        variant: "tonal"
        busy: root.packs.installing && root.packs.installFolder
        enabled: !root.packs.installing
        tooltipText: I18n.tr("Install theme")
        onClicked: root.packs.browse(true)
    }

    FontMetrics {
        id: labelMetrics
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeSmall
    }

    body: Column {
        width: parent.width
        spacing: Theme.spacingM

        SettingsLabeledSegments {
            width: parent.width
            visible: root.targetOptions.length > 0
            options: root.targetOptions
            currentValue: root.targetValue
            onSelected: value => root.targetPicked(value)
        }

        GridLayout {
            id: grid

            width: parent.width
            columns: Math.max(1, Math.floor((width + columnSpacing) / (SettingsMetrics.previewTileMinWidth + columnSpacing)))
            columnSpacing: SettingsMetrics.tileGap
            rowSpacing: SettingsMetrics.tileGap
            Accessible.role: Accessible.Grouping
            Accessible.name: root.title

            Repeater {
                id: cards
                model: root.themes

                Rectangle {
                    id: card

                    required property string modelData
                    required property int index
                    readonly property bool isActive: modelData === root.currentValue
                    readonly property bool removable: root.removableOf(modelData)
                    readonly property var previews: root.previewsActive ? root.previewsOf(modelData) : []
                    readonly property string detail: root.detailOf(modelData)
                    readonly property int previewFit: Math.max(1, Math.floor((strip.width - Theme.spacingS * 2 + Theme.spacingS) / (Theme.iconSizeLarge + Theme.spacingS)))

                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: SettingsMetrics.previewTileMinWidth
                    implicitHeight: root.stripHeight + root.labelLineHeight + Theme.spacingS * 3
                    radius: Theme.cornerRadiusM
                    color: SettingsMetrics.controlColor
                    border.width: isActive ? Theme.outlineWidthFocused : Theme.layerOutlineWidth
                    border.color: isActive ? Theme.primary : Theme.outlineMedium

                    // One tab stop for the group; arrows move focus and only Space or Enter applies, since applying a theme is heavy
                    activeFocusOnTab: index === root.focusIndex
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: root.labelOf(modelData)
                    Accessible.description: detail
                    Accessible.checkable: true
                    Accessible.checked: isActive
                    Accessible.onPressAction: root.pick(modelData)
                    Keys.onSpacePressed: root.pick(modelData)
                    Keys.onEnterPressed: root.pick(modelData)
                    Keys.onReturnPressed: root.pick(modelData)
                    Keys.onLeftPressed: root.focusCard(index + (I18n.isRtl ? 1 : -1))
                    Keys.onRightPressed: root.focusCard(index + (I18n.isRtl ? -1 : 1))
                    Keys.onUpPressed: event => event.accepted = root.focusCard(index - grid.columns)
                    Keys.onDownPressed: event => event.accepted = root.focusCard(index + grid.columns)
                    Keys.onDeletePressed: {
                        if (card.removable)
                            root.packs.confirmRemove(card.modelData);
                    }
                    onActiveFocusChanged: {
                        if (activeFocus)
                            root.focusedIndex = index;
                    }

                    FocusRing {
                        id: cardRing
                    }

                    StateLayer {
                        id: cardState
                        stateColor: Theme.primary
                        focused: cardRing.visible
                        onClicked: {
                            cardRing.pointerFocused = true;
                            card.forceActiveFocus(Qt.MouseFocusReason);
                            root.pick(card.modelData);
                        }
                    }

                    Column {
                        id: content

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: Theme.spacingS
                        spacing: Theme.spacingS

                        Rectangle {
                            id: strip

                            width: parent.width
                            height: root.stripHeight
                            radius: Theme.cornerRadiusS
                            color: Theme.foregroundColor(Theme.chipSurfaceNested, true)
                            clip: true

                            Row {
                                anchors.centerIn: parent
                                spacing: Theme.spacingS

                                Repeater {
                                    model: card.previews.slice(0, card.previewFit)

                                    DSVGIcon {
                                        required property string modelData

                                        source: modelData
                                        size: Theme.iconSizeLarge
                                    }
                                }
                            }

                            DIcon {
                                anchors.centerIn: parent
                                visible: root.previewsActive && card.previews.length === 0
                                name: root.fallbackIcon
                                size: Theme.iconSizeMedium
                                color: Theme.surfaceVariantText
                            }
                        }

                        RowLayout {
                            width: parent.width
                            height: root.labelLineHeight
                            spacing: Theme.spacingXS

                            StyledText {
                                Layout.fillWidth: true
                                text: root.labelOf(card.modelData)
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: card.isActive ? Theme.fontWeightMedium : Theme.fontWeight
                                color: card.isActive ? Theme.primary : Theme.surfaceText
                                horizontalAlignment: Text.AlignLeft
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }

                            Repeater {
                                model: root.marksOf(card.modelData)

                                DIcon {
                                    required property string modelData

                                    name: modelData
                                    size: Theme.iconSizeSmall
                                    color: card.isActive ? Theme.primary : Theme.surfaceVariantText
                                }
                            }
                        }
                    }

                    DActionButton {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        anchors.margins: Theme.spacingXS
                        visible: card.removable && (card.activeFocus || activeFocus || hovered || cardState.containsMouse)
                        iconName: "delete"
                        iconColor: Theme.error
                        backgroundColor: SettingsMetrics.controlSurface
                        tooltipText: I18n.tr("Remove")
                        onClicked: root.packs.confirmRemove(card.modelData)
                    }
                }
            }
        }
    }
}
