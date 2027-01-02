import QtQuick
import qs.Common
import qs.Services

Column {
    id: root

    required property var page
    property string blockedReason: ""
    // Scrolling the bar reads these too, so they can stay usable while the rest is blocked
    property string scrollBlockedReason: ""
    // Reversing also applies to scrolling through windows
    property string reverseBlockedReason: scrollBlockedReason
    // Rows inside a column miss the card's search highlight unless they take it from the group
    readonly property var group: parent?.parent
    readonly property bool lit: group?.highlighted ?? false

    width: parent?.width ?? 0
    spacing: SettingsMetrics.groupGap

    SettingsToggleRow {
        highlighted: root.lit
        text: I18n.tr("Follow display focus")
        description: I18n.tr("Lists workspaces from whichever display has focus", "workspace switcher follow display focus toggle description")
        visible: CompositorService.supportsWorkspaceFollowFocus
        disabledReason: root.scrollBlockedReason
        checked: root.page.value("workspaceFollowFocus")
        onToggled: checked => root.page.set("workspaceFollowFocus", checked)
    }

    SettingsToggleRow {
        highlighted: root.lit
        text: I18n.tr("Move workspace to this display")
        description: I18n.tr("Clicking a workspace from another display moves it to the display of the bar you clicked", "workspace switcher move to this display toggle description")
        visible: CompositorService.isHyprland && root.page.value("workspaceFollowFocus")
        disabledReason: root.blockedReason
        checked: root.page.value("workspaceMoveToOutput")
        onToggled: checked => root.page.set("workspaceMoveToOutput", checked)
    }

    SettingsToggleRow {
        highlighted: root.lit
        text: I18n.tr("Reverse scroll direction")
        disabledReason: root.reverseBlockedReason
        checked: root.page.value("reverseScrolling")
        onToggled: checked => root.page.set("reverseScrolling", checked)
    }

    SettingsToggleRow {
        highlighted: root.lit
        text: I18n.tr("Show all tags")
        visible: CompositorService.isMango
        disabledReason: root.scrollBlockedReason
        checked: root.page.value("dwlShowAllTags")
        onToggled: checked => root.page.set("dwlShowAllTags", checked)
    }
}
