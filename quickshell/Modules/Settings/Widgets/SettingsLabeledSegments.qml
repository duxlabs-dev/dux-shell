pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    // [{value, text, icon}]
    property var options: []
    property var currentValue
    readonly property int currentIndex: options.findIndex(option => option.value === currentValue)
    property int focusedIndex: -1
    readonly property int focusIndex: Math.max(0, Math.min(focusedIndex >= 0 ? focusedIndex : currentIndex, options.length - 1))
    readonly property real segmentWidth: options.length > 0 ? (width - track.spacing * (options.length - 1)) / options.length : 0
    readonly property real widestLabel: {
        if (!labelMetrics.font.family)
            return 0;
        let widest = 0;
        for (const option of options)
            widest = Math.max(widest, labelMetrics.advanceWidth(option.text ?? ""));
        return widest;
    }
    // Narrow tracks drop the icon first, then step the label down a size before wrapping
    readonly property bool showIcons: segmentWidth >= widestLabel + Theme.iconSizeSmall + Theme.spacingS + Theme.spacingM * 2
    readonly property bool smallLabels: segmentWidth < widestLabel + Theme.spacingS * 2

    signal selected(var value)

    function focusSegment(index) {
        if (index < 0 || index >= options.length)
            return;
        focusedIndex = index;
        repeater.itemAt(index)?.forceActiveFocus(Qt.TabFocusReason);
    }

    implicitHeight: Math.max(Theme.buttonHeightS, track.implicitHeight)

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
        spacing: Theme.pillControls ? Theme.groupedListGap : Theme.spacingXS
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
                implicitHeight: segmentContent.implicitHeight + Theme.spacingS * 2
                first: index === 0
                last: index === root.options.length - 1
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
                    id: segmentContent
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
                        width: Math.max(0, Math.min(Math.ceil((root.smallLabels ? smallLabelMetrics : labelMetrics).advanceWidth(text)) + 1, segment.width - Theme.spacingS * 2 - (segment.iconShown ? Theme.iconSizeSmall + parent.spacing : 0)))
                        text: segment.modelData.text
                        font.pixelSize: root.smallLabels ? Theme.fontSizeSmall : Theme.fontSizeMedium
                        font.weight: Theme.fontWeightMedium
                        color: segment.contentColor
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
