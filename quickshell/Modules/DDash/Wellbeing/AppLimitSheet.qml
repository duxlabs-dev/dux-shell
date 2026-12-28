import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets
import qs.Modules.ControlCenter.Widgets
import qs.Modules.DDash
import qs.Widgets

CcSheetDialog {
    id: root

    property string appId: ""
    readonly property int minutes: WellbeingService.appLimitMinutes(appId)

    function presentFor(id) {
        appId = id;
        present();
    }

    panelWidth: DashMetrics.optionSheetWidth
    iconComponent: Component {
        AppIcon {
            appId: root.appId
            iconSize: Theme.iconSizeLarge
        }
    }
    title: WellbeingService.appName(appId)
    showScrollBar: false

    SettingsGroup {
        width: parent.width
        slotColor: Theme.chipSurface

        SettingsRow {
            title: I18n.tr("Daily limit", "screen time limit per day, total or for one app")

            DurationSteppers {
                anchors.verticalCenter: parent.verticalCenter
                minutes: root.minutes
                onCommitted: next => WellbeingService.setAppLimit(root.appId, next)
            }
        }
    }
}
