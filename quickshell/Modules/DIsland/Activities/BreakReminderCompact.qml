pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.OSD

DestinationCompact {
    id: root

    required property var systemModel

    activityId: root.systemModel.kind
    iconName: root.systemModel.iconName
    label: root.systemModel.title
    // A side strip drops the label, so the countdown is its only time cue.
    value: root.isVertical ? String(root.systemModel.breakRemaining) : ""

    trailing: Component {
        Flow {
            spacing: Theme.spacingXS
            flow: root.isVertical ? Flow.TopToBottom : Flow.LeftToRight

            OsdIcon {
                interactive: true
                tonal: false
                iconName: "snooze"
                iconColor: Theme.surfaceVariantText
                label: I18n.tr("Snooze", "break reminder action, delay the break by a few minutes")
                onClicked: root.systemModel.snoozeBreak()
            }

            OsdIcon {
                interactive: true
                tonal: false
                iconName: "skip_next"
                iconColor: Theme.surfaceVariantText
                label: I18n.tr("Skip")
                onClicked: root.systemModel.skipBreak()
            }
        }
    }
}
