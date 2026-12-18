import QtQuick
import qs.Common
import qs.DCommon.Widgets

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
    property bool multiline: false
    property bool shown: false
    property Component customContent: null

    readonly property var surface: IdleSurfaces.surfaceFor("tooltip", targetScreen?.name ?? "")
    readonly property bool attached: shown && !!surface
    readonly property Item hostItem: attached ? surface.hostItem : null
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

    // A host maps its window from childrenChanged, which Qt emits before the item leaves its old window.
    onHostItemChanged: {
        body.parent = null;
        body.parent = hostItem ?? root;
    }

    Rectangle {
        id: body

        readonly property var host: root
        visible: root.attached
        width: root.tooltipWidth
        height: root.tooltipHeight
        x: {
            const screenWidth = root.targetScreen?.width ?? 0;
            if (root.alignLeft)
                return Math.round(Math.max(Theme.spacingS, Math.min(screenWidth - width - Theme.spacingS, root.targetX)));
            if (root.alignRight)
                return Math.round(Math.max(Theme.spacingS, Math.min(screenWidth - width - Theme.spacingS, root.targetX - width)));
            return Math.round(Math.max(Theme.spacingS, Math.min(screenWidth - width - Theme.spacingS, root.targetX - width / 2)));
        }
        y: {
            const screenHeight = root.targetScreen?.height ?? 0;
            if (root.alignLeft || root.alignRight)
                return Math.round(Math.max(Theme.spacingS, Math.min(screenHeight - height - Theme.spacingS, root.targetY - height / 2)));
            return Math.round(Math.max(Theme.spacingS, Math.min(screenHeight - height - Theme.spacingS, root.targetY)));
        }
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
            wrapMode: root.multiline ? Text.Wrap : Text.NoWrap
            maximumLineCount: root.multiline ? undefined : 1
            elide: root.multiline ? Text.ElideNone : Text.ElideRight
            width: Math.min(implicitWidth, Theme.tooltipMaxWidth)
        }
    }
}
