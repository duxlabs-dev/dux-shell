import QtQuick
import qs.Common
import qs.DCommon.Widgets

// The shell's DTooltip as a plugin has it outside of the shell: drawn inside the window it
// belongs to. One without room for it, like a bar pill's, shows none.
Item {
    id: root

    property string text: ""
    property real targetX: 0
    property real targetY: 0
    property var screen: null
    property var targetScreen: screen
    property bool alignLeft: false
    property bool alignRight: false
    property bool persistent: false
    property bool shown: false
    property Component customContent: null
    readonly property Item hostItem: root.Window.window?.contentItem ?? null
    readonly property bool attached: shown && hostItem !== null && hostItem.height >= tooltipHeight * 2
    readonly property real tooltipWidth: Math.min(Theme.tooltipMaxWidth, customLoader.item ? customLoader.item.implicitWidth : textContent.implicitWidth) + Theme.spacingM * 2
    readonly property real tooltipHeight: (customLoader.item ? customLoader.item.implicitHeight : textContent.implicitHeight) + Theme.spacingS * 2

    function show(text, x, y, screen, leftAlign, rightAlign) {
        root.text = text;
        targetScreen = screen ?? null;
        targetX = x;
        targetY = y;
        alignLeft = leftAlign ?? false;
        alignRight = rightAlign ?? false;
        shown = true;
    }

    function hide() {
        shown = false;
    }

    function within(at, size, room) {
        return Math.round(Math.max(Theme.spacingS, Math.min(room - size - Theme.spacingS, at)));
    }

    Rectangle {
        parent: root.hostItem ?? root
        visible: root.attached
        z: 1000
        width: root.tooltipWidth
        height: root.tooltipHeight
        x: root.within(root.alignLeft ? root.targetX : root.alignRight ? root.targetX - width : root.targetX - width / 2, width, root.hostItem?.width ?? 0)
        y: root.within(root.alignLeft || root.alignRight ? root.targetY - height / 2 : root.targetY, height, root.hostItem?.height ?? 0)
        clip: true
        color: Theme.tooltipSurface
        radius: Theme.cornerRadiusXS

        Loader {
            id: customLoader

            anchors.centerIn: parent
            width: Math.min(Theme.tooltipMaxWidth, item?.implicitWidth ?? 0)
            active: root.customContent !== null
            visible: active
            sourceComponent: root.customContent
        }

        StyledText {
            id: textContent

            anchors.centerIn: parent
            visible: !customLoader.active
            text: root.text
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.tooltipText
            wrapMode: Text.NoWrap
            maximumLineCount: 1
            elide: Text.ElideRight
            width: Math.min(implicitWidth, Theme.tooltipMaxWidth)
        }
    }
}
