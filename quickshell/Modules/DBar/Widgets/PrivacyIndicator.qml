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

    property bool editingBar: false

    readonly property bool hasActivePrivacy: showMicIcon || showCameraIcon || showScreenSharingIcon || PrivacyService.anyPrivacyActive
    readonly property bool editingPlaceholder: editingBar && !hasActivePrivacy
    readonly property bool surfaceHidden: !editingBar && !hasActivePrivacy
    function slotSpan(count) {
        return count > 0 ? count * BarMetrics.iconSlot + (count - 1) * Theme.spacingXS : 0;
    }

    // With nothing in use the pill shows the idle microphone, as with Always show, rather than going blank as the bar
    // slides it out.
    readonly property bool micShown: showMicIcon || PrivacyService.microphoneActive || !hasActivePrivacy
    readonly property int activeCount: (micShown ? 1 : 0) + (showCameraIcon ? 1 : PrivacyService.cameraActive) + (showScreenSharingIcon ? 1 : PrivacyService.screensharingActive)
    readonly property int shownSlots: editingPlaceholder ? 2 : activeCount
    readonly property real contentWidth: slotSpan(editingPlaceholder && isVerticalOrientation ? 1 : shownSlots)
    readonly property real contentHeight: slotSpan(editingPlaceholder && !isVerticalOrientation ? 1 : shownSlots)

    Ref {
        service: PrivacyService
    }

    content: Component {
        Item {
            implicitWidth: root.contentWidth
            implicitHeight: root.contentHeight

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
                            color: root.defaultIconColor
                        }
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: Theme.spacingXS
                visible: root.isVerticalOrientation && !root.editingPlaceholder

                Item {
                    width: BarMetrics.iconSlot
                    height: BarMetrics.iconSlot
                    visible: root.micShown
                    anchors.horizontalCenter: parent.horizontalCenter

                    DIcon {
                        name: {
                            const sourceAudio = AudioService.source?.audio;
                            const muted = !sourceAudio || sourceAudio.muted || sourceAudio.volume === 0.0;
                            if (muted)
                                return "mic_off";
                            return "mic";
                        }
                        size: Theme.iconSizeSmall
                        color: PrivacyService.microphoneActive ? root.defaultErrorColor : root.defaultIconColor
                        filled: PrivacyService.microphoneActive
                        anchors.centerIn: parent
                    }
                }

                Item {
                    width: BarMetrics.iconSlot
                    height: BarMetrics.iconSlot
                    visible: root.showCameraIcon || PrivacyService.cameraActive
                    anchors.horizontalCenter: parent.horizontalCenter

                    DIcon {
                        name: "camera_video"
                        size: Theme.iconSizeSmall
                        color: PrivacyService.cameraActive ? root.defaultErrorColor : root.defaultIconColor
                        filled: PrivacyService.cameraActive
                        anchors.centerIn: parent
                    }

                    Rectangle {
                        width: BarMetrics.indicatorDot
                        height: BarMetrics.indicatorDot
                        radius: Theme.cornerRadiusFull
                        color: root.defaultErrorColor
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
                    anchors.horizontalCenter: parent.horizontalCenter

                    DIcon {
                        name: "screen_share"
                        size: Theme.iconSizeSmall
                        color: PrivacyService.screensharingActive ? root.defaultWarningColor : root.defaultIconColor
                        filled: PrivacyService.screensharingActive
                        anchors.centerIn: parent
                    }
                }
            }

            Row {
                anchors.centerIn: parent
                spacing: Theme.spacingXS
                visible: !root.isVerticalOrientation && !root.editingPlaceholder

                Item {
                    width: BarMetrics.iconSlot
                    height: BarMetrics.iconSlot
                    visible: root.micShown
                    anchors.verticalCenter: parent.verticalCenter

                    DIcon {
                        name: {
                            const sourceAudio = AudioService.source?.audio;
                            const muted = !sourceAudio || sourceAudio.muted || sourceAudio.volume === 0.0;
                            if (muted)
                                return "mic_off";
                            return "mic";
                        }
                        size: Theme.iconSizeSmall
                        color: PrivacyService.microphoneActive ? root.defaultErrorColor : root.defaultIconColor
                        filled: PrivacyService.microphoneActive
                        anchors.centerIn: parent
                    }
                }

                Item {
                    width: BarMetrics.iconSlot
                    height: BarMetrics.iconSlot
                    visible: root.showCameraIcon || PrivacyService.cameraActive
                    anchors.verticalCenter: parent.verticalCenter

                    DIcon {
                        name: "camera_video"
                        size: Theme.iconSizeSmall
                        color: PrivacyService.cameraActive ? root.defaultErrorColor : root.defaultIconColor
                        filled: PrivacyService.cameraActive
                        anchors.centerIn: parent
                    }

                    Rectangle {
                        width: BarMetrics.indicatorDot
                        height: BarMetrics.indicatorDot
                        radius: Theme.cornerRadiusFull
                        color: root.defaultErrorColor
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
                    anchors.verticalCenter: parent.verticalCenter

                    DIcon {
                        name: "screen_share"
                        size: Theme.iconSizeSmall
                        color: PrivacyService.screensharingActive ? root.defaultWarningColor : root.defaultIconColor
                        filled: PrivacyService.screensharingActive
                        anchors.centerIn: parent
                    }
                }
            }
        }
    }

    Rectangle {
        id: tooltip
        width: tooltipText.contentWidth + Theme.spacingM * 2
        height: tooltipText.contentHeight + Theme.spacingS * 2
        radius: Theme.cornerRadius
        color: Theme.readableSurface
        border.color: Theme.outlineMedium
        border.width: 1
        visible: false
        opacity: root.isMouseHovered && hasActivePrivacy ? 1 : 0
        z: 100
        x: (parent.width - width) / 2
        y: -height - Theme.spacingXS

        StyledText {
            id: tooltipText
            anchors.centerIn: parent
            text: PrivacyService.getPrivacySummary()
            font.pixelSize: Theme.barTextSize(barThickness, barConfig?.fontScale, barConfig?.maximizeWidgetText)
            color: Theme.surfaceText
        }

        Rectangle {
            width: 8
            height: 8
            color: parent.color
            border.color: parent.border.color
            border.width: parent.border.width
            rotation: 45
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.bottom
            anchors.topMargin: -4
        }

        Behavior on opacity {
            enabled: hasActivePrivacy && root.visible

            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }
    }
}
