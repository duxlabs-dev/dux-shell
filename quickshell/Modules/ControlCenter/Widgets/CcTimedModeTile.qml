pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import "../../../Common/Format.js" as Format

CcTile {
    id: root

    required property real untilMs

    signal durationSelected(int minutes)

    subtitle: {
        if (!active)
            return "";
        if (untilMs <= 0)
            return I18n.tr("On");
        return I18n.tr("Until %1", "standalone tile status, %1 is a clock time").arg(Format.formatUntil(untilMs, SettingsData.use24HourClock));
    }
    showExpand: true

    expandedContent: Component {
        CcDurationActions {
            onSelected: minutes => root.durationSelected(minutes)
        }
    }
}
