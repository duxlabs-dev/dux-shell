import QtQuick
import qs.Common
import "../../../Common/settings/DockConfig.js" as DockConfig
import "../../DBar/OverflowLayout.js" as OverflowLayout

// One widget of a bar or dock with its options. It is the one selected in the settings unless a place is set.
QtObject {
    id: root

    property string dockId: SettingsUiState.selectedDockId
    property string barId: SettingsUiState.selectedBarId
    property string section: SettingsUiState.selectedWidgetSection
    property int index: SettingsUiState.selectedWidgetIndex

    readonly property bool dockHosted: dockId !== ""
    readonly property var entry: {
        if (dockHosted)
            return SettingsData.getDockConfig(dockId)?.widgets.find(item => item.id === SettingsUiState.selectedDockWidgetId) ?? null;
        SettingsData.barConfigs;
        const config = SettingsData.getBarConfig(barId);
        const raw = SettingsData.barSectionWidgets(config, section)[index];
        if (raw === undefined)
            return null;
        return typeof raw === "string" ? ({
                "id": raw,
                "enabled": true
            }) : raw;
    }
    readonly property string widgetType: entry?.widgetId ?? entry?.id ?? ""
    readonly property bool sectionAutoOverflow: SettingsData.getBarConfig(barId)?.[section + "OverflowMode"] !== "bar"
    readonly property bool hasPill: !dockHosted && !["spacer", "separator", "island"].includes(widgetType)
    // Widgets inside the island never overflow and draw no pill unless asked.
    readonly property bool islandHosted: section === "island"
    readonly property bool barBackground: !islandHosted && !(SettingsData.barConfigs.find(config => config.id === barId)?.noBackground ?? false)
    readonly property bool pillShown: !dockHosted && (entry?.background ?? barBackground)
    readonly property bool vertical: {
        SettingsData.barConfigs;
        const host = dockHosted ? SettingsData.getDockConfig(dockId) : SettingsData.getBarConfig(barId);
        return host?.position === SettingsData.Position.Left || host?.position === SettingsData.Position.Right;
    }
    readonly property var store: ({
            "get": key => root.value(key),
            "set": (key, value) => root.set(key, value),
            "isDefault": keys => root.isDefault(keys),
            "resetToDefault": keys => root.resetToDefault(keys)
        })

    // Options the dock surface itself reads live on the dock configuration; a bar keeps per-instance
    // copies under bar-prefixed keys. One options page, two homes.
    readonly property var _barAppKeys: ({
            "maxVisibleApps": "barMaxVisibleApps",
            "maxVisibleRunningApps": "barMaxVisibleRunningApps",
            "showOverflowBadge": "barShowOverflowBadge"
        })

    readonly property var appStore: ({
            "get": key => {
                if (!root.dockHosted)
                    return root.value(root._barAppKeys[key] ?? key);
                const config = SettingsData.getDockConfig(root.dockId);
                return config ? config[key] : DockConfig.create("", "")[key];
            },
            "set": (key, value) => {
                if (!root.dockHosted) {
                    root.set(root._barAppKeys[key] ?? key, value);
                    return;
                }
                SettingsData.updateDockConfig(root.dockId, {
                    [key]: value
                });
            },
            "isDefault": keys => keys.every(key => JSON.stringify(root.appStore.get(key)) === JSON.stringify(root.appDefault(key))),
            "resetToDefault": keys => keys.forEach(key => root.appStore.set(key, root.appDefault(key)))
        })

    function appDefault(key) {
        if (dockHosted)
            return DockConfig.create("", "")[key];
        return defaultOption(_barAppKeys[key] ?? key);
    }

    readonly property var _dockAppsDefaults: ({
            "appsDockHideIndicators": false
        })

    function defaultOption(key) {
        if (!dockHosted && key === "overflowMode")
            return "section";
        if (!dockHosted && key === "overflowPriority")
            return 0;
        if (dockHosted && widgetType === "appsDock" && key in _dockAppsDefaults)
            return _dockAppsDefaults[key];
        return SettingsData.widgetDefaults(widgetType)[key];
    }

    function value(key) {
        if (!dockHosted && key === "overflowMode")
            return entry?.overflowMode ?? "section";
        if (!dockHosted && key === "overflowPriority")
            return OverflowLayout.priority(entry);
        if (dockHosted && widgetType === "appsDock" && key in _dockAppsDefaults)
            return entry?.[key] ?? _dockAppsDefaults[key];
        return SettingsData.widgetOption(widgetType, entry, key);
    }

    function set(key, newValue) {
        setMany({
            [key]: newValue
        });
    }

    function setMany(updates) {
        if (dockHosted)
            SettingsData.updateDockWidget(dockId, SettingsUiState.selectedDockWidgetId, updates);
        else
            SettingsData.updateBarWidget(barId, section, index, updates);
    }

    function isDefault(keys) {
        return keys.every(key => defaultOption(key) === undefined || JSON.stringify(value(key)) === JSON.stringify(defaultOption(key)));
    }

    function resetToDefault(keys) {
        for (const key of keys) {
            const fallback = defaultOption(key);
            if (fallback !== undefined)
                set(key, fallback);
        }
    }
}
