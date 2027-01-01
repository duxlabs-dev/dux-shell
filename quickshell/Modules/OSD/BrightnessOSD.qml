import QtQuick
import qs.Common
import qs.Services

LevelOSD {
    id: root

    osdKind: "brightness"

    property var _osdTargets: []
    readonly property var _validOsdTargets: _osdTargets.length > 0 ? _osdTargets.filter(id => Boolean(BrightnessService.getCurrentDeviceInfoByName(id))) : []
    readonly property var osdTargets: _validOsdTargets.length > 0 ? _validOsdTargets : BrightnessService.lastIpcTargets()
    readonly property var device: _validOsdTargets.length > 0 ? BrightnessService.getCurrentDeviceInfoByName(_validOsdTargets[0]) : BrightnessService.getCurrentDeviceInfo()
    readonly property bool exponential: Boolean(device && SessionData.getBrightnessExponential(device.id))
    readonly property int displayLevel: {
        BrightnessService.brightnessVersion;
        return _validOsdTargets.length > 0 ? BrightnessService.getDeviceBrightness(_validOsdTargets[0]) : BrightnessService.brightnessLevel;
    }

    iconName: BrightnessService.brightnessLevelIconName(device, displayLevel)
    insetIconName: BrightnessService.brightnessLevelIconName(device)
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
        BrightnessService.setGroupBrightness(pct, osdTargets, true);
    }

    Connections {
        target: BrightnessService

        function onBrightnessChanged(showOsd, deviceIds) {
            if (!showOsd || SessionData.suppressOSD || root.expanded || !BrightnessService.screenShowsOsd(root.screen, deviceIds))
                return;
            const ids = (deviceIds || []).filter(id => Boolean(BrightnessService.getCurrentDeviceInfoByName(id)));
            root._osdTargets = ids;
            root.show();
        }
    }
}
