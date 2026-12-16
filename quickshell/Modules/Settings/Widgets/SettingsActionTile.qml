import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import qs.Widgets

// Icon-over-label action tile shared by the built-in wallpaper strip and the hub's pinned Creator tile.
Rectangle {
    id: action

    property string iconName: ""
    property string text: ""
    property real labelSize: Theme.fontSizeSmall
    property real iconSize: Theme.iconSize
    property color iconColor: Theme.primary
    signal activated

    color: SettingsMetrics.controlColor
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: text
    Accessible.onPressAction: activated()
    Keys.onSpacePressed: activated()
    Keys.onReturnPressed: activated()
    Keys.onEnterPressed: activated()

    Column {
        anchors.centerIn: parent
        width: parent.width - Theme.spacingS * 2
        spacing: Theme.spacingXS

        DIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            name: action.iconName
            size: action.iconSize
            color: action.iconColor
        }

        StyledText {
            width: parent.width
            text: action.text
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: Theme.surfaceText
            font.pixelSize: action.labelSize
            font.weight: Theme.fontWeightMedium
        }
    }

    FocusRing {
        id: actionRing
    }

    StateLayer {
        anchors.fill: parent
        cornerRadius: action.radius
        stateColor: Theme.primary
        focused: actionRing.visible
        onClicked: {
            actionRing.pointerFocused = true;
            action.forceActiveFocus(Qt.MouseFocusReason);
            action.activated();
        }
    }
}
