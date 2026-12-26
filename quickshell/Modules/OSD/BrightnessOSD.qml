import QtQuick
import qs.Common
import qs.Services

LevelOSD {
    id: root

    osdKind: "brightness"

    readonly property var device: BrightnessService.getCurrentDeviceInfo()
    readonly property bool exponential: Boolean(device && SessionData.getBrightnessExponential(device.id))
    property int displayLevel: BrightnessService.brightnessLevel

    iconName: BrightnessService.brightnessIconName(device, displayLevel)
    insetIconName: BrightnessService.brightnessIconName(device)
    endIconName: {
        switch (device?.class) {
        case "backlight":
        case "ddc":
        case "software":
            return "monitor";
        default:
            return BrightnessService.brightnessIconName(device);
        }
    }
    endIconLabel: I18n.tr("Brightness")
    iconColor: Theme.onPrimary
    value: displayLevel
    minimum: BrightnessService.brightnessMinimum(device)
    maximum: {
        exponential;
        return BrightnessService.brightnessMaximum(device);
    }
    trackValue: BrightnessService.toSliderValue(displayLevel, device)
    trackMaximum: {
        exponential;
        return BrightnessService.sliderMaximum(device);
    }
    step: BrightnessService.sliderStep(device)
    showStops: BrightnessService.sliderShowStops(device)
    unit: {
        exponential;
        return BrightnessService.brightnessUnit(device);
    }
    available: BrightnessService.brightnessAvailable

    sheetSource: Qt.resolvedUrl("BrightnessOsdSheet.qml")

    onLevelRequested: level => {
        const pct = BrightnessService.fromSliderValue(level, device);
        displayLevel = pct;
        BrightnessService.setGroupBrightness(pct, BrightnessService.lastIpcTargets(), true);
    }

    Connections {
        target: BrightnessService

        function onBrightnessChanged(showOsd, deviceIds) {
            root.displayLevel = BrightnessService.brightnessLevel;
            if (showOsd && BrightnessService.screenShowsOsd(root.screen, deviceIds))
                root.show();
        }
    }
}
