import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.ControlCenter.Details

DPopout {
    id: root

    layerNamespace: "dms:vpn"

    property bool wasVisible: false
    property var triggerScreen: null

    popupWidth: 380
    popupHeight: Math.min((screen ? screen.height : Screen.height) - 100, contentLoader.item ? contentLoader.item.implicitHeight : 320)
    triggerWidth: 70
    screen: triggerScreen
    shouldBeVisible: false
    contentHandlesKeys: true

    function focusInitial() {
        contentLoader.item?.forceActiveFocus();
    }

    onShouldBeVisibleChanged: {
        if (shouldBeVisible && !wasVisible) {
            DMSNetworkService.getState();
        }
        wasVisible = shouldBeVisible;
    }

    onBackgroundClicked: close()

    readonly property bool credentialsPromptOpen: NetworkService.credentialsRequested

    onCredentialsPromptOpenChanged: {
        if (credentialsPromptOpen && shouldBeVisible)
            close();
    }

    content: Component {
        Rectangle {
            id: content

            implicitHeight: contentColumn.implicitHeight + PopoutMetrics.contentPadding * 2
            color: "transparent"
            focus: true

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Escape) {
                    root.close();
                    event.accepted = true;
                }
            }

            ColumnLayout {
                id: contentColumn

                anchors.fill: parent
                anchors.margins: PopoutMetrics.contentPadding
                spacing: PopoutMetrics.contentGap

                Item {
                    id: actionsSlot
                    Layout.alignment: Qt.AlignRight
                    implicitWidth: childrenRect.width
                    implicitHeight: childrenRect.height
                }

                VpnDetailContent {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    parentPopout: root

                    Component.onCompleted: headerActions.parent = actionsSlot
                }
            }
        }
    }
}
