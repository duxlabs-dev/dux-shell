import QtQuick
import qs.Common
import qs.Services

CcSliderRow {
    id: root

    property string deviceName: widgetData.deviceName || ""
    property bool explicitDevice: widgetData.explicitDevice === true
    property string screenName: host?.screenName ?? ""

    readonly property var targetDevices: {
        CacheData.brightnessDevicePins;
        BrightnessService.devices;
        BrightnessService.currentDevice;
        return BrightnessService.sliderDefaultTargets(screenName, deviceName, explicitDevice);
    }

    readonly property string targetDeviceName: targetDevices.length > 0 ? targetDevices[0] : ""

    readonly property var targetDevice: {
        BrightnessService.devices;
        return BrightnessService.getCurrentDeviceInfoByName(targetDeviceName);
    }

    readonly property real targetBrightness: {
        BrightnessService.brightnessVersion;
        if (!targetDeviceName)
            return 0;
        return BrightnessService.getDeviceBrightness(targetDeviceName);
    }
    readonly property bool targetExponential: Boolean(targetDeviceName && SessionData.getBrightnessExponential(targetDeviceName))

    iconName: BrightnessService.brightnessAvailable && targetDevice ? BrightnessService.brightnessIconName(targetDevice, targetBrightness) : "brightness_low"
    sliderLabel: I18n.tr("Brightness")
    iconLabel: I18n.tr("Configure")
    iconTooltip: targetDevice ? BrightnessService.deviceTitle(targetDevice) : ""
    sliderEnabled: BrightnessService.brightnessAvailable && targetDeviceName.length > 0
    minimum: BrightnessService.brightnessMinimum(targetDevice)
    maximum: {
        targetExponential;
        return BrightnessService.sliderMaximum(targetDevice);
    }
    step: BrightnessService.sliderStep(targetDevice)
    showStops: BrightnessService.sliderShowStops(targetDevice)
    valueOverride: BrightnessService.isDiscreteLedDevice(targetDevice) ? BrightnessService.fromSliderValue(root.slider?.value ?? 0, targetDevice) : -1

    onIconClicked: expandClicked()

    onSliderValueChanged: newValue => {
        if (!BrightnessService.brightnessAvailable || targetDevices.length === 0)
            return;
        BrightnessService.setGroupBrightness(BrightnessService.fromSliderValue(newValue, targetDevice), targetDevices, true);
    }

    Binding {
        target: root.slider
        property: "value"
        value: BrightnessService.toSliderValue(root.targetBrightness, root.targetDevice)
        restoreMode: Binding.RestoreNone
        when: !root.isDragging
    }
}
