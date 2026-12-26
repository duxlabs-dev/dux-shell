import QtQuick
import qs.Common
import qs.DCommon.Widgets

SettingsDialogHost {
    id: root

    property string title: I18n.tr("Position")
    property string supportingText: ""
    property int selected: SettingsData.Position.BottomCenter
    property bool resettable: false

    signal picked(int position)
    signal resetRequested

    function show() {
        open();
    }

    sourceComponent: DDialog {
        id: dialog

        embedded: nativeWindow
        opened: nativeWindow
        maximumWidth: SettingsMetrics.positionPickerMaxWidth + padding * 2
        surfaceColor: Theme.hostSurface
        title: root.title
        supportingText: root.supportingText
        acceptEnabled: false
        onRejected: root.hide()
        onOpenedChanged: {
            if (opened)
                forceActiveFocus();
        }

        actions: [
            DButton {
                text: I18n.tr("Reset")
                variant: "text"
                visible: root.resettable
                onClicked: {
                    root.resetRequested();
                    root.hide();
                }
            },
            DButton {
                text: I18n.tr("Cancel")
                variant: "text"
                onClicked: dialog.rejected()
            }
        ]

        SettingsScreenPositionPicker {
            selected: root.selected
            onPicked: position => {
                root.picked(position);
                root.hide();
            }
        }
    }
}
