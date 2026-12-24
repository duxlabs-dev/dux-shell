pragma ComponentBehavior: Bound

import QtQuick
import qs.Modules.DDash
import qs.Services

DashTabFace {
    id: root

    property var effectiveScreen: null

    activityId: "plugin"
    entryId: root.controller.pluginTabId
    tabComponent: PluginService.pluginDashComponents[DashRegistry.entry(entryId)?.pluginId] ?? null

    onTabChanged: inject(tab)

    // The dash host contract from PLUGINS/README.md
    function inject(target) {
        if (!target)
            return;
        const contract = {
            "entryId": root.entryId,
            "pluginId": DashRegistry.entry(root.entryId)?.pluginId ?? "",
            "pluginService": PluginService,
            "popoutService": PopoutService,
            "dashHost": dashHost,
            "transientSurfaceTracker": root.controller.transientSurfaces,
            "live": Qt.binding(() => root.live),
            "active": Qt.binding(() => root.live),
            "editMode": Qt.binding(() => root.editMode),
            "editSession": Qt.binding(() => root.editSession),
            "targetScreen": Qt.binding(() => root.effectiveScreen),
            "rowBudget": Qt.binding(() => root.controller.dashboardRowBudget)
        };
        for (const key in contract) {
            if (key in target)
                target[key] = contract[key];
        }
    }

    QtObject {
        id: dashHost

        readonly property bool dashVisible: root.live
        readonly property bool editMode: root.editMode

        function requestTab(id) {
            root.controller.requestDashTab(id);
        }

        function close() {
            root.controller.requestCollapse();
        }
    }

    Connections {
        target: root.tab
        ignoreUnknownSignals: true

        function onTabRequested(id) {
            root.controller.requestDashTab(id);
        }
    }

    Component.onDestruction: root.controller.setVisualsReady("plugin", false)
}
