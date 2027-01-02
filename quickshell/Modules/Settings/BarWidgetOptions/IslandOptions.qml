import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets

Column {
    id: root

    property var page: null

    readonly property IslandSettingsStore widgetStore: IslandSettingsStore {
        barId: root.page?.barId ?? ""
    }

    width: parent?.width ?? 0
    spacing: Theme.spacingL

    IslandHomeCard {
        store: root.widgetStore
        hosted: true
        keyPrefix: "islandWidget"
        parentModal: root.page?.parentModal ?? null
    }

    IslandWidgetsCard {
        store: root.widgetStore
        hosted: true
        keyPrefix: "islandWidget"
    }

    IslandBehaviorCard {
        store: root.widgetStore
        hosted: true
        docked: true
        keyPrefix: "islandWidget"
    }

    IslandAppearanceCard {
        store: root.widgetStore
        hosted: true
        keyPrefix: "islandWidget"
    }

    IslandActivitiesCard {
        store: root.widgetStore
        keyPrefix: "islandWidget"
    }

    IslandNotificationsCard {
        store: root.widgetStore
        keyPrefix: "islandWidget"
    }

    IslandMotionCard {
        store: root.widgetStore
        keyPrefix: "islandWidget"
    }
}
