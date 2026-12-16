import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Notifications
import qs.Widgets

Item {
    id: root

    property bool showHints: false
    property bool historyTab: false
    readonly property real targetHeight: showHints ? card.height + Theme.spacingM : 0

    signal closeRequested

    implicitHeight: heightMotion.value
    visible: implicitHeight > 0
    clip: true

    onTargetHeightChanged: heightMotion.retarget(targetHeight)

    NotificationHeightMotion {
        id: heightMotion
    }

    Rectangle {
        id: card

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: Theme.spacingM
        height: Math.max(hintsLoader.height, closeButton.height) + Theme.spacingM * 2
        radius: NotificationMetrics.menuRadius
        color: Theme.foregroundColor(Theme.cardSurface, Theme.isFloatingWindow(root))
        border.color: Theme.primary
        border.width: Theme.outlineWidthFocused

        Loader {
            id: hintsLoader

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.right: closeButton.left
            anchors.margins: Theme.spacingM
            active: root.showHints || root.visible

            sourceComponent: DKeyHints {
                hints: {
                    const listHints = root.historyTab ? [] : [
                        {
                            keys: ["Space"],
                            label: I18n.tr("Expand")
                        },
                        {
                            keys: ["Return"],
                            label: I18n.tr("Open")
                        },
                        {
                            keys: ["E"],
                            label: I18n.tr("Text")
                        },
                        {
                            keys: ["1-9"],
                            label: I18n.tr("Actions")
                        }
                    ];
                    return [
                        {
                            keys: ["Up", "Down"],
                            label: I18n.tr("Navigate", "verb, keyboard shortcut hint for arrow keys")
                        }
                    ].concat(listHints, [
                        {
                            keys: ["Delete"],
                            label: I18n.tr("Clear")
                        },
                        {
                            keys: ["Shift+Delete"],
                            label: I18n.tr("Clear All")
                        },
                        {
                            keys: ["F10", "?"],
                            label: I18n.tr("Help")
                        },
                        {
                            keys: ["Escape"],
                            label: I18n.tr("Close")
                        }
                    ]);
                }
            }
        }

        DIconButton {
            id: closeButton

            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Theme.spacingS
            iconName: "close"
            Accessible.name: I18n.tr("Close")
            onClicked: root.closeRequested()
        }
    }
}
