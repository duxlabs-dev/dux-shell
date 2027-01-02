import QtQuick
import qs.Common
import qs.Services

SettingsToggleSliderRow {
    id: root

    required property var page
    property string blockedReason: ""

    resetStore: root.page
    valueKeys: ["workspacePaddingCount"]
    text: I18n.tr("Minimum workspaces", "workspace switcher slider label")
    sliderText: I18n.tr("Amount")
    description: CompositorService.supportsPersistentWorkspaces ? I18n.tr("Workspaces up to the count are always shown and can be opened", "workspace switcher minimum workspaces description on compositors with persistent workspaces") : I18n.tr("Empty placeholders fill the switcher up to the count", "workspace switcher minimum workspaces description")
    checked: root.page.value("showWorkspacePadding")
    unit: ""
    value: root.page.value("workspacePaddingCount")
    minimum: 2
    maximum: 10
    disabledReason: root.blockedReason || (CompositorService.isMango && root.page.value("dwlShowAllTags") ? SettingsReason.disabledBy(I18n.tr("Show all tags")) : "")
    onToggled: checked => root.page.set("showWorkspacePadding", checked)
    onSliderValueChanged: newValue => root.page.set("workspacePaddingCount", newValue)
}
