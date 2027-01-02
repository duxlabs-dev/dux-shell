import QtQuick
import qs.Common
import qs.DCommon.Widgets

ConnectionSyncedRow {
    id: root

    property var browser: null
    property string target: ""

    actions: DActionButton {
        iconName: "folder_open"
        Accessible.name: root.labelText + ": " + I18n.tr("Select File")
        onClicked: root.browser.open(root.target)
    }
}
