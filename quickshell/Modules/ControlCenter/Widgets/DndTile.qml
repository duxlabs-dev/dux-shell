import QtQuick
import qs.Common

CcTimedModeTile {
    id: root

    iconName: "do_not_disturb_on"
    title: I18n.tr("Do not disturb")
    active: SessionData.doNotDisturb
    untilMs: SessionData.doNotDisturbUntil

    onClicked: {
        SessionData.setDoNotDisturb(!SessionData.doNotDisturb, widgetData?.durationMinutes ?? 0);
        if (SessionData.doNotDisturb && !Theme.reduceMotion)
            halfTurn.restart();
    }
    onDurationSelected: minutes => SessionData.setDoNotDisturb(true, minutes)

    NumberAnimation {
        id: halfTurn

        target: root
        property: "iconRotation"
        from: -180
        to: 0
        duration: Theme.longDuration
        easing.type: Easing.InOutCubic
    }
}
