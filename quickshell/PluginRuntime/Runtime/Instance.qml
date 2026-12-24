pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// One place the shell shows something of a plugin's. What kind of place decides which of
// the plugin's components is loaded for it.
Scope {
    id: root

    required property string instanceId
    required property string kind
    required property string pluginId
    // False while the plugin has not started.
    property bool active: true
    property QtObject made: null

    readonly property var kinds: ({
            widget: "WidgetInstance.qml",
            desktop: "DesktopInstance.qml",
            dash: "DashInstance.qml",
            dashCard: "DashCardInstance.qml",
            settings: "SettingsInstance.qml"
        })

    function make() {
        const file = kinds[kind];
        if (!active || made || !file)
            return;
        const component = Qt.createComponent(Qt.resolvedUrl(file), Component.PreferSynchronous);
        made = component.status === Component.Ready ? component.createObject(root, {
            instanceId: instanceId,
            pluginId: pluginId
        }) : null;
        if (!made)
            Bridge.send("failed", {
                plugin: pluginId,
                surface: kind,
                error: component.errorString()
            });
    }

    onActiveChanged: make()
    Component.onCompleted: make()
}
