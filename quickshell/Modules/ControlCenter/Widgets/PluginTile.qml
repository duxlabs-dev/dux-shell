import QtQuick
import qs.Common
import qs.Services

CcTile {
    id: root

    readonly property string widgetId: widgetData.id || ""
    readonly property bool isBuiltin: widgetId.startsWith("builtin_")
    readonly property string pluginId: isBuiltin ? "" : widgetId.replace("plugin_", "")
    readonly property var instance: isBuiltin ? (host?.model?.builtinInstances[widgetId] ?? null) : pluginHost.instance
    readonly property var pluginMeta: isBuiltin ? null : (PluginService.availablePlugins[pluginId] ?? null)
    readonly property bool hasDetail: (instance?.ccDetailContent ?? null) !== null

    iconName: instance?.ccWidgetIcon || widgetDef?.icon || pluginMeta?.icon || "extension"
    title: instance?.ccWidgetPrimaryText || widgetDef?.text || pluginMeta?.name || pluginId || I18n.tr("Plugin")
    subtitle: instance?.ccWidgetSecondaryText || (!available && !isBuiltin ? (pluginMeta ? I18n.tr("Disabled") : I18n.tr("Not installed")) : "")
    // Primary text can be generic ("Display"); the registered name always identifies the plugin.
    denseTitle: widgetDef?.text || pluginMeta?.name || pluginId || ""
    active: instance?.ccWidgetIsActive ?? false
    toggle: available && (instance?.ccWidgetIsToggle ?? true)
    showExpand: hasDetail
    opensPage: (!toggle || compact) && hasDetail
    expandedContent: instance?.ccExpandedContent ?? null
    expandedMinimumHeight: instance?.ccExpandedMinimumHeight ?? Theme.listItemHeight
    available: instance !== null
    enabled: available || !isBuiltin

    onClicked: {
        if (!available) {
            if (isBuiltin)
                return;
            PopoutService.closeControlCenter();
            PopoutService.openSettingsWithTab(pluginMeta ? (SettingsTabs.pluginPrefix + pluginId) : "plugins");
            return;
        }
        if ((compact || !toggle) && hasDetail) {
            expandClicked();
            return;
        }
        instance?.ccWidgetToggled();
    }

    onExpandClicked: instance?.ccWidgetExpanded()

    PluginInstanceHost {
        id: pluginHost
        pluginId: root.pluginId
    }
}
