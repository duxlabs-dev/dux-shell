import QtQuick
import qs.Common
import qs.Modules.DBar
import qs.Modules.Notifications
import qs.Modules.Plugins
import qs.Services
import qs.DCommon.Widgets

BasePill {
    id: root

    property var widgetData: null
    property bool hasUnread: false
    property bool isActive: false
    property bool editingBar: false

    readonly property bool hideWhenEmpty: SettingsData.widgetOption("notificationButton", widgetData, "hideWhenEmpty")
    readonly property bool surfaceHidden: !editingBar && hideWhenEmpty && widgetData?.enabled !== false && NotificationService.notifications.length === 0

    content: Component {
        Item {
            implicitWidth: notifIcon.width
            implicitHeight: root.contentThickness

            DIcon {
                id: notifIcon
                anchors.centerIn: parent
                name: SessionData.doNotDisturb ? "notifications_off" : "notifications"
                size: Theme.barIconSize(root.barThickness, -Theme.spacingXS, root.barConfig?.maximizeWidgetIcons, root.barConfig?.iconScale)
                color: SessionData.doNotDisturb || root.isActive ? root.defaultActiveIconColor : root.defaultIconColor
            }

            Rectangle {
                width: NotificationMetrics.unreadDotSize
                height: width
                radius: width / 2
                color: root.defaultErrorColor
                anchors.right: notifIcon.right
                anchors.top: notifIcon.top
                visible: root.hasUnread
            }
        }
    }

    BarPillMouseArea {
        pill: root
        acceptedButtons: Qt.MiddleButton
        onPressed: mouse => {
            SessionData.setDoNotDisturb(!SessionData.doNotDisturb);
        }
    }
}
