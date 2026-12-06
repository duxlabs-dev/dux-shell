pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.DCommon.Common as DCommon

BatteryCard {
    id: root

    property bool active: false

    readonly property bool segments: SettingsData.batteryPopoutPowerStyle === "segments"
    readonly property var profiles: PowerProfileWatcher.availableProfiles
    readonly property int currentIndex: profiles.indexOf(PowerProfileWatcher.currentProfile)
    readonly property int focusIndex: Math.max(0, Math.min(currentIndex, profiles.length - 1))
    // Off until the first layout has settled, so nothing slides in when the popout opens
    property bool settled: false
    readonly property bool animate: active && settled && !Theme.reduceMotion

    function choose(index) {
        const profile = profiles[index];
        if (profile === undefined || PowerProfileWatcher.applyProfile(profile))
            return;
        ToastService.showError(I18n.tr("Failed to set power profile"));
    }

    function stepWithArrows(event, repeater) {
        const count = profiles.length;
        if (!enabled || (event.modifiers & ~Qt.KeypadModifier) !== Qt.NoModifier || count === 0)
            return;
        const forward = I18n.isRtl ? Qt.Key_Left : Qt.Key_Right;
        const backward = I18n.isRtl ? Qt.Key_Right : Qt.Key_Left;
        if (event.key !== forward && event.key !== backward)
            return;
        let from = focusIndex;
        for (let i = 0; i < count; i++) {
            if (repeater.itemAt(i)?.activeFocus)
                from = i;
        }
        const next = (from + (event.key === forward ? 1 : count - 1)) % count;
        repeater.itemAt(next)?.forceActiveFocus(Qt.TabFocusReason);
        choose(next);
        event.accepted = true;
    }

    component SpatialAnim: NumberAnimation {
        duration: Theme.expressiveDurations.expressiveFastSpatial
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
    }

    component EffectsAnim: DCommon.DColorAnim {}

    width: parent?.width ?? 0
    height: body.implicitHeight + pad * 2
    restRadius: Theme.cornerRadiusL
    visible: PowerProfileWatcher.available
    enabled: PowerProfileWatcher.available
    Component.onCompleted: Qt.callLater(() => settled = true)

    Column {
        id: body
        width: parent.width
        spacing: BatteryPopoutMetrics.gap

        StyledText {
            width: parent.width
            visible: !root.segments
            text: I18n.tr("Power profile")
            font.pixelSize: BatteryPopoutMetrics.fontMedium
            font.weight: Theme.fontWeightMedium
            color: Theme.surfaceText
            elide: Text.ElideRight
        }

        Loader {
            width: parent.width
            sourceComponent: root.segments ? segmentGroup : circleGroup
        }
    }

    Component {
        id: segmentGroup

        DButtonGroup {
            fillWidth: true
            buttonHeight: BatteryPopoutMetrics.button
            checkEnabled: false
            selectedColor: Theme.primary
            selectedContentColor: Theme.onPrimary
            optionIconSize: BatteryPopoutMetrics.segmentIcon
            textSize: BatteryPopoutMetrics.fontSmall
            model: root.profiles.map(profile => ({
                        "text": Theme.getPowerProfileLabel(profile),
                        "icon": Theme.getPowerProfileIcon(profile),
                        "filled": Theme.powerProfileIconFilled(profile)
                    }))
            currentIndex: root.currentIndex
            Accessible.role: Accessible.Grouping
            Accessible.name: I18n.tr("Power profile")
            onSelectionChanged: (index, selected) => {
                if (selected)
                    root.choose(index);
            }
        }
    }

    Component {
        id: circleGroup

        Row {
            id: circles

            Accessible.role: Accessible.Grouping
            Accessible.name: I18n.tr("Power profile")
            LayoutMirroring.enabled: I18n.isRtl
            LayoutMirroring.childrenInherit: true
            Keys.onPressed: event => root.stepWithArrows(event, circleRepeater)

            Repeater {
                id: circleRepeater
                model: root.profiles

                StyledButton {
                    id: cell

                    required property var modelData
                    required property int index
                    readonly property bool selected: index === root.currentIndex
                    readonly property color iconColor: selected ? Theme.onPrimary : Theme.onSurfaceVariant

                    width: circles.width / Math.max(1, root.profiles.length)
                    height: face.height + Theme.spacingXS + cellLabel.implicitHeight
                    focusPolicy: activeFocus || index === root.focusIndex ? Qt.StrongFocus : Qt.ClickFocus
                    checkable: true
                    checked: selected
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: cellLabel.text
                    onClicked: root.choose(index)
                    onSelectedChanged: {
                        if (selected && root.animate)
                            cookiePop.restart();
                    }

                    Item {
                        id: face
                        width: BatteryPopoutMetrics.powerButton
                        height: face.width
                        x: (cell.width - width) / 2
                        scale: cell.pressed ? BatteryPopoutMetrics.circlePressScale : 1

                        Behavior on scale {
                            enabled: root.animate
                            SpatialAnim {}
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: Theme.spacingXS
                            visible: !cell.selected
                            radius: width / 2
                            color: cell.hovered ? Theme.chipSurfaceNested : Theme.chipSurface

                            Behavior on color {
                                enabled: root.animate
                                EffectsAnim {}
                            }
                        }

                        DMaterialShape {
                            id: cookie
                            anchors.fill: parent
                            visible: cell.selected
                            shape: "cookie9"
                            color: Theme.primary
                            layer.enabled: visible
                            layer.smooth: true
                            layer.mipmap: true
                            layer.textureSize: Qt.size(Math.ceil(width * BatteryPopoutMetrics.shapeSupersampling), Math.ceil(height * BatteryPopoutMetrics.shapeSupersampling))

                            ParallelAnimation {
                                id: cookiePop
                                SpatialAnim {
                                    target: cookie
                                    property: "scale"
                                    from: BatteryPopoutMetrics.popScale
                                    to: 1
                                }
                                SpatialAnim {
                                    target: cookie
                                    property: "rotation"
                                    from: BatteryPopoutMetrics.popRotation
                                    to: 0
                                }
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: "transparent"

                            FocusRing {
                                visible: cell.visualFocus
                            }
                        }

                        DIcon {
                            anchors.centerIn: parent
                            name: Theme.getPowerProfileIcon(cell.modelData)
                            size: BatteryPopoutMetrics.icon
                            color: cell.iconColor
                            filled: cell.selected && Theme.powerProfileIconFilled(cell.modelData)

                            Behavior on color {
                                enabled: root.animate
                                EffectsAnim {}
                            }
                        }
                    }

                    StyledText {
                        id: cellLabel
                        y: face.height + Theme.spacingXS
                        width: cell.width
                        horizontalAlignment: Text.AlignHCenter
                        text: Theme.getPowerProfileLabel(cell.modelData)
                        font.pixelSize: BatteryPopoutMetrics.fontSmall
                        font.weight: Theme.fontWeightMedium
                        color: cell.selected ? Theme.primary : Theme.onSurfaceVariant
                        elide: Text.ElideRight

                        Behavior on color {
                            enabled: root.animate
                            EffectsAnim {}
                        }
                    }
                }
            }
        }
    }
}
