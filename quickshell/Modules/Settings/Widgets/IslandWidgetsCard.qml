pragma ComponentBehavior: Bound

import QtQuick
import qs.Common

// Options of the widgets the island draws itself; `store` is an IslandSettingsStore
Column {
    id: root

    required property var store
    property string keyPrefix: "island"
    property bool hosted: false

    readonly property string listTitle: I18n.tr("Island widgets", "bar widget settings: widgets in the collapsed island")
    readonly property bool workspacesOn: SettingsData.islandHomeGroupEnabled(root.store.config, "workspaces")
    readonly property bool trayOn: SettingsData.islandHomeGroupEnabled(root.store.config, "tray")
    readonly property string workspacesBlocked: workspacesOn ? "" : SettingsReason.requires(SettingsReason.path(root.listTitle, BarWidgetCatalog.islandGroup("workspaces").text))
    readonly property string trayBlocked: trayOn ? "" : SettingsReason.requires(SettingsReason.path(root.listTitle, BarWidgetCatalog.islandGroup("tray").text))
    // Scrolling the bar follows these options too, except on a free island without satellites
    readonly property var scrollActions: {
        const config = root.store.config;
        if (!(config?.scrollEnabled ?? true) || (SettingsData.islandFreePlacement(config) && !SettingsData.barDrawsSection(config, "left")))
            return [];
        return [config?.scrollXBehavior ?? "focusWindow", config?.scrollYBehavior ?? "workspace"];
    }

    readonly property IslandWidgetOptionsStore workspaceStore: IslandWidgetOptionsStore {
        barId: root.store.barId
        widgetType: "workspaceSwitcher"
    }
    readonly property IslandWidgetOptionsStore trayStore: IslandWidgetOptionsStore {
        barId: root.store.barId
        widgetType: "systemTray"
    }

    width: parent?.width ?? 0
    spacing: SettingsMetrics.cardGap

    SettingsCard {
        iconName: "view_module"
        title: I18n.tr("Workspace switcher")
        settingKey: root.keyPrefix + "Workspaces"
        tags: ["island", "workspaces", "occupied", "gaps", "scratchpads", "minimum", "padding", "follow", "focus", "reverse", "scroll", "tags"]
        collapsible: true
        expanded: false
        visible: !root.hosted || root.workspacesOn

        WorkspaceListRows {
            page: root.workspaceStore
            blockedReason: root.workspacesBlocked
        }

        WorkspaceMinimumRow {
            page: root.workspaceStore
            blockedReason: root.workspacesBlocked
        }

        WorkspaceSwitchRows {
            page: root.workspaceStore
            blockedReason: root.workspacesBlocked
            scrollBlockedReason: root.scrollActions.includes("workspace") ? "" : root.workspacesBlocked
            reverseBlockedReason: root.scrollActions.includes("focusWindow") ? "" : scrollBlockedReason
        }
    }

    SettingsCard {
        iconName: "density_medium"
        title: I18n.tr("System tray")
        settingKey: root.keyPrefix + "Tray"
        tags: ["island", "tray", "icons", "overflow", "max", "visible"]
        collapsible: true
        expanded: false
        visible: !root.hosted || root.trayOn

        TrayOverflowRows {
            page: root.trayStore
            blockedReason: root.trayBlocked
        }
    }
}
