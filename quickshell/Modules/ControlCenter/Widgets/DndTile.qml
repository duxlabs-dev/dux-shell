import QtQuick
import qs.Common

CcTimedModeTile {
    iconName: "do_not_disturb_on"
    title: I18n.tr("Do not disturb")
    active: SessionData.doNotDisturb
    untilMs: SessionData.doNotDisturbUntil

    onClicked: SessionData.setDoNotDisturb(!SessionData.doNotDisturb, widgetData?.durationMinutes ?? 0)
    onDurationSelected: minutes => SessionData.setDoNotDisturb(true, minutes)
}
