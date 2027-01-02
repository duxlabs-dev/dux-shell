pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Widgets
import qs.Services
import qs.Widgets

Item {
    id: root

    property string path: ""
    property bool selected: false
    property bool mismatched: false
    property real mismatchedOpacity: 1
    property string sizeText: ""
    // Set instead of path: a Material wallpaper, or an action shown as icon and label.
    property var composition: null
    property string iconName: ""
    property string label: ""
    readonly property bool animationsEnabled: !Theme.reduceMotion

    signal clicked

    width: GridView.view.cellWidth
    height: GridView.view.cellHeight

    Accessible.role: Accessible.Button
    Accessible.name: label || path.substring(path.lastIndexOf("/") + 1)
    Accessible.checkable: iconName === ""
    Accessible.checked: selected
    Accessible.description: mismatched ? I18n.tr("Hidden", "wallpaper hidden because it doesn't fit the display") + (sizeText ? ", " + sizeText : "") : ""
    Accessible.onPressAction: root.clicked()

    Rectangle {
        id: thumbCard

        anchors.fill: parent
        anchors.margins: Theme.spacingXS
        color: Theme.foregroundColor(Theme.cardSurface, Theme.isFloatingWindow(root))
        border.width: Theme.layerOutlineWidth
        border.color: Theme.outlineMedium
        radius: Theme.cornerRadiusM

        ClippingRectangle {
            anchors.fill: parent
            radius: thumbCard.radius
            color: "transparent"

            CachingImage {
                anchors.fill: parent
                imagePath: VideoWallpaperService.imageFor(root.path)
                maxCacheSize: 256
                cacheOpaque: true
                animate: false
                opacity: status !== Image.Ready ? 0 : root.mismatched ? root.mismatchedOpacity : 1

                Behavior on opacity {
                    enabled: root.animationsEnabled
                    NumberAnimation {
                        duration: Theme.expressiveDurations.expressiveEffects
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                    }
                }
            }

            Loader {
                anchors.fill: parent
                active: root.composition !== null
                sourceComponent: MaterialWallpaper {
                    composition: root.composition
                }
            }
        }

        Loader {
            anchors.centerIn: parent
            width: parent.width - Theme.spacingS * 2
            active: root.iconName !== ""
            sourceComponent: Column {
                spacing: Theme.spacingXS

                DIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: root.iconName
                    size: Theme.iconSize
                    color: Theme.surfaceText
                }

                StyledText {
                    width: parent.width
                    text: root.label
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: Theme.surfaceText
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Theme.fontWeightMedium
                }
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: parent.radius
            color: Theme.withAlpha(Theme.primary, root.selected ? Theme.stateLayerFocus : 0)
            border.width: root.selected ? Theme.outlineWidthFocused : 0
            border.color: Theme.primary

            Behavior on color {
                enabled: root.animationsEnabled
                ColorAnimation {
                    duration: Theme.expressiveDurations.expressiveEffects
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
                }
            }
        }

        Rectangle {
            visible: root.composition !== null && root.selected
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: Theme.spacingXS
            width: Theme.iconSize + Theme.spacingXS
            height: width
            radius: width / 2
            color: Theme.primaryContainer

            DIcon {
                anchors.centerIn: parent
                name: "check"
                size: Theme.iconSizeSmall
                color: Theme.onPrimaryContainer
            }
        }

        Rectangle {
            visible: root.mismatched
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.margins: Theme.spacingS
            width: hiddenIcon.width + Theme.spacingXS * 2
            height: width
            radius: Theme.cornerRadiusS
            color: Theme.surfaceContainer

            DIcon {
                id: hiddenIcon
                anchors.centerIn: parent
                name: "visibility_off"
                size: Theme.iconSizeSmall
                color: Theme.surfaceText
            }
        }

        Rectangle {
            visible: root.mismatched && root.sizeText !== ""
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottomMargin: Theme.spacingS
            width: sizeLabel.implicitWidth + Theme.spacingS * 2
            height: sizeLabel.implicitHeight + Theme.spacingXS * 2
            radius: Theme.cornerRadiusS
            color: Theme.surfaceContainer

            StyledText {
                id: sizeLabel
                anchors.centerIn: parent
                text: root.sizeText
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceText
            }
        }

        StateLayer {
            anchors.fill: parent
            cornerRadius: parent.radius
            stateColor: Theme.primary
            onClicked: root.clicked()
        }
    }
}
