import QtQuick
import qs.Common
import qs.Services
import Quickshell.Bluetooth
import "../../../Common/QmlUtils.js" as QmlUtils

CcTile {
    id: root

    readonly property var adapter: BluetoothService.adapter
    readonly property bool adapterOn: !!(BluetoothService.available && adapter && adapter.enabled)

    readonly property var primaryDevice: {
        if (!live || !adapterOn || !adapter.devices)
            return null;
        return adapter.devices.values.find(dev => dev && (dev.paired || dev.trusted) && dev.connected) || null;
    }

    readonly property var connectingDevice: {
        if (!live || !adapterOn || !adapter.devices)
            return null;
        return adapter.devices.values.find(dev => dev && (dev.pairing || dev.state === BluetoothDeviceState.Connecting)) || null;
    }

    function deviceName(device, fallback) {
        return device.name || device.alias || device.deviceName || (fallback !== undefined ? fallback : I18n.tr("Connected Device", "bluetooth status"));
    }

    function deviceBattery(device) {
        if (device.batteryAvailable)
            return `${Math.round(device.battery * 100)}%`;
        const name = deviceName(device);
        const lowered = name.toLowerCase();
        const btBattery = BatteryService.bluetoothDevices.find(dev => dev.name === name || dev.name.toLowerCase().includes(lowered) || lowered.includes(dev.name.toLowerCase()));
        return btBattery ? `${btBattery.percentage}%` : "";
    }

    function deviceLabel(device) {
        const name = deviceName(device);
        const battery = deviceBattery(device);
        return battery ? `${name} • ${battery}` : name;
    }

    iconName: BluetoothService.statusIcon
    iconBlinking: BluetoothService.connecting

    Ref {
        service: BatteryService
    }
    title: {
        if (!BluetoothService.available)
            return I18n.tr("Bluetooth", "bluetooth status");
        if (!adapter)
            return I18n.tr("No adapter", "bluetooth status");
        if (!adapterOn)
            return I18n.tr("Bluetooth is off", "bluetooth status");
        if (BluetoothService.connecting)
            return (connectingDevice && deviceName(connectingDevice, "")) || I18n.tr("Bluetooth", "bluetooth status");
        return primaryDevice ? deviceName(primaryDevice) : I18n.tr("Not connected", "bluetooth status");
    }
    denseTitle: {
        if (!adapter)
            return "";
        return primaryDevice ? deviceLabel(primaryDevice) : I18n.tr("Bluetooth", "bluetooth status");
    }
    subtitle: {
        if (!BluetoothService.available)
            return I18n.tr("No adapters", "bluetooth status");
        if (!adapterOn)
            return "";
        if (BluetoothService.connecting)
            return I18n.tr("Connecting...", "bluetooth status");
        if (!primaryDevice)
            return I18n.tr("Select device", "bluetooth status");
        return deviceBattery(primaryDevice) || I18n.tr("Connected", "bluetooth status");
    }
    active: adapterOn
    showExpand: true
    enabled: widgetDef?.enabled ?? true

    onClicked: BluetoothService.toggleBluetooth()
    expandedContent: Component {
        CcTileActions {
            readonly property var pins: QmlUtils.normalizePinList((CacheData.bluetoothDevicePins || {}).preferredDevice)
            readonly property var devices: {
                if (!root.adapterOn || !root.adapter?.devices)
                    return [];
                return root.adapter.devices.values.filter(device => device && (device.paired || device.trusted)).sort((a, b) => {
                    const aPin = pins.indexOf(a.address);
                    const bPin = pins.indexOf(b.address);
                    if (aPin !== bPin)
                        return (aPin < 0 ? Infinity : aPin) - (bPin < 0 ? Infinity : bPin);
                    return Number(b.connected) - Number(a.connected);
                });
            }
            actions: devices.map(device => ({
                        text: root.deviceLabel(device),
                        icon: BluetoothService.getDeviceIcon(device),
                        toggle: true,
                        active: device.connected,
                        enabled: device.state !== BluetoothDeviceState.Connecting,
                        trigger: () => {
                            if (device.connected) {
                                device.disconnect();
                                return;
                            }
                            BluetoothService.connectDeviceWithTrust(device);
                        }
                    })).concat([
                {
                    text: I18n.tr("Devices"),
                    icon: "bluetooth_searching",
                    trigger: () => root.expandClicked()
                }
            ])
        }
    }
}
