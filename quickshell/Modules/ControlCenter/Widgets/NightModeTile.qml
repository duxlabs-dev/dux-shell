import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets

CcTile {
    id: root

    iconName: "nightlight"
    iconFilled: true
    title: I18n.tr("Night mode")
    active: NightModeService.nightModeEnabled || false
    available: NightModeService.automationAvailable

    onClicked: {
        NightModeService.toggleNightMode();
        if (!Theme.reduceMotion)
            moonSwing.restart();
    }

    SequentialAnimation {
        id: moonSwing

        NumberAnimation {
            target: root
            property: "iconRotation"
            to: -40
            duration: Theme.motionMs(230)
            easing.type: Easing.InOutCubic
        }
        NumberAnimation {
            target: root
            property: "iconRotation"
            to: 8
            duration: Theme.motionMs(250)
            easing.type: Easing.InOutCubic
        }
        NumberAnimation {
            target: root
            property: "iconRotation"
            to: 0
            duration: Theme.motionMs(230)
            easing.type: Easing.InOutCubic
        }
    }

    expandedContent: Component {
        Column {
            spacing: Theme.spacingS

            StyledText {
                width: parent.width
                text: I18n.tr("Color Temperature", "Color Temperature")
                color: root.contentColor
                font.pixelSize: Theme.fontSizeMedium
                elide: Text.ElideRight
            }

            DSlider {
                width: parent.width
                minimum: NightModeService.minColorTemperature
                maximum: NightModeService.maxNightTemperature
                step: 100
                unit: "K"
                Accessible.name: I18n.tr("Color Temperature", "Color Temperature")
                value: SessionData.nightModeTemperature
                onSliderValueChanged: newValue => {
                    SessionData.setNightModeTemperature(newValue);
                    if (SessionData.nightModeHighTemperature < newValue)
                        SessionData.setNightModeHighTemperature(newValue);
                }
            }
        }
    }
}
