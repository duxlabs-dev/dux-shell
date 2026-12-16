import QtQuick
import QtQuick.Window
import qs.Common
import qs.Modules.Settings
import qs.Modules.Settings.Widgets
import qs.DCommon.Widgets
import qs.Widgets

DFloatingWindow {
    id: root

    signal ruleSubmitted

    objectName: "windowRuleModal"
    title: editor.title
    minimumSize: fittedMinimumSize(SettingsMetrics.formDialogWidth + Theme.spacingL * 2, Math.round(Theme.fontSizeMedium * 52))
    maximumSize: minimumSize
    implicitWidth: minimumSize.width
    implicitHeight: minimumSize.height
    visible: false

    onClosed: hide()

    function show(window) {
        visible = true;
        editor.show(window);
    }

    function showEdit(rule) {
        visible = true;
        editor.showEdit(rule);
    }

    function showCopy(rule) {
        visible = true;
        editor.showCopy(rule);
    }

    function hide() {
        editor.opened = false;
        visible = false;
    }

    WindowRuleEditorDialog {
        id: editor
        anchors.fill: parent
        windowControls: ruleWindowControls
        onRejected: root.hide()
        onRuleSubmitted: {
            root.ruleSubmitted();
            root.hide();
        }
    }

    FloatingWindowControls {
        id: ruleWindowControls
        targetWindow: root
    }
}
