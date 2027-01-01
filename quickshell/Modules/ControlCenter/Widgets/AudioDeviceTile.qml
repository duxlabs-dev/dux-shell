pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.ControlCenter
import qs.Services
import qs.DCommon.Widgets
import "../../../DCommon/Common/WheelInput.js" as WheelInput

CcTile {
    id: root

    property bool isInput: false
    property real wheelDistance: 0

    readonly property var node: isInput ? AudioService.source : AudioService.sink
    readonly property var audio: node?.audio ?? null
    readonly property bool isDefaultSink: !isInput && !!node && node === AudioService.sink
    readonly property real maxVolume: isInput ? 100 : AudioService.sinkMaxVolume

    iconName: {
        if (!isInput)
            return AudioService.sinkVolumeIconName;
        return audio && !AudioService.isSilent(node) ? "mic" : "mic_off";
    }
    title: node?.description || (isInput ? I18n.tr("No input device", "audio status") : I18n.tr("No output device", "audio status"))
    subtitle: {
        if (!audio)
            return I18n.tr("Select device", "audio status");
        if (audio.muted)
            return I18n.tr("Muted", "audio status");
        const volume = AudioService.getNodeVolume(root.node);
        if (typeof volume !== "number" || isNaN(volume))
            return "0%";
        return Math.round(volume * 100) + "%";
    }
    active: !!audio && !audio.muted
    showExpand: true
    available: widgetDef?.enabled ?? true
    tallContent: Component {
        Item {
            DRingGauge {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(parent.width, parent.height)
                height: width
                value: root.audio ? Math.min(1, AudioService.getNodeVolume(root.node) * 100 / root.maxVolume) : -1
                ringColor: root.active ? Theme.primary : Theme.surfaceVariantText

                StyledText {
                    anchors.centerIn: parent
                    text: root.audio ? Math.round(AudioService.getNodeVolume(root.node) * 100) + "%" : "--"
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Theme.fontWeightMedium
                    color: root.contentColor
                }
            }
        }
    }
    onClicked: {
        if (!audio)
            return;
        audio.muted = !audio.muted;
    }

    onWheel: wheelEvent => {
        if (!audio)
            return;
        wheelEvent.accepted = true;
        const res = WheelInput.verticalNotchSteps(wheelEvent, wheelDistance);
        wheelDistance = res.distance;
        if (res.steps === 0)
            return;
        if (root.isDefaultSink) {
            AudioService.adjustDefaultSinkVolume(AudioService.wheelVolumeStep, res.steps);
        } else {
            const current = AudioService.getNodeVolume(root.node) * 100;
            const step = res.steps * AudioService.wheelVolumeStep;
            audio.muted = false;
            AudioService.setNodeVolume(root.node, Math.max(0, Math.min(maxVolume, current + step)) / 100);
        }
    }
    expandedContent: Component {
        Item {
            AudioSliderRow {
                id: volume
                width: parent.width
                node: root.node
                isInput: root.isInput
                maxVolume: root.maxVolume
                playFeedback: !root.isInput
                interactive: root.interactive
            }

            CcAudioDevices {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: volume.bottom
                anchors.topMargin: Theme.spacingS
                anchors.bottom: parent.bottom
                isInput: root.isInput
            }
        }
    }
}
