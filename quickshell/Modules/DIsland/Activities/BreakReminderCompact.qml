pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.Widgets
import qs.Modules.OSD

DestinationCompact {
    id: root

    required property var systemModel
    // surfaceVariantText is tinted for theme surfaces, so any other fill gets the foreground at a similar emphasis.
    readonly property color variantForeground: Qt.colorEqual(root.foreground, Theme.surfaceText) ? Theme.surfaceVariantText : Theme.withAlpha(root.foreground, Theme.surfaceTextMedium.a)

    activityId: root.systemModel.kind
    iconName: root.systemModel.iconName
    label: root.systemModel.title
    labelWidth: {
        let widest = 0;
        for (let s = 1; s <= Math.max(1, BreakReminderService.warningSeconds); s++)
            widest = Math.max(widest, DCommon.Fonts.textWidth(labelMeasurer.font, root.systemModel.breakLabel(s)));
        return Math.ceil(widest);
    }
    // A side strip drops the label, so the countdown is its only time cue.
    value: root.isVertical ? String(root.systemModel.breakRemaining) : ""

    StyledText {
        id: labelMeasurer
        visible: false
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
    }

    trailing: SettingsData.wellbeingBreakAllowSnooze || SettingsData.wellbeingBreakAllowSkip ? actions : null

    Component {
        id: actions

        Flow {
            spacing: root.isVertical ? 0 : Theme.spacingXS
            flow: root.isVertical ? Flow.TopToBottom : Flow.LeftToRight

            OsdIcon {
                visible: SettingsData.wellbeingBreakAllowSnooze
                width: root.isVertical ? Theme.buttonHeightXS : Theme.buttonHeightS
                interactive: true
                tonal: false
                iconName: "snooze"
                iconColor: root.variantForeground
                label: I18n.tr("Snooze", "break reminder action, delay the break by a few minutes")
                onClicked: root.systemModel.snoozeBreak()
            }

            OsdIcon {
                visible: SettingsData.wellbeingBreakAllowSkip
                width: root.isVertical ? Theme.buttonHeightXS : Theme.buttonHeightS
                interactive: true
                tonal: false
                iconName: "skip_next"
                iconColor: root.variantForeground
                label: I18n.tr("Skip")
                onClicked: root.systemModel.skipBreak()
            }
        }
    }
}
