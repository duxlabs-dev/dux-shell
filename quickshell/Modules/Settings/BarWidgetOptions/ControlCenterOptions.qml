pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Column {
    id: root

    property var page: null

    readonly property var groups: [
        {
            "id": "network",
            "label": I18n.tr("Network"),
            "icon": "lan",
            "setting": "showNetworkIcon"
        },
        {
            "id": "vpn",
            "label": I18n.tr("VPN", "virtual private network, widget and page title"),
            "icon": "vpn_key",
            "setting": "showVpnIcon",
            "reason": NetworkService.vpnAvailable ? "" : SettingsReason.requires("NetworkManager")
        },
        {
            "id": "bluetooth",
            "label": I18n.tr("Bluetooth"),
            "icon": "bluetooth",
            "setting": "showBluetoothIcon",
            "hidden": !BluetoothService.available
        },
        {
            "id": "audio",
            "label": I18n.tr("Audio"),
            "icon": "volume_up",
            "setting": "showAudioIcon",
            "subLabel": I18n.tr("Volume"),
            "subSetting": "showAudioPercent"
        },
        {
            "id": "microphone",
            "label": I18n.tr("Microphone"),
            "icon": "mic",
            "setting": "showMicIcon",
            "subLabel": I18n.tr("Microphone volume"),
            "subSetting": "showMicPercent"
        },
        {
            "id": "brightness",
            "label": I18n.tr("Brightness"),
            "icon": "brightness_high",
            "setting": "showBrightnessIcon",
            "subLabel": I18n.tr("Brightness value"),
            "subSetting": "showBrightnessPercent",
            "hidden": !BrightnessService.brightnessAvailable
        },
        {
            "id": "battery",
            "label": I18n.tr("Battery"),
            "icon": "battery_full",
            "setting": "showBatteryIcon",
            "hidden": !BatteryService.batteryAvailable
        },
        {
            "id": "printer",
            "label": I18n.tr("Printer", "toggle for the printer indicator icon"),
            "icon": "print",
            "setting": "showPrinterIcon",
            "reason": CupsService.cupsAvailable ? "" : SettingsReason.requires("CUPS")
        },
        {
            "id": "screenSharing",
            "label": I18n.tr("Screen sharing"),
            "icon": "screen_record",
            "setting": "showScreenSharingIcon",
            "hidden": !CompositorService.isNiri
        },
        {
            "id": "idleInhibitor",
            "label": I18n.tr("Idle inhibitor", "feature that keeps the session from going idle"),
            "icon": "local_cafe",
            "setting": "showIdleInhibitorIcon"
        },
        {
            "id": "doNotDisturb",
            "label": I18n.tr("Do not disturb"),
            "icon": "do_not_disturb_on",
            "setting": "showDoNotDisturbIcon"
        }
    ]

    readonly property var orderedGroups: {
        const saved = page.value("controlCenterGroupOrder") ?? [];
        const byId = {};
        for (const group of groups)
            byId[group.id] = group;
        const ordered = [];
        for (const id of saved) {
            if (byId[id])
                ordered.push(byId[id]);
        }
        for (const group of groups) {
            if (!ordered.includes(group))
                ordered.push(group);
        }
        return ordered;
    }
    readonly property var shownGroups: orderedGroups.filter(group => !group.hidden)

    // Hidden entries keep their place in the saved order
    function reorder(indices) {
        const moved = indices.map(i => shownGroups[i].id);
        let next = 0;
        page.set("controlCenterGroupOrder", orderedGroups.map(group => group.hidden ? group.id : moved[next++]));
    }

    function setSetting(key, value) {
        const updates = {};
        updates[key] = value;
        if (!value) {
            switch (key) {
            case "showAudioIcon":
                updates.showAudioPercent = false;
                break;
            case "showMicIcon":
                updates.showMicPercent = false;
                break;
            case "showBrightnessIcon":
                updates.showBrightnessPercent = false;
                break;
            }
        }
        for (const updateKey in updates)
            page.set(updateKey, updates[updateKey]);
    }

    width: parent?.width ?? 0
    spacing: Theme.spacingL

    SettingsCard {
        settingKey: "barWidgetControlCenterInteraction"

        SettingsToggleRow {
            text: I18n.tr("Scroll wheel")
            checked: root.page.value("scrollEnabled")
            onToggled: checked => root.page.set("scrollEnabled", checked)
        }
    }

    SettingsCard {
        title: I18n.tr("Indicators", "noun, settings label for status indicator icons")
        settingKey: "barWidgetControlCenter"

        SettingsReorderList {
            id: indicatorList

            model: root.shownGroups
            onReordered: indices => root.reorder(indices)

            delegate: SettingsReorderRow {
                id: indicatorRow

                required property var modelData

                reorderList: indicatorList
                iconName: modelData.icon
                title: modelData.label
                subtitle: modelData.reason ?? ""
                clickable: !modelData.reason
                onClicked: root.setSetting(modelData.setting, !root.page.value(modelData.setting))

                DToggle {
                    hideText: true
                    text: indicatorRow.title
                    description: indicatorRow.modelData.reason ?? ""
                    enabled: !indicatorRow.modelData.reason
                    checked: root.page.value(indicatorRow.modelData.setting)
                    onToggled: value => root.setSetting(indicatorRow.modelData.setting, value)
                }

                body: SettingsToggleRow {
                    width: parent.width
                    visible: !!indicatorRow.modelData.subSetting && !!root.page.value(indicatorRow.modelData.setting)
                    height: visible ? implicitHeight : 0
                    paintBackground: false
                    text: indicatorRow.modelData.subLabel ?? ""
                    checked: !!root.page.value(indicatorRow.modelData.subSetting ?? "")
                    onToggled: value => root.setSetting(indicatorRow.modelData.subSetting, value)
                }
            }
        }
    }
}
