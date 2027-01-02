import QtQuick
import qs.Common
import qs.Services

Column {
    id: root

    required property var page
    property string blockedReason: ""
    // Mango tags have no occupied filter
    readonly property bool hasOccupancy: !CompositorService.isMango
    // Rows inside a column miss the card's search highlight unless they take it from the group
    readonly property var group: parent?.parent
    readonly property bool lit: group?.highlighted ?? false

    width: parent?.width ?? 0
    spacing: SettingsMetrics.groupGap

    SettingsToggleRow {
        highlighted: root.lit
        text: I18n.tr("Show occupied only")
        visible: CompositorService.supportsWorkspaces && root.hasOccupancy
        disabledReason: root.blockedReason
        checked: root.page.value("showOccupiedWorkspacesOnly")
        onToggled: checked => root.page.set("showOccupiedWorkspacesOnly", checked)
    }

    SettingsToggleRow {
        highlighted: root.lit
        text: I18n.tr("Fill gaps", "workspace switcher toggle, hyprland: also show the unused workspace numbers between used ones")
        description: I18n.tr("With windows on 1 and 4, also shows 2 and 3", "workspace switcher fill gaps toggle description")
        visible: CompositorService.isHyprland
        disabledReason: root.blockedReason || (root.page.value("showOccupiedWorkspacesOnly") ? SettingsReason.disabledBy(I18n.tr("Show occupied only")) : "")
        checked: root.page.value("showEmptyWorkspaces")
        onToggled: checked => root.page.set("showEmptyWorkspaces", checked)
    }

    SettingsToggleRow {
        highlighted: root.lit
        text: I18n.tr("Show scratchpads", "workspace switcher toggle, special workspaces as entries")
        description: I18n.tr("Special workspaces appear last; click to show or hide", "workspace switcher show scratchpads toggle description")
        visible: CompositorService.isHyprland || CompositorService.isNiri
        disabledReason: root.blockedReason
        checked: root.page.value("showSpecialWorkspaces")
        onToggled: checked => root.page.set("showSpecialWorkspaces", checked)
    }
}
