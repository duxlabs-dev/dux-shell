import QtQuick
import qs.Common
import qs.Services

CcSliderRow {
    id: root

    property string deviceName: widgetData.deviceName || ""
    property string screenName: host?.screenName ?? ""
    readonly property string sessionOverride: host?.brightnessSessionOverride ?? ""
    readonly property bool multipleSliders: (SettingsData.controlCenterWidgets || []).filter(w => w.id === "brightnessSlider").length > 1

    readonly property var targetDevices: {
        CacheData.brightnessDevicePins;
        BrightnessService.devices;
        BrightnessService.currentDevice;
        if (!BrightnessService.brightnessAvailable)
            return [];
        return BrightnessService.sliderBrightnessTargets(screenName, deviceName, sessionOverride, multipleSliders);
    }

    readonly property string targetDeviceName: targetDevices.length > 0 ? targetDevices[0] : ""

    readonly property var targetDevice: targetDeviceName && BrightnessService.devices ? (BrightnessService.devices.find(dev => dev.name === targetDeviceName) || null) : null

    readonly property real targetBrightness: {
        BrightnessService.brightnessVersion;
        if (!targetDeviceName)
            return 0;
        return BrightnessService.getDeviceBrightness(targetDeviceName);
    }

    iconName: BrightnessService.brightnessAvailable && targetDevice ? BrightnessService.brightnessIconName(targetDevice, targetBrightness) : "brightness_low"
    sliderLabel: I18n.tr("Brightness")
    iconLabel: I18n.tr("Configure")
    iconTooltip: targetDevice ? BrightnessService.deviceTitle(targetDevice) : ""
    sliderEnabled: BrightnessService.brightnessAvailable && targetDeviceName.length > 0
    minimum: BrightnessService.brightnessMinimum(targetDevice)
    maximum: BrightnessService.brightnessMaximum(targetDevice)

    onIconClicked: expandClicked()

    onSliderValueChanged: newValue => {
        if (!BrightnessService.brightnessAvailable || targetDevices.length === 0)
            return;
        BrightnessService.setGroupBrightness(newValue, targetDevices, true);
    }

    Binding {
        target: root.slider
        property: "value"
        value: root.targetBrightness
        restoreMode: Binding.RestoreNone
        when: !root.isDragging
    }
}
