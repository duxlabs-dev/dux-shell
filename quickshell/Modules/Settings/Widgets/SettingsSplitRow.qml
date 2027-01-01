import QtQuick
import qs.Common
import qs.DCommon.Widgets

SettingsRow {
    id: root

    property bool checked: false
    property bool navigable: true
    property bool switchEnabled: true
    property alias checkedIcon: toggle.checkedIcon
    property alias uncheckedIcon: toggle.uncheckedIcon

    signal navigated(bool keyboard)
    signal toggled(bool checked)

    clickable: navigable || switchEnabled
    // The row stays at rest while the switch is the target, so the two read as separate actions
    nestedControlActive: navigable && (toggleHover.hovered || (focusWithin && !visualFocus))
    onClicked: keyboard => {
        if (navigable) {
            navigated(keyboard);
            return;
        }
        toggled(!checked);
    }

    DIcon {
        name: "chevron_right"
        size: Theme.iconSize
        color: Theme.surfaceVariantText
        rotation: I18n.isRtl ? 180 : 0
        visible: root.navigable
        anchors.verticalCenter: parent.verticalCenter
    }

    SettingsDivider {
        vertical: true
        visible: root.navigable
    }

    Item {
        width: Theme.spacingS
        height: parent.height
        visible: root.navigable
    }

    DToggle {
        id: toggle
        hideText: true
        text: root.title
        checked: root.checked
        enabled: root.enabled && root.switchEnabled
        onToggled: value => root.toggled(value)

        HoverHandler {
            id: toggleHover
        }
    }
}
