import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Plugins
import qs.DCommon.Widgets

// Runs in the plugin's sandbox. The imports are the sandbox's own: Theme carries the shell's
// tokens, PluginHost is the way out, and everything PluginHost does is a grant in plugin.json.
PluginComponent {
    id: root

    property string uptime: ""
    property int refreshes: 0

    pillIcon: "shield"
    pillText: pluginData.label ?? "up"
    horizontalBarPill: pluginData.drawPill ? drawnPill : null
    popoutWidth: 320

    function refresh() {
        PluginHost.exec("uptime", {}, (result, error) => {
            root.refreshes++;
            root.uptime = error ? error : result.stdout.trim();
        });
    }

    Component.onCompleted: refresh()

    Component {
        id: drawnPill

        Row {
            spacing: Theme.spacingXXS

            Repeater {
                model: root.pluginData.bars ?? 6

                Rectangle {
                    required property int index
                    width: 3
                    height: 4 + ((index * 7 + root.refreshes * 3) % 12)
                    radius: 1.5
                    anchors.verticalCenter: parent.verticalCenter
                    color: index % 2 ? Theme.primary : Theme.widgetTextColor
                }
            }
        }
    }

    popoutContent: Component {
        PopoutComponent {
            id: popout

            headerText: "Sandboxed Example"
            detailsText: root.uptime || "…"

            Row {
                x: Theme.spacingS
                spacing: Theme.spacingS
                bottomPadding: Theme.spacingS

                DButton {
                    text: "Refresh"
                    iconName: "refresh"
                    onClicked: root.refresh()
                }

                DButton {
                    text: "Copy"
                    iconName: "content_copy"
                    variant: "tonal"
                    onClicked: PluginHost.copy(root.uptime, (result, error) => {
                        ToastService.showInfo(error ? "Copy refused: " + error : "Copied");
                        if (!error)
                            popout.closePopout();
                    })
                }
            }
        }
    }
}
