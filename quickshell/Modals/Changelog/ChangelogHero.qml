import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets

ReleaseHero {
    id: root

    component RuntimeChip: StyledRect {
        id: chip

        property alias text: chipLabel.text
        property bool retired: false
        property color ink: Theme.onPrimary

        implicitWidth: chipLabel.implicitWidth + Theme.spacingL * 2
        implicitHeight: Theme.buttonHeightXS
        radius: Theme.fullRadius(width, height)
        color: retired ? "transparent" : Theme.primary
        border.width: retired ? Theme.outlineWidth : 0
        border.color: Theme.withAlpha(ink, 0.5)

        StyledText {
            id: chipLabel
            anchors.centerIn: parent
            font.family: Theme.monoFontFamily
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightBold
            font.strikeout: chip.retired
            color: chip.retired ? Theme.withAlpha(chip.ink, 0.7) : Theme.onPrimary
        }
    }

    Row {
        x: I18n.isRtl ? parent.width - width : 0
        spacing: Theme.spacingXS
        scale: Math.min(1, parent.width / Math.max(1, implicitWidth))
        transformOrigin: I18n.isRtl ? Item.Right : Item.Left
        LayoutMirroring.enabled: false

        RuntimeChip {
            anchors.verticalCenter: parent.verticalCenter
            text: "quickshell"
            retired: true
            ink: root.contentColor
        }

        DIcon {
            anchors.verticalCenter: parent.verticalCenter
            name: "arrow_forward"
            size: Theme.iconSize
            color: root.contentColor
        }

        RuntimeChip {
            anchors.verticalCenter: parent.verticalCenter
            text: "dux-qt-runtime"
        }
    }
}
