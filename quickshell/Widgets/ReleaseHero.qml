import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets

DShapeHero {
    id: root

    default property alias extras: extrasColumn.data

    readonly property string version: {
        const semver = ShellVersionService.semverVersion.replace(/^v/, "");
        const base = semver.match(/^\d+\.\d+/);
        return base ? base[0] : semver || SystemUpdateService.shellRunning.replace(/^v/, "");
    }
    readonly property real titleBaseSize: Theme.fontSizeDisplayLarge * 0.8
    readonly property real lockupWidth: availableWidth - bear.width - Theme.spacingL
    readonly property real titleSize: titleBaseSize * Math.min(1, lockupWidth / Math.max(1, titleMetrics.width))

    width: parent?.width ?? 0
    accentSize: titleBaseSize * 2
    paddingV: Theme.spacingL

    StyledTextMetrics {
        id: titleMetrics
        text: "dms " + root.version
        font.pixelSize: root.titleBaseSize
        font.weight: Theme.fontWeightBold
    }

    Item {
        width: parent.width
        height: Math.max(lockup.implicitHeight, bear.height)
        LayoutMirroring.enabled: I18n.isRtl
        LayoutMirroring.childrenInherit: true

        Column {
            id: lockup
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: root.lockupWidth
            spacing: Theme.spacingS

            Row {
                x: I18n.isRtl ? parent.width - width : 0
                spacing: root.titleSize * 0.25
                LayoutMirroring.enabled: false

                StyledText {
                    text: "dms"
                    font.pixelSize: root.titleSize
                    font.weight: Theme.fontWeightBold
                    color: root.contentColor
                }

                StyledText {
                    text: root.version
                    font.pixelSize: root.titleSize
                    font.weight: Theme.fontWeightBold
                    color: root.accentColor
                }
            }

            StyledText {
                width: parent.width
                text: ShellVersionService.shellCodename.toUpperCase()
                horizontalAlignment: Text.AlignLeft
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Theme.fontWeightBold
                font.letterSpacing: Theme.fontSizeLarge * 0.3
                color: root.contentColor
                elide: Text.ElideRight
                visible: text !== ""
            }

            Column {
                id: extrasColumn
                width: parent.width
                topPadding: Theme.spacingM
                visible: children.length > 0
            }
        }

        TeddyBear {
            id: bear
            height: root.titleBaseSize * 3
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            smokeColor: root.contentColor
        }
    }
}
