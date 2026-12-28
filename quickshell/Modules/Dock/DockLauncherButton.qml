import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import "../../Common/settings/DockConfig.js" as DockConfig

Item {
    id: root
    required property var options

    clip: false
    property var dockApps: null
    property bool isVertical: root.options.position === SettingsData.Position.Left || root.options.position === SettingsData.Position.Right
    property bool isHovered: mouseArea.containsMouse
    property bool showTooltip: mouseArea.containsMouse
    property real actualIconSize: 40
    readonly property real iconLoadScale: DockConfig.iconLoadScale(dockApps?.surfaceContext?.config, options)

    readonly property string tooltipText: I18n.tr("Applications")

    function activate() {
        PopoutService.toggleDankLauncherV2();
    }

    function secondaryActivate() {
        CompositorService.toggleOverview(root.dockApps?.surfaceContext?.screen?.name);
    }

    MouseArea {
        id: mouseArea

        x: hoverBounce.hitX
        y: hoverBounce.hitY
        width: parent.width + hoverBounce.hitExtraWidth
        height: parent.height + hoverBounce.hitExtraHeight
        containmentMask: hoverBounce
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                root.secondaryActivate();
            } else {
                root.activate();
            }
        }
    }

    readonly property real hoverAnimOffset: hoverBounce.offset
    readonly property bool bounceActive: hoverBounce.active

    DockHoverBounce {
        id: hoverBounce
        target: root
        hovered: root.isHovered
        suppressed: mouseArea.pressed
        barHosted: root.dockApps?.barHosted ?? false
        position: root.options.position
        distance: root.actualIconSize
    }

    Item {
        id: visualContent
        anchors.fill: parent

        transform: Translate {
            x: isVertical ? hoverAnimOffset : 0
            y: isVertical ? 0 : hoverAnimOffset
        }

        Item {
            anchors.centerIn: parent
            width: actualIconSize
            height: actualIconSize
            scale: root.options?.enlargeOnHover && root.isHovered ? (root.options?.enlargePercentage ?? 125) / 100 : 1

            LauncherLogo {
                anchors.centerIn: parent
                mode: root.options.launcherLogoMode
                size: actualIconSize + root.options.launcherLogoSizeOffset
                appsIconSize: actualIconSize - 4
                appsIconColor: Theme.widgetIconColor
                colorOverride: root.options.launcherLogoColorOverride
                brightness: root.options.launcherLogoBrightness
                contrast: root.options.launcherLogoContrast
                customPath: root.options.launcherLogoCustomPath
                loadScale: root.iconLoadScale
            }
        }
    }
}
