import QtQuick
import qs.Common
import qs.Services

CcTimedModeTile {
    iconName: "local_cafe"
    title: SessionService.idleInhibited ? I18n.tr("Keeping Awake") : I18n.tr("Keep Awake")
    active: SessionService.idleInhibited || false
    untilMs: SessionData.idleInhibitedUntil

    onClicked: SessionService.toggleIdleInhibit(widgetData?.durationMinutes)
    onDurationSelected: minutes => SessionService.enableIdleInhibit(minutes)
}
