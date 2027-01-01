import QtQuick
import qs.Common

// The `page` of the shared widget option rows, backed by the island's own options.
QtObject {
    id: root

    property string barId: ""
    property string widgetType: ""

    readonly property var options: SettingsData.islandWidgetOptions(SettingsData.getBarConfig(root.barId), root.widgetType)

    function value(key) {
        return SettingsData.widgetOption(root.widgetType, root.options, key);
    }

    function set(key, newValue) {
        SettingsData.setIslandWidgetOptions(root.barId, root.widgetType, {
            [key]: newValue
        });
    }

    function isDefault(keys) {
        const defaults = SettingsData.widgetDefaults(root.widgetType);
        return keys.every(key => JSON.stringify(root.value(key)) === JSON.stringify(defaults[key]));
    }

    function resetToDefault(keys) {
        const defaults = SettingsData.widgetDefaults(root.widgetType);
        const patch = {};
        for (const key of keys)
            patch[key] = defaults[key];
        SettingsData.setIslandWidgetOptions(root.barId, root.widgetType, patch);
    }
}
