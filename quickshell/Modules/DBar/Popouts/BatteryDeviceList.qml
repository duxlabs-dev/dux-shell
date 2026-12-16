pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "../../../DCommon/Common/Contrast.js" as Contrast

Item {
    id: root

    property var devices: []

    readonly property var items: Array.isArray(root.devices) ? root.devices : []
    readonly property int count: root.items.length

    readonly property int fadeDuration: Theme.expressiveDurations.expressiveEffects
    readonly property int collapseDuration: Theme.expressiveDurations.expressiveSlowEffects

    // Off until the popout has laid out after opening, so nothing fades in on open.
    readonly property bool open: root.Window.window?.visible ?? false
    property bool settled: false
    readonly property bool animate: root.settled && !Theme.reduceMotion

    implicitHeight: barsBox.implicitHeight
    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    function settle() {
        root.settled = false;
        if (root.open)
            Qt.callLater(() => root.settled = root.open);
    }

    onOpenChanged: root.settle()
    Component.onCompleted: root.settle()

    function accent(device) {
        return BatteryService.colorFor("primary", device.percentage, device.charging, Theme.surfaceText);
    }

    function level(device) {
        return device.unknown ? 0 : device.percentage;
    }

    function percentText(device) {
        return device.unknown ? "–" : device.percentage + "%";
    }

    function accessibleName(device) {
        const state = device.charging ? ", " + I18n.tr("Charging", "device battery state") : device.low ? ", " + I18n.tr("Low Battery", "device battery state") : "";
        return device.name + ": " + root.percentText(device) + state;
    }

    component LevelEase: NumberAnimation {
        duration: Theme.expressiveDurations.expressiveSlowEffects
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.expressiveCurves.expressiveSlowEffects
    }

    // Removed rows fade out before the list collapses; added rows fade in while it grows.
    DCard {
        id: barsBox

        readonly property real targetHeight: pad * 2 + (root.count > 0 ? barList.contentHeight : BatteryPopoutMetrics.row)
        property real shownHeight: 0
        property bool shrinking: false

        width: root.width
        implicitHeight: barsBox.shownHeight
        pad: Theme.spacingS
        restRadius: Theme.groupedListOuterRadius
        Component.onCompleted: barsBox.shownHeight = barsBox.targetHeight
        onTargetHeightChanged: {
            barsBox.shrinking = barsBox.targetHeight < barsBox.shownHeight;
            barsBox.shownHeight = barsBox.targetHeight;
        }

        // Growth is left to the popout's own resize, so the window is at its new size while added rows fade in.
        Behavior on shownHeight {
            enabled: root.animate && barsBox.shrinking
            SequentialAnimation {
                PauseAnimation {
                    duration: root.fadeDuration
                }
                LevelEase {
                    duration: root.collapseDuration
                }
            }
        }

        Item {
            width: parent.width
            height: BatteryPopoutMetrics.row
            visible: root.count === 0
            opacity: root.count === 0 ? 1 : 0
            Accessible.role: Accessible.StaticText
            Accessible.name: emptyText.text

            Behavior on opacity {
                enabled: root.animate
                SequentialAnimation {
                    PauseAnimation {
                        duration: root.fadeDuration + root.collapseDuration
                    }
                    NumberAnimation {
                        duration: root.fadeDuration
                    }
                }
            }

            Row {
                anchors.centerIn: parent
                spacing: Theme.spacingS

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "devices_off"
                    size: Theme.iconSizeSmall
                    color: Theme.onSurfaceVariant
                }

                StyledText {
                    id: emptyText
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.tr("No devices", "battery popout: no connected peripherals")
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.onSurfaceVariant
                }
            }
        }

        DListView {
            id: barList

            // A removed row only fades while it is still inside the view, so the view keeps the old height until the collapse.
            width: parent.width
            height: Math.max(barList.contentHeight, barsBox.shownHeight - barsBox.pad * 2)
            interactive: false
            wheelEnabled: false
            showScrollBar: false
            fadeEdges: false
            rowFadeEnabled: false
            spacing: Theme.spacingXS

            model: ScriptModel {
                values: root.items
                objectProp: "key"
            }

            add: Transition {
                enabled: root.animate
                NumberAnimation {
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: root.fadeDuration
                }
            }

            remove: Transition {
                enabled: root.animate
                NumberAnimation {
                    property: "opacity"
                    to: 0
                    duration: root.fadeDuration
                }
            }

            // Opacity is restored here too, or a row displaced mid fade-in stays translucent.
            addDisplaced: Transition {
                enabled: root.animate
                LevelEase {
                    property: "y"
                    duration: root.collapseDuration
                }
                NumberAnimation {
                    property: "opacity"
                    to: 1
                    duration: root.fadeDuration
                }
            }

            removeDisplaced: Transition {
                enabled: root.animate
                SequentialAnimation {
                    PauseAnimation {
                        duration: root.fadeDuration
                    }
                    LevelEase {
                        property: "y"
                        duration: root.collapseDuration
                    }
                }
                NumberAnimation {
                    property: "opacity"
                    to: 1
                    duration: root.fadeDuration
                }
            }

            delegate: Rectangle {
                id: bar

                required property var modelData
                readonly property color accent: root.accent(bar.modelData)
                readonly property color track: Theme.surfaceContainerHighest
                readonly property color fill: Contrast.mix(bar.track, bar.accent, BatteryPopoutMetrics.barFillMix)
                readonly property color ink: Contrast.readableOnAll([bar.fill, bar.track], [Theme.surfaceText, Theme.surface])
                readonly property real inset: (bar.height - BatteryPopoutMetrics.icon) / 2
                property real shown: root.level(bar.modelData)

                width: barList.width
                height: BatteryPopoutMetrics.row
                radius: bar.height / 2
                color: bar.track
                Accessible.role: Accessible.StaticText
                Accessible.name: root.accessibleName(bar.modelData)

                Behavior on shown {
                    enabled: !Theme.reduceMotion
                    LevelEase {}
                }

                // Never narrower than a circle, so a low device still shows its level behind the icon.
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    visible: bar.shown > 0
                    width: Math.max(bar.height, bar.width * bar.shown / 100)
                    radius: bar.radius
                    color: bar.fill
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: bar.inset
                    anchors.rightMargin: bar.inset
                    spacing: BatteryPopoutMetrics.innerGap

                    BatteryDeviceIcon {
                        iconName: bar.modelData.icon
                        color: bar.ink
                        size: BatteryPopoutMetrics.icon
                    }

                    BatteryLabel {
                        Layout.fillWidth: true
                        text: bar.modelData.name
                        font.pixelSize: BatteryPopoutMetrics.labelFont
                        font.weight: Theme.fontWeightMedium
                        color: bar.ink
                    }

                    StyledText {
                        text: root.percentText(bar.modelData)
                        font.pixelSize: BatteryPopoutMetrics.labelFont
                        font.weight: Theme.fontWeightMedium
                        font.features: {
                            "tnum": 1
                        }
                        color: bar.ink
                    }

                    Rectangle {
                        visible: bar.modelData.charging
                        Layout.preferredWidth: BatteryPopoutMetrics.boltCircle
                        Layout.preferredHeight: BatteryPopoutMetrics.boltCircle
                        radius: width / 2
                        color: bar.accent

                        DIcon {
                            anchors.centerIn: parent
                            name: "bolt"
                            size: Theme.iconSizeSmall
                            filled: true
                            color: Contrast.readableOn(bar.accent, [Theme.surface, Theme.surfaceText])
                        }
                    }
                }
            }
        }
    }
}
