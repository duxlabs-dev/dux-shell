pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.ControlCenter
import qs.Modules.ControlCenter.Widgets
import qs.Services
import qs.DCommon.Widgets
import "../../../Common/QmlUtils.js" as QmlUtils

Item {
    id: root

    implicitHeight: column.height

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    property string initialDeviceName: ""
    property string widgetDeviceName: ""
    property bool widgetExplicitDevice: false
    property string screenName: ""
    property string screenModel: ""
    property string sessionOverride: ""
    property bool managedOverride: false
    property string localOverride: ""

    readonly property string activeOverride: managedOverride ? sessionOverride : localOverride
    readonly property var activeTargets: {
        CacheData.brightnessDevicePins;
        BrightnessService.devices;
        BrightnessService.currentDevice;
        return BrightnessService.sliderBrightnessTargets(screenName, widgetDeviceName, activeOverride, widgetExplicitDevice);
    }

    readonly property string title: I18n.tr("Brightness")
    readonly property var devices: BrightnessService.devices || []
    readonly property bool multipleDevices: devices.length > 1
    readonly property bool showPins: screenName.length > 0 && multipleDevices

    readonly property Item headerActions: DActionButton {
        visible: root.showPins && QmlUtils.normalizePinList((CacheData.brightnessDevicePins || {})[root.getScreenPinKey()]).length > 0
        buttonSize: CcMetrics.headerActionSize
        iconSize: CcMetrics.headerActionIconSize
        iconName: "keep_off"
        iconColor: Theme.surfaceText
        tooltipText: I18n.tr("Clear All")
        Accessible.name: I18n.tr("Clear All")
        onClicked: root.clearScreenPins()
    }

    signal sessionOverrideRequested(string deviceName)

    function syncInitialDevice() {
        if (managedOverride)
            return;
        const defaults = BrightnessService.sliderDefaultTargets(screenName, widgetDeviceName, widgetExplicitDevice);
        localOverride = initialDeviceName && !defaults.includes(initialDeviceName) ? initialDeviceName : "";
    }

    Component.onCompleted: syncInitialDevice()
    onInitialDeviceNameChanged: syncInitialDevice()

    function getScreenPinKey() {
        if (!screenName)
            return "";
        const screen = BrightnessService.resolveScreen(screenName);
        if (screen)
            return SettingsData.getScreenDisplayName(screen);
        if (SettingsData.displayNameMode === "model" && screenModel)
            return screenModel;
        return screenName;
    }

    function setOverride(deviceName) {
        if (managedOverride) {
            sessionOverrideRequested(deviceName);
            return;
        }
        localOverride = deviceName;
    }

    function clearRedundantOverride() {
        if (activeOverride && BrightnessService.sliderDefaultTargets(screenName, widgetDeviceName, widgetExplicitDevice).includes(activeOverride))
            setOverride("");
    }

    function selectDevice(deviceName) {
        if (!deviceName)
            return;
        const defaults = BrightnessService.sliderDefaultTargets(screenName, widgetDeviceName, widgetExplicitDevice);
        setOverride(defaults.includes(deviceName) ? "" : deviceName);
        if (!managedOverride)
            BrightnessService.setCurrentDevice(deviceName, true);
    }

    function isDevicePinnedToScreen(deviceName) {
        const pinKey = getScreenPinKey();
        if (!pinKey || !deviceName)
            return false;
        return QmlUtils.normalizePinList((CacheData.brightnessDevicePins || {})[pinKey]).includes(deviceName);
    }

    function togglePinForDevice(deviceName) {
        const pinKey = getScreenPinKey();
        if (!pinKey || !deviceName)
            return;
        CacheData.set("brightnessDevicePins", QmlUtils.togglePinEntry(CacheData.brightnessDevicePins, pinKey, deviceName, Infinity));
        clearRedundantOverride();
    }

    function clearScreenPins() {
        const pins = JSON.parse(JSON.stringify(CacheData.brightnessDevicePins || {}));
        delete pins[getScreenPinKey()];
        CacheData.set("brightnessDevicePins", pins);
        clearRedundantOverride();
    }

    function deviceIcon(device, brightness) {
        const deviceClass = device.class || "";
        if (deviceClass !== "backlight" && deviceClass !== "ddc" && deviceClass !== "software")
            return (device.name || "").includes("kbd") ? "keyboard" : "lightbulb";
        if (brightness <= CcMetrics.brightnessLowMax)
            return "brightness_low";

        return brightness <= CcMetrics.brightnessMediumMax ? "brightness_medium" : "brightness_high";
    }

    function deviceClassLabel(device) {
        switch (device.class || "") {
        case "backlight":
            return I18n.tr("Backlight device");
        case "ddc":
            return I18n.tr("DDC/CI monitor");
        case "leds":
            return I18n.tr("LED device");
        case "software":
            return I18n.tr("Software dimming", "brightness device class label, dimmed through the gamma ramp");
        default:
            return device.class || "";
        }
    }

    DFlickable {
        anchors.fill: parent
        contentHeight: column.height
        clip: true

        Column {
            id: column
            width: parent.width
            spacing: CcMetrics.detailContentGap

            CcEmptyState {
                visible: !BrightnessService.brightnessAvailable || root.devices.length === 0
                iconName: BrightnessService.brightnessAvailable ? "brightness_6" : "error"
                iconColor: BrightnessService.brightnessAvailable ? Theme.primary : Theme.error
                title: BrightnessService.brightnessAvailable ? I18n.tr("No brightness devices available") : I18n.tr("Brightness control not available")
            }

            CcSectionLabel {
                visible: root.devices.length > 0
                text: I18n.tr("Devices")
            }

            CcGroup {
                visible: root.devices.length > 0

                Repeater {
                    model: root.devices

                    Column {
                        id: deviceItem

                        required property var modelData

                        readonly property string deviceName: modelData.name || ""
                        readonly property bool active: root.activeTargets.includes(deviceName)
                        readonly property real deviceBrightness: {
                            BrightnessService.brightnessVersion;
                            return BrightnessService.getDeviceBrightness(deviceName);
                        }
                        readonly property bool pinnedHere: {
                            CacheData.brightnessDevicePins;
                            return root.isDevicePinnedToScreen(deviceName);
                        }
                        readonly property bool exponential: SessionData.getBrightnessExponential(deviceName)
                        readonly property real exponent: SessionData.getBrightnessExponent(deviceName)

                        width: parent?.width ?? 0
                        spacing: Theme.groupedListGap

                        CcListRow {
                            iconName: root.deviceIcon(deviceItem.modelData, deviceItem.deviceBrightness)
                            active: deviceItem.active
                            title: BrightnessService.deviceTitle(deviceItem.modelData)
                            subtitle: [deviceItem.deviceName, root.deviceClassLabel(deviceItem.modelData), Math.round(deviceItem.deviceBrightness) + "%"].join(" • ")
                            clickable: true
                            onClicked: root.selectDevice(deviceItem.deviceName)

                            CcPinChip {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: root.showPins
                                pinned: deviceItem.pinnedHere
                                onToggled: root.togglePinForDevice(deviceItem.deviceName)
                            }
                        }

                        CcToggleRow {
                            visible: deviceItem.active && deviceItem.modelData.class !== "software"
                            text: I18n.tr("Exponential", "adjective, toggle for an exponential brightness curve per device")
                            checked: deviceItem.exponential
                            onToggled: checked => SessionData.setBrightnessExponential(deviceItem.deviceName, checked)
                        }

                        CcListRow {
                            visible: deviceItem.active && deviceItem.exponential && deviceItem.modelData.class !== "software"
                            title: I18n.tr("Curve")

                            DNumberStepper {
                                anchors.verticalCenter: parent.verticalCenter
                                text: deviceItem.exponent.toFixed(1)
                                decrementEnabled: deviceItem.exponent > CcMetrics.brightnessExponentMin
                                incrementEnabled: deviceItem.exponent < CcMetrics.brightnessExponentMax
                                onDecrement: () => SessionData.setBrightnessExponent(deviceItem.deviceName, Math.max(CcMetrics.brightnessExponentMin, Math.round((deviceItem.exponent - CcMetrics.brightnessExponentStep) * 10) / 10))
                                onIncrement: () => SessionData.setBrightnessExponent(deviceItem.deviceName, Math.min(CcMetrics.brightnessExponentMax, Math.round((deviceItem.exponent + CcMetrics.brightnessExponentStep) * 10) / 10))
                            }
                        }
                    }
                }
            }
        }
    }
}
