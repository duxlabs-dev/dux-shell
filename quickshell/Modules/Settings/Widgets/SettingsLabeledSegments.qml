pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

// A single-choice pill track whose checked segment is a tonal pill showing its icon. Arrows move focus, Space or Enter picks.
Rectangle {
    id: root

    // [{value, text, icon}]
    property var options: []
    property var currentValue
    readonly property int currentIndex: options.findIndex(option => option.value === currentValue)
    property int focusedIndex: -1
    readonly property int focusIndex: Math.max(0, Math.min(focusedIndex >= 0 ? focusedIndex : currentIndex, options.length - 1))
    readonly property real inset: Theme.spacingXS
    readonly property real segmentWidth: options.length > 0 ? (width - inset * 2 - track.spacing * (options.length - 1)) / options.length : 0
    readonly property real widestLabel: {
        if (!labelMetrics.font.family)
            return 0;
        let widest = 0;
        for (const option of options)
            widest = Math.max(widest, labelMetrics.advanceWidth(option.text ?? ""));
        return widest;
    }
    // Narrow tracks drop the icon first, then step the label down a size before eliding
    readonly property bool showIcons: segmentWidth >= widestLabel + Theme.iconSizeSmall + Theme.spacingS + Theme.spacingM * 2
    readonly property bool smallLabels: segmentWidth < widestLabel + Theme.spacingS * 2

    signal selected(var value)

    function focusSegment(index) {
        if (index < 0 || index >= options.length)
            return;
        focusedIndex = index;
        repeater.itemAt(index)?.forceActiveFocus(Qt.TabFocusReason);
    }

    implicitHeight: Theme.buttonHeightM
    radius: Theme.pillControls ? Theme.fullRadius(width, height) : Theme.cornerRadiusL
    color: SettingsMetrics.controlColor

    FontMetrics {
        id: labelMetrics
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
    }

    FontMetrics {
        id: smallLabelMetrics
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSizeSmall
        font.weight: Theme.fontWeightMedium
    }

    RowLayout {
        id: track
        anchors.fill: parent
        anchors.margins: root.inset
        spacing: Theme.spacingXS
        LayoutMirroring.enabled: I18n.isRtl
        LayoutMirroring.childrenInherit: true

        Repeater {
            id: repeater
            model: root.options

            DButtonGroupSegment {
                id: segment

                required property var modelData
                required property int index
                readonly property bool iconShown: checked && root.showIcons && !!modelData.icon

                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredWidth: 1
                outerRadius: Theme.pillControls ? Theme.fullRadius(height, height) : Theme.cornerRadiusM
                innerRadius: outerRadius
                pressedInnerRadius: outerRadius
                selectedColor: Theme.secondaryContainer
                selectedContentColor: Theme.onSecondaryContainer
                unselectedColor: "transparent"
                unselectedContentColor: Theme.surfaceVariantText
                color: checked ? (enabled ? selectedColor : Theme.onSurface_12) : unselectedColor
                checked: index === root.currentIndex
                focusPolicy: activeFocus || index === root.focusIndex ? Qt.StrongFocus : Qt.ClickFocus
                Accessible.role: Accessible.Button
                Accessible.name: modelData.text
                onActiveFocusChanged: {
                    if (activeFocus)
                        root.focusedIndex = index;
                }
                onClicked: root.selected(modelData.value)
                Keys.onLeftPressed: root.focusSegment(index + (I18n.isRtl ? 1 : -1))
                Keys.onRightPressed: root.focusSegment(index + (I18n.isRtl ? -1 : 1))

                Row {
                    anchors.centerIn: parent
                    spacing: Theme.spacingS

                    DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: segment.iconShown
                        name: segment.modelData.icon ?? ""
                        size: Theme.iconSizeSmall
                        color: segment.contentColor
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        // Sized from font metrics: an implicitWidth bound width sticks at its first, pre-layout elided value
                        width: Math.max(0, Math.min(Math.ceil((root.smallLabels ? smallLabelMetrics : labelMetrics).advanceWidth(text)) + 1, segment.width - Theme.spacingS * 2 - (segment.iconShown ? Theme.iconSizeSmall + parent.spacing : 0)))
                        text: segment.modelData.text
                        font.pixelSize: root.smallLabels ? Theme.fontSizeSmall : Theme.fontSizeMedium
                        font.weight: Theme.fontWeightMedium
                        color: segment.contentColor
                        elide: Text.ElideRight
                        maximumLineCount: 1
                    }
                }
            }
        }
    }
}
