import QtQuick
import qs.Common
import qs.Services
import "../utils/sections.js" as Sections

CcSliderRow {
    id: root

    property string deviceName: widgetData.deviceName || ""
    property bool explicitDevice: widgetData.explicitDevice === true
    property string screenName: host?.screenName ?? ""
    readonly property string sectionKey: Sections.sectionFor(widgetData)
    readonly property string sessionOverride: host?.brightnessSessionOverrides?.[sectionKey] ?? ""

    readonly property var targetDevices: {
        CacheData.brightnessDevicePins;
        BrightnessService.devices;
        BrightnessService.currentDevice;
        return BrightnessService.sliderBrightnessTargets(screenName, deviceName, sessionOverride, explicitDevice);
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
