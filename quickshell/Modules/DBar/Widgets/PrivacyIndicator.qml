import QtQuick
import qs.Common
import qs.Modules.DBar
import qs.Modules.Plugins
import qs.Services
import qs.DCommon.Widgets

BasePill {
    id: root

    section: "right"

    property var widgetData: null

    property bool showMicIcon: SettingsData.widgetOption("privacyIndicator", widgetData, "privacyShowMicIcon")
    property bool showCameraIcon: SettingsData.widgetOption("privacyIndicator", widgetData, "privacyShowCameraIcon")
    property bool showScreenSharingIcon: SettingsData.widgetOption("privacyIndicator", widgetData, "privacyShowScreenShareIcon")
    property bool showRemoteIcon: SettingsData.widgetOption("privacyIndicator", widgetData, "privacyShowRemoteIcon")

    property bool editingBar: false

    readonly property bool hasActivePrivacy: showMicIcon || showCameraIcon || showScreenSharingIcon || showRemoteIcon || PrivacyService.anyPrivacyActive
    readonly property bool editingPlaceholder: editingBar && !hasActivePrivacy
    readonly property bool shown: hasActivePrivacy || editingBar
    function slotSpan(count) {
        return count > 0 ? count * BarMetrics.iconSlot + (count - 1) * Theme.spacingXS : 0;
    }

    readonly property int activeCount: (showMicIcon ? 1 : PrivacyService.microphoneActive) + (showCameraIcon ? 1 : PrivacyService.cameraActive) + (showScreenSharingIcon ? 1 : PrivacyService.screensharingActive) + (showRemoteIcon ? 1 : PrivacyService.remoteAccessActive)
    readonly property real contentWidth: hasActivePrivacy ? slotSpan(activeCount) : (editingPlaceholder ? slotSpan(isVerticalOrientation ? 1 : 2) : 0)
    readonly property real contentHeight: hasActivePrivacy ? slotSpan(activeCount) : (editingPlaceholder ? slotSpan(isVerticalOrientation ? 2 : 1) : 0)

    opacity: shown ? 1 : 0

    Ref {
        service: PrivacyService
    }

    states: [
        State {
            name: "hidden_horizontal"
            when: !shown && !isVerticalOrientation
            PropertyChanges {
                target: root
                width: 0
            }
        },
        State {
            name: "hidden_vertical"
            when: !shown && isVerticalOrientation
            PropertyChanges {
                target: root
                height: 0
            }
        }
    ]

    transitions: [
        Transition {
            NumberAnimation {
                properties: "width,height"
                duration: Theme.expressiveDurations.expressiveDefaultSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
            }
        }
    ]

    Behavior on opacity {
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveFastEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
        }
    }

    content: Component {
        Item {
            implicitWidth: root.shown ? root.contentWidth : 0
            implicitHeight: root.shown ? root.contentHeight : 0

            Grid {
                anchors.centerIn: parent
                visible: root.editingPlaceholder
                columns: root.isVerticalOrientation ? 1 : 2
                spacing: Theme.spacingXS

                Repeater {
                    model: ["mic", "camera_video"]

                    Item {
                        required property string modelData
                        width: BarMetrics.iconSlot
                        height: BarMetrics.iconSlot

                        DIcon {
                            anchors.centerIn: parent
                            name: modelData
                            size: Theme.iconSizeSmall
                            color: Theme.surfaceText
                        }
                    }
                }
            }

            Grid {
                anchors.centerIn: parent
                columns: root.isVerticalOrientation ? 1 : 4
                spacing: Theme.spacingXS
                visible: root.hasActivePrivacy

                Item {
                    width: BarMetrics.iconSlot
                    height: BarMetrics.iconSlot
                    visible: root.showMicIcon || PrivacyService.microphoneActive

                    DIcon {
                        name: {
                            const sourceAudio = AudioService.source?.audio;
                            const muted = !sourceAudio || sourceAudio.muted || sourceAudio.volume === 0.0;
                            if (muted)
                                return "mic_off";
                            return "mic";
                        }
                        size: Theme.iconSizeSmall
                        color: PrivacyService.microphoneActive ? Theme.error : Theme.surfaceText
                        filled: PrivacyService.microphoneActive
                        anchors.centerIn: parent
                    }
                }

                Item {
                    width: BarMetrics.iconSlot
                    height: BarMetrics.iconSlot
                    visible: root.showCameraIcon || PrivacyService.cameraActive

                    DIcon {
                        name: "camera_video"
                        size: Theme.iconSizeSmall
                        color: PrivacyService.cameraActive ? Theme.error : Theme.surfaceText
                        filled: PrivacyService.cameraActive
                        anchors.centerIn: parent
                    }

                    Rectangle {
                        width: BarMetrics.indicatorDot
                        height: BarMetrics.indicatorDot
                        radius: Theme.cornerRadiusFull
                        color: Theme.error
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.rightMargin: -Theme.spacingXXS
                        anchors.topMargin: -Theme.hairline(root.dpr)
                        visible: PrivacyService.cameraActive
                    }
                }

                Item {
                    width: BarMetrics.iconSlot
                    height: BarMetrics.iconSlot
                    visible: root.showScreenSharingIcon || PrivacyService.screensharingActive

                    DIcon {
                        name: "screen_share"
                        size: Theme.iconSizeSmall
                        color: PrivacyService.screensharingActive ? Theme.warning : Theme.surfaceText
                        filled: PrivacyService.screensharingActive
                        anchors.centerIn: parent
                    }
                }

                Item {
                    width: BarMetrics.iconSlot
                    height: BarMetrics.iconSlot
                    visible: root.showRemoteIcon || PrivacyService.remoteAccessActive

                    DIcon {
                        name: "connected_tv"
                        size: Theme.iconSizeSmall
                        color: PrivacyService.remoteAccessActive ? Theme.error : Theme.surfaceText
                        filled: PrivacyService.remoteAccessActive
                        anchors.centerIn: parent
                    }
                }
            }
        }
    }

    onIsMouseHoveredChanged: isMouseHovered && PrivacyService.anyPrivacyActive ? tooltip.show(PrivacyService.getPrivacySummary()) : tooltip.hide()

    PillTooltip {
        id: tooltip
        pill: root
    }
}
