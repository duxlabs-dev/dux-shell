import QtQuick
import "../../Common/BatteryChargeLimit.js" as ChargeLimit
import Quickshell.Io
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import qs.Modules.DBar.Popouts

Item {
    id: root

    readonly property color batteryStatusColor: {
        if (BatteryService.isLowBattery && !BatteryService.isCharging)
            return Theme.error;
        if (BatteryService.isCharging || BatteryService.isPluggedIn)
            return Theme.primary;
        return Theme.surfaceText;
    }

    property var thresholds: ChargeLimit.parseProbe("")
    property bool persistLimit: false
    readonly property bool chargeLimitSupported: thresholds.supported

    readonly property string powerProfileReason: PowerProfileWatcher.available ? "" : SettingsReason.requires("power-profiles-daemon")
    readonly property bool refreshRateSupported: CompositorService.isNiri || WlrOutputService.wlrOutputAvailable

    component ProfileDropdown: SettingsDropdownRow {
        // Performance is offered only where the hardware has it, a stored one stays listed
        readonly property var profileValues: {
            const values = [""].concat(PowerProfileWatcher.availableProfiles.map(String));
            const stored = SettingsData[settingKey];
            if (["0", "1", "2"].includes(stored) && !values.includes(stored))
                values.push(stored);
            return values;
        }

        options: profileValues.map(value => value === "" ? I18n.tr("Don't change") : Theme.getPowerProfileLabel(Number(value)))
        currentValue: options[Math.max(0, profileValues.indexOf(SettingsData[settingKey]))]
        onValueChanged: value => {
            const idx = options.indexOf(value);
            if (idx >= 0)
                SettingsData.set(settingKey, profileValues[idx]);
        }
    }

    Component.onCompleted: BatteryService.addRef()
    Component.onDestruction: BatteryService.removeRef()

    Process {
        id: thresholdProbe
        property int appliedLimit: 0
        command: ChargeLimit.probeCommand()
        Component.onCompleted: running = Qt.platform.os === "linux"
        stdout: StdioCollector {
            onStreamFinished: {
                const requested = thresholdProbe.appliedLimit;
                thresholdProbe.appliedLimit = 0;
                root.thresholds = ChargeLimit.parseProbe(text, requested);
                root.persistLimit = root.thresholds.saved > 0;
                if (root.thresholds.applyResult === "adjusted") {
                    ToastService.showWarning(I18n.tr("Hardware adjusted the charge limit", "Battery settings, the reported limit differs from the requested value"), I18n.tr("Requested %1%. Hardware reports %2.", "Battery settings, %1 is the requested number and %2 lists the reported percentages").arg(requested).arg(root.thresholds.active));
                } else if (root.thresholds.applyResult === "unknown") {
                    ToastService.showWarning(I18n.tr("Charge limit"), I18n.tr("Could not verify the hardware limit.", "Battery settings, the write succeeded but at least one limit could not be read"));
                } else if (root.thresholds.applyResult === "exact") {
                    ToastService.showInfo(I18n.tr("Charge limit applied successfully"), I18n.tr("Limit set to %1%", "charge limit toast detail, %1 is a percentage number").arg(requested));
                }
            }
        }
    }

    Process {
        id: applyLimitProcess
        property int requestedLimit
        function apply() {
            requestedLimit = SettingsData.batteryChargeLimit;
            command = ChargeLimit.applyCommand(requestedLimit, root.persistLimit);
            running = true;
        }
        onExited: exitCode => {
            thresholdProbe.appliedLimit = exitCode === 0 ? applyLimitProcess.requestedLimit : 0;
            thresholdProbe.running = true;
            if (exitCode === 2) {
                ToastService.showError(I18n.tr("Charge limit not supported on this hardware", "battery settings: toast title when sysfs has no charge threshold"), I18n.tr("No writable charge threshold file was found under /sys/class/power_supply.", "battery settings: why the charge limit could not be applied"));
            } else if (exitCode !== 0) {
                ToastService.showError(I18n.tr("Failed to apply charge limit to system"), I18n.tr("Process exited with code %1", "charge limit error toast detail, %1 is the exit code").arg(exitCode));
            }
        }
    }

    BatteryHistory {
        id: history
        readonly property var device: BatteryService.usePreferred ? BatteryService.preferredDevice : BatteryService.device
        active: root.visible && BatteryService.batteryAvailable
        nativePath: device?.nativePath ?? ""
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            when: BatteryService.batteryAvailable

            SettingsCard {
                width: parent.width
                title: I18n.tr("Status")
                settingKey: "batteryStatusCard"
                tags: ["battery", "status", "charge", "health"]

                SettingsRow {
                    body: Column {
                        width: parent.width
                        spacing: Theme.spacingM

                        Row {
                            width: parent.width
                            spacing: Theme.spacingM

                            DIcon {
                                name: BatteryService.getBatteryIcon()
                                size: Theme.iconSizeLarge
                                color: root.batteryStatusColor
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Column {
                                spacing: Theme.spacingXS
                                width: parent.width - Theme.iconSizeLarge - Theme.spacingM
                                anchors.verticalCenter: parent.verticalCenter

                                Row {
                                    spacing: Theme.spacingS
                                    width: parent.width

                                    StyledText {
                                        text: BatteryService.batteryAvailable ? `${BatteryService.displayBatteryLevelText}%` : ""
                                        font.pixelSize: Theme.fontSizeXLarge
                                        font.weight: Theme.fontWeightMedium
                                        color: root.batteryStatusColor
                                    }

                                    StyledText {
                                        text: BatteryService.batteryStatus
                                        font.pixelSize: Theme.fontSizeLarge
                                        font.weight: Theme.fontWeightMedium
                                        color: Theme.surfaceText
                                        anchors.verticalCenter: parent.verticalCenter
                                        elide: Text.ElideRight
                                        width: Math.max(0, parent.width - 100)
                                    }
                                }

                                StyledText {
                                    text: BatteryService.isPluggedIn ? I18n.tr("AC adapter (plugged in)") : I18n.tr("Battery power")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceTextMedium
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        DLinearProgress {
                            width: parent.width
                            thickness: Theme.spacingXS
                            value: BatteryService.batteryAvailable ? BatteryService.displayBatteryLevel / 100 : 0
                            color: root.batteryStatusColor
                            trackColor: Theme.withAlpha(root.batteryStatusColor, Theme.tonalTintAlpha)
                            showStopIndicator: false
                        }

                        Row {
                            width: parent.width
                            spacing: Theme.spacingM

                            Item {
                                width: (parent.width - Theme.spacingM) / 2
                                height: timeColumn.implicitHeight

                                Column {
                                    id: timeColumn
                                    width: parent.width
                                    spacing: Theme.spacingXXS

                                    StyledText {
                                        text: I18n.tr("Estimated time")
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceTextMedium
                                    }

                                    StyledText {
                                        text: {
                                            const remaining = BatteryService.formatTimeRemaining();
                                            const estimated = BatteryService.formatEstimatedTime();
                                            return estimated ? `${remaining} (${estimated})` : remaining;
                                        }
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Theme.fontWeightMedium
                                        color: Theme.surfaceText
                                        width: parent.width
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Item {
                                width: (parent.width - Theme.spacingM) / 2
                                height: healthColumn.implicitHeight

                                Column {
                                    id: healthColumn
                                    width: parent.width
                                    spacing: Theme.spacingXXS

                                    StyledText {
                                        text: I18n.tr("Health", "noun, battery health percentage label")
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceTextMedium
                                    }

                                    StyledText {
                                        text: BatteryService.batteryHealth
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Theme.fontWeightMedium
                                        color: Theme.surfaceText
                                        width: parent.width
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: BatteryService.batteryAvailable && history.samples.filter(sample => sample[2] !== 0).length > 1 // search: false

            SettingsCard {
                width: parent.width
                iconName: "show_chart"
                title: I18n.tr("History")
                settingKey: "batteryHistory"
                tags: ["battery", "history", "graph", "charge"]

                BatteryHistoryChart {
                    height: implicitHeight
                    color: "transparent"
                    pad: 0
                    samples: history.samples
                    rangeStart: history.rangeStart
                    rangeEnd: history.rangeEnd
                    deviceName: !BatteryService.usePreferred && BatteryService.batteries.length > 1 ? history.device?.model || history.device?.nativePath || "" : ""
                }
            }
        }

        SettingsDeferred {
            when: BatteryService.batteryAvailable

            SettingsCard {
                width: parent.width
                iconName: "tune"
                title: I18n.tr("Protection", "battery settings card title for charge limit")
                settingKey: "batteryProtection"
                tags: ["battery", "protection", "charge", "limit"]

                SettingsSliderRow {
                    settingKey: "batteryChargeLimit"
                    text: I18n.tr("Charge limit")
                    value: SettingsData.batteryChargeLimit
                    minimum: 50
                    maximum: 100
                    onSliderValueChanged: newValue => SettingsData.set("batteryChargeLimit", newValue)
                }

                SettingsRow {
                    visible: root.thresholds.active !== ""
                    title: I18n.tr("Hardware charge limit", "Battery settings, charging threshold read from the laptop")
                    subtitle: root.thresholds.saved > 0 ? I18n.tr("Current %1 · At startup %2%", "Battery settings, %1 lists current limits with percent signs, %2 is the saved number").arg(root.thresholds.active).arg(root.thresholds.saved) : root.thresholds.active
                }

                SettingsToggleRow {
                    settingKey: "batteryRestoreChargeLimit"
                    visible: root.thresholds.canPersist || root.thresholds.saved > 0 // search: BatteryService.batteryAvailable
                    text: I18n.tr("Restore charge limit at startup", "Battery settings, switch to reapply the charge limit on boot")
                    description: I18n.tr("Apply to hardware saves or removes a system-wide udev rule for all laptop batteries. UPower reads the new target at startup.", "Battery settings, Apply to hardware is the button label")
                    checked: root.persistLimit
                    onToggled: checked => root.persistLimit = checked
                }

                SettingsToggleRow {
                    settingKey: "batteryScaleToChargeLimit"
                    text: I18n.tr("Scale battery level to charge limit", "battery settings: toggle to scale the displayed percentage so the charge limit represents 100%")
                    description: I18n.tr("Scale the displayed battery level to the configured charge limit", "battery settings: explains that the displayed battery percentage is scaled relative to the charge limit")
                    checked: SettingsData.batteryScaleToChargeLimit
                    disabledReason: SettingsData.batteryChargeLimit < 100 ? "" : SettingsReason.requires(I18n.tr("Charge limit"))
                    onToggled: checked => SettingsData.set("batteryScaleToChargeLimit", checked)
                }

                SettingsToggleRow {
                    settingKey: "batteryScaleAlertThresholds"
                    text: I18n.tr("Scale low and critical alert thresholds", "battery settings: toggle to apply low and critical alert thresholds to the charge-limit-scaled battery percentage")
                    description: I18n.tr("Use the scaled battery level for alert thresholds and percentages", "battery settings: explains that low and critical alerts trigger and report percentages on the scaled battery level")
                    checked: SettingsData.batteryScaleAlertThresholds
                    visible: SettingsData.batteryScaleToChargeLimit && SettingsData.batteryChargeLimit < 100
                    onToggled: checked => SettingsData.set("batteryScaleAlertThresholds", checked)
                }

                SettingsRow {
                    visible: Qt.platform.os === "linux" && BatteryService.batteryAvailable && !root.chargeLimitSupported
                    subtitle: I18n.tr("No writable charge threshold file was found under /sys/class/power_supply.", "battery settings: why the charge limit could not be applied")
                }

                SettingsRow {
                    // charge_control_* live in Linux sysfs; no BSD equivalent
                    visible: Qt.platform.os === "linux" && BatteryService.batteryAvailable && root.chargeLimitSupported

                    DButton {
                        text: I18n.tr("Apply to hardware")
                        iconName: "lock"
                        enabled: !applyLimitProcess.running && !thresholdProbe.running
                        onClicked: applyLimitProcess.apply()
                    }
                }

                SettingsToggleRow {
                    settingKey: "batteryNotifyChargeLimit"
                    text: I18n.tr("Notify when limit is reached")
                    checked: SettingsData.batteryNotifyChargeLimit
                    onToggled: checked => SettingsData.set("batteryNotifyChargeLimit", checked)
                }

                SettingsButtonGroupRow {
                    settingKey: "batteryChargeLimitNotificationType"
                    text: I18n.tr("Alert style")
                    model: [I18n.tr("Toast", "noun, battery alert style option, small popup message"), I18n.tr("Notification")]
                    visible: SettingsData.batteryNotifyChargeLimit
                    currentIndex: SettingsData.batteryChargeLimitNotificationType
                    onSelectionChanged: (index, selected) => {
                        if (selected) {
                            SettingsData.set("batteryChargeLimitNotificationType", index);
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                iconName: "notifications"
                title: I18n.tr("Alerts", "noun, battery settings card title for low battery alerts")
                settingKey: "batteryAlerts"
                tags: ["battery", "alerts", "low", "warning"]

                SettingsSliderRow {
                    settingKey: "batteryLowThreshold"
                    text: I18n.tr("Low threshold")
                    value: SettingsData.batteryLowThreshold
                    minimum: 5
                    maximum: 40
                    onSliderValueChanged: newValue => SettingsData.set("batteryLowThreshold", newValue)
                }

                SettingsToggleRow {
                    settingKey: "batteryNotifyLow"
                    text: I18n.tr("Low notification")
                    visible: BatteryService.batteryAvailable
                    checked: SettingsData.batteryNotifyLow
                    onToggled: checked => SettingsData.set("batteryNotifyLow", checked)
                }

                SettingsButtonGroupRow {
                    settingKey: "batteryLowNotificationType"
                    text: I18n.tr("Alert style")
                    model: [I18n.tr("Toast"), I18n.tr("Notification")]
                    visible: BatteryService.batteryAvailable && SettingsData.batteryNotifyLow
                    currentIndex: SettingsData.batteryLowNotificationType
                    onSelectionChanged: (index, selected) => {
                        if (selected) {
                            SettingsData.set("batteryLowNotificationType", index);
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                iconName: "battery_alert"
                title: I18n.tr("Critical", "adjective, card title for critical battery level alerts")
                settingKey: "batteryCriticalAlerts"
                tags: ["battery", "critical", "alerts"]

                SettingsSliderRow {
                    settingKey: "batteryCriticalThreshold"
                    text: I18n.tr("Critical threshold")
                    value: SettingsData.batteryCriticalThreshold
                    minimum: 1
                    maximum: 30
                    onSliderValueChanged: newValue => SettingsData.set("batteryCriticalThreshold", newValue)
                }

                SettingsToggleRow {
                    settingKey: "batteryCriticalAnimation"
                    tags: ["battery", "critical", "indicator", "animation", "pulse", "blink"]
                    text: I18n.tr("Pulse animation", "critical battery indicator animation toggle")
                    visible: BatteryService.batteryAvailable
                    checked: SettingsData.batteryCriticalAnimation
                    onToggled: checked => SettingsData.set("batteryCriticalAnimation", checked)
                }

                SettingsToggleRow {
                    settingKey: "batteryNotifyCritical"
                    text: I18n.tr("Critical notification")
                    visible: BatteryService.batteryAvailable
                    checked: SettingsData.batteryNotifyCritical
                    onToggled: checked => SettingsData.set("batteryNotifyCritical", checked)
                }

                SettingsButtonGroupRow {
                    settingKey: "batteryCriticalNotificationType"
                    text: I18n.tr("Alert style")
                    model: [I18n.tr("Toast"), I18n.tr("Notification")]
                    visible: BatteryService.batteryAvailable && SettingsData.batteryNotifyCritical
                    currentIndex: SettingsData.batteryCriticalNotificationType
                    onSelectionChanged: (index, selected) => {
                        if (selected) {
                            SettingsData.set("batteryCriticalNotificationType", index);
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: BatteryService.batteryAvailable

            SettingsCard {
                width: parent.width
                iconName: "power"
                title: I18n.tr("Power profiles")
                settingKey: "powerProfilesSaving"

                SettingsToggleRow {
                    settingKey: "batteryAutoPowerSaver"
                    text: I18n.tr("Auto power saver")
                    description: I18n.tr("Switches to power saver at the low battery threshold", "battery auto power saver toggle description")
                    checked: SettingsData.batteryAutoPowerSaver
                    disabledReason: root.powerProfileReason
                    onToggled: checked => SettingsData.set("batteryAutoPowerSaver", checked)
                }

                SettingsToggleRow {
                    settingKey: "lowerDisplayRefreshRateOnBattery"
                    tags: ["power", "battery", "display", "refresh", "rate", "60hz", "hz", "vrr"]
                    text: I18n.tr("Lower display refresh rate on battery")
                    visible: BatteryService.batteryAvailable && root.refreshRateSupported
                    checked: SettingsData.lowerDisplayRefreshRateOnBattery
                    onToggled: checked => SettingsData.set("lowerDisplayRefreshRateOnBattery", checked)
                }

                ProfileDropdown {
                    settingKey: "acProfileName"
                    text: I18n.tr("Profile on AC")
                    disabledReason: root.powerProfileReason
                }

                ProfileDropdown {
                    settingKey: "batteryProfileName"
                    text: I18n.tr("Profile on battery")
                    disabledReason: root.powerProfileReason
                }
            }
        }
    }
}
