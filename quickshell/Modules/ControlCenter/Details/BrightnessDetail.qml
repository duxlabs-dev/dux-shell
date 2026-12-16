pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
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
    property string expandedCurveDevice: ""

    readonly property string title: I18n.tr("Brightness")
    readonly property var devices: BrightnessService.devices || []
    readonly property bool multipleDevices: devices.length > 1
    readonly property bool showPins: screenName.length > 0 && multipleDevices
    readonly property var activeTargets: {
        CacheData.brightnessDevicePins;
        BrightnessService.devices;
        BrightnessService.currentDevice;
        const defaults = BrightnessService.sliderDefaultTargets(screenName, widgetDeviceName, widgetExplicitDevice);
        if (initialDeviceName && !defaults.includes(initialDeviceName) && BrightnessService.getCurrentDeviceInfoByName(initialDeviceName))
            return [initialDeviceName];
        return defaults;
    }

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

    function toggleCurveExpanded(deviceName) {
        expandedCurveDevice = expandedCurveDevice === deviceName ? "" : deviceName;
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
    }

    function clearScreenPins() {
        const pins = JSON.parse(JSON.stringify(CacheData.brightnessDevicePins || {}));
        delete pins[getScreenPinKey()];
        CacheData.set("brightnessDevicePins", pins);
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

            CcGroup {
                id: deviceGroup

                visible: root.devices.length > 0

                Repeater {
                    model: ScriptModel {
                        values: root.devices
                        objectProp: "id"
                    }

                    Column {
                        id: deviceItem

                        required property var modelData

                        readonly property string deviceName: modelData.name || ""
                        readonly property string deviceTitle: BrightnessService.deviceTitle(modelData)
                        readonly property string deviceDetail: BrightnessService.deviceDetail(modelData, deviceTitle)
                        readonly property bool active: root.activeTargets.includes(deviceName)
                        readonly property bool curveExpanded: root.expandedCurveDevice === deviceName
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
                        readonly property string brightnessUnit: {
                            exponential;
                            return BrightnessService.brightnessUnit(modelData);
                        }
                        readonly property color activeOnAccent: !Qt.colorEqual(Theme.accentOnSelectedContainer, Theme.primary) ? Theme.selectedContainer : Theme.onPrimary

                        width: parent?.width ?? 0
                        spacing: deviceGroup.spacing

                        CcListRow {
                            id: deviceRow

                            active: deviceItem.active
                            paddingV: Theme.spacingS
                            Accessible.name: deviceItem.deviceTitle
                            Accessible.description: deviceItem.deviceDetail

                            body: Column {
                                width: parent.width
                                spacing: Theme.spacingXXS

                                RowLayout {
                                    width: parent.width
                                    spacing: Theme.spacingS

                                    DIcon {
                                        name: BrightnessService.brightnessIconName(deviceItem.modelData, deviceItem.deviceBrightness)
                                        size: Theme.iconSizeMedium
                                        color: deviceRow.iconColor
                                        Layout.alignment: Qt.AlignVCenter
                                    }

                                    Item {
                                        id: labelArea

                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        Layout.alignment: Qt.AlignVCenter
                                        implicitHeight: Math.max(titleText.implicitHeight, detailText.implicitHeight)

                                        StyledText {
                                            id: titleText

                                            readonly property real maxTitleWidth: detailText.visible
                                                ? Math.max(Math.round(labelArea.width / 2), labelArea.width - detailText.implicitWidth - Theme.spacingS)
                                                : labelArea.width

                                            anchors.left: parent.left
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: Math.min(implicitWidth, Math.max(0, maxTitleWidth))
                                            text: deviceItem.deviceTitle
                                            font.pixelSize: Theme.fontSizeMedium
                                            font.weight: Theme.fontWeightBold
                                            color: deviceRow.contentColor
                                            horizontalAlignment: I18n.isRtl ? Text.AlignRight : Text.AlignLeft
                                            wrapMode: Text.NoWrap
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            id: detailText

                                            visible: text.length > 0
                                            anchors.left: titleText.right
                                            anchors.leftMargin: Theme.spacingS
                                            anchors.baseline: titleText.baseline
                                            width: Math.max(0, parent.width - titleText.width - Theme.spacingS)
                                            text: deviceItem.deviceDetail
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: deviceRow.supportingContentColor
                                            horizontalAlignment: I18n.isRtl ? Text.AlignRight : Text.AlignLeft
                                            wrapMode: Text.NoWrap
                                            elide: Text.ElideRight
                                        }
                                    }

                                    NumericText {
                                        text: Math.round(deviceItem.deviceBrightness) + deviceItem.brightnessUnit
                                        reserveText: deviceSlider.maximum + deviceItem.brightnessUnit
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: Theme.fontWeightMedium
                                        color: deviceItem.active ? deviceRow.contentColor : Theme.surfaceVariantText
                                        horizontalAlignment: I18n.isRtl ? Text.AlignLeft : Text.AlignRight
                                        Layout.preferredWidth: reservedWidth
                                        Layout.minimumWidth: reservedWidth
                                        Layout.alignment: Qt.AlignVCenter
                                    }

                                    DActionButton {
                                        visible: deviceItem.modelData.class !== "software"
                                        buttonSize: Theme.buttonHeightXS
                                        iconSize: Theme.iconSizeMedium
                                        iconName: "tune"
                                        backgroundColor: deviceItem.curveExpanded ? (deviceItem.active ? Theme.accentOnSelectedContainer : Theme.primary) : "transparent"
                                        iconColor: {
                                            if (deviceItem.curveExpanded)
                                                return deviceItem.active ? deviceItem.activeOnAccent : Theme.onPrimary;
                                            return deviceItem.active ? Theme.accentOnSelectedContainer : Theme.surfaceText;
                                        }
                                        tooltipText: I18n.tr("Curve", "noun, brightness response curve", true)
                                        Accessible.name: I18n.tr("Curve", "noun, brightness response curve", true)
                                        Accessible.checkable: true
                                        Accessible.checked: deviceItem.curveExpanded
                                        Layout.alignment: Qt.AlignVCenter
                                        onClicked: root.toggleCurveExpanded(deviceItem.deviceName)
                                    }

                                    CcPinChip {
                                        visible: root.showPins
                                        pinned: deviceItem.pinnedHere
                                        Layout.alignment: Qt.AlignVCenter
                                        onToggled: root.togglePinForDevice(deviceItem.deviceName)
                                    }
                                }

                                DSlider {
                                    id: deviceSlider

                                    width: parent.width
                                    size: ""
                                    fillColor: deviceItem.active ? Theme.accentOnSelectedContainer : Theme.primary
                                    fillTextColor: deviceItem.active ? deviceItem.activeOnAccent : Theme.onPrimary
                                    trackColor: deviceItem.active ? CcMetrics.rowColor : Theme.secondaryContainer
                                    minimum: {
                                        deviceItem.exponential;
                                        return BrightnessService.brightnessMinimum(deviceItem.modelData);
                                    }
                                    maximum: {
                                        deviceItem.exponential;
                                        return BrightnessService.brightnessMaximum(deviceItem.modelData);
                                    }
                                    unit: deviceItem.brightnessUnit
                                    showValue: true
                                    enabled: BrightnessService.brightnessAvailable
                                    Accessible.name: deviceItem.deviceTitle
                                    Accessible.description: deviceItem.deviceDetail
                                    onSliderValueChanged: newValue => BrightnessService.setBrightness(newValue, deviceItem.deviceName, true)

                                    Binding {
                                        target: deviceSlider
                                        property: "value"
                                        value: Math.round(deviceItem.deviceBrightness)
                                        restoreMode: Binding.RestoreNone
                                        when: !deviceSlider.isDragging
                                    }
                                }
                            }
                        }

                        CcToggleRow {
                            visible: deviceItem.curveExpanded && deviceItem.modelData.class !== "software"
                            text: I18n.tr("Exponential", "adjective, toggle for an exponential brightness curve per device")
                            checked: deviceItem.exponential
                            onToggled: checked => SessionData.setBrightnessExponential(deviceItem.deviceName, checked)
                        }

                        CcListRow {
                            visible: deviceItem.curveExpanded && deviceItem.exponential && deviceItem.modelData.class !== "software"
                            title: I18n.tr("Curve", "noun, brightness response curve", true)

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
