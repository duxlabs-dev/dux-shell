pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's PopoutService as a plugin sees it from its sandbox: the calls that open, close
// and toggle the shell's own popouts and modals, which the shell carries out. None of the
// popouts themselves are here.
Singleton {
    id: root

    function _call(name, args) {
        Bridge.call("popout.call", {
            name: name,
            args: args
        });
    }

    // Where a popout opens is given by the bar widget that asked: the shell hands those values
    // to a pill's click action and takes them back here. A screen crosses as its name.
    function _at(name, x, y, width, section, screen, tab) {
        const args = Number.isFinite(x) && Number.isFinite(y) && Number.isFinite(width) ? [x, y, width, String(section ?? ""), typeof screen === "string" ? screen : String(screen?.name ?? "")] : [];
        _call(name, tab === undefined ? args : [tab].concat(args));
    }

    readonly property var d: Bridge.shared.PopoutService ?? ({})
    readonly property bool islandControlCenterOpen: d.islandControlCenterOpen ?? false
    readonly property Popout controlCenterPopout: Popout {
        name: "controlCenterPopout"
        shown: root.d.controlCenterShown ?? false
        closing: root.d.controlCenterClosing ?? false
        onOpenAsked: root.openControlCenter()
        onCloseAsked: root.closeControlCenter()
    }
    readonly property QtObject controlCenterLoader: QtObject {
        property bool active: true
        readonly property var item: root.controlCenterPopout
    }
    readonly property PlacedPopout batteryPopout: PlacedPopout {
        name: "batteryPopout"
        shown: root.d.batteryShown ?? false
        onAsked: (what, at) => root[what + "Battery"](...at)
    }
    readonly property QtObject batteryPopoutLoader: QtObject {
        property bool active: true
        readonly property var item: root.batteryPopout
    }
    readonly property PlacedPopout processListPopout: PlacedPopout {
        name: "processListPopout"
        shown: root.d.processListShown ?? false
        onAsked: (what, at) => root[what + "ProcessList"](...at)
    }
    readonly property QtObject processListPopoutLoader: QtObject {
        property bool active: true
        readonly property var item: root.processListPopout
    }
    readonly property Popout dankDashPopout: Popout {
        property bool dashVisible: false

        onShownChanged: dashVisible = shown
        onDashVisibleChanged: {
            if (shown && !dashVisible)
                root.closeDankDash();
        }
        name: "dankDashPopout"
        shown: root.d.dashShown ?? false
        closing: root.d.dashClosing ?? false
        onOpenAsked: root.openDankDash()
        onCloseAsked: root.closeDankDash()

        function requestTab(tab) {
            root.openDankDash(tab);
        }
    }
    readonly property QtObject settingsModal: QtObject {
        function show() {
            root.openSettings();
        }

        function hide() {
            root.closeSettings();
        }

        function toggle() {
            root.toggleSettings();
        }

        function openPluginSettings(pluginId) {
            root.openSettingsWithTab("plugin:" + pluginId);
        }
    }

    // One of the shell's popouts, as far as a plugin gets to know of it: whether it is open.
    component Popout: QtObject {
        id: popout

        required property string name
        property bool shown: false
        property bool closing: false
        readonly property bool shouldBeVisible: shown
        readonly property bool isClosing: closing
        readonly property bool anyModalOpen: false
        readonly property var contentWindow: null
        readonly property var transientSurfaceTracker: null
        property var customKeyboardFocus: null

        signal openAsked
        signal closeAsked

        function open() {
            openAsked();
        }

        function close() {
            closeAsked();
        }

        function toggle() {
            if (shouldBeVisible)
                close();
            else
                open();
        }

        // Without the animation, for what must not see it.
        function instantClose() {
            root._call(name, []);
        }
    }

    // One that a plugin places before it opens it.
    component PlacedPopout: Popout {
        id: placed

        property var at: []
        property var screen: null
        property string triggerSection: ""

        signal asked(string what, var at)

        onOpenAsked: asked("open", at)
        onCloseAsked: asked("close", [])

        function setBarContext(position, bottomGap) {
        }

        function setTriggerPosition(x, y, width, section, targetScreen) {
            screen = targetScreen;
            triggerSection = String(section ?? "");
            at = [x, y, width, section, targetScreen];
        }
    }

    function closeIslandActivity(activityId) {
        if (activityId === "controlcenter")
            closeControlCenter();
        return false;
    }

    function openControlCenter(x, y, width, section, screen) {
        _at("openControlCenter", x, y, width, section, screen);
    }

    function toggleControlCenter(x, y, width, section, screen) {
        _at("toggleControlCenter", x, y, width, section, screen);
    }

    function closeControlCenter() {
        _call("closeControlCenter", []);
    }

    function openNotificationCenter(x, y, width, section, screen) {
        _at("openNotificationCenter", x, y, width, section, screen);
    }

    function toggleNotificationCenter(x, y, width, section, screen) {
        _at("toggleNotificationCenter", x, y, width, section, screen);
    }

    function closeNotificationCenter() {
        _call("closeNotificationCenter", []);
    }

    function openAppDrawer(x, y, width, section, screen) {
        _at("openAppDrawer", x, y, width, section, screen);
    }

    function toggleAppDrawer(x, y, width, section, screen) {
        _at("toggleAppDrawer", x, y, width, section, screen);
    }

    function closeAppDrawer() {
        _call("closeAppDrawer", []);
    }

    function openProcessList(x, y, width, section, screen) {
        _at("openProcessList", x, y, width, section, screen);
    }

    function toggleProcessList(x, y, width, section, screen) {
        _at("toggleProcessList", x, y, width, section, screen);
    }

    function closeProcessList() {
        _call("closeProcessList", []);
    }

    function openBattery(x, y, width, section, screen) {
        _at("openBattery", x, y, width, section, screen);
    }

    function toggleBattery(x, y, width, section, screen) {
        _at("toggleBattery", x, y, width, section, screen);
    }

    function closeBattery() {
        _call("closeBattery", []);
    }

    function openVpn(x, y, width, section, screen) {
        _at("openVpn", x, y, width, section, screen);
    }

    function toggleVpn(x, y, width, section, screen) {
        _at("toggleVpn", x, y, width, section, screen);
    }

    function closeVpn() {
        _call("closeVpn", []);
    }

    function openSystemUpdate(x, y, width, section, screen) {
        _at("openSystemUpdate", x, y, width, section, screen);
    }

    function toggleSystemUpdate(x, y, width, section, screen) {
        _at("toggleSystemUpdate", x, y, width, section, screen);
    }

    function closeSystemUpdate() {
        _call("closeSystemUpdate", []);
    }

    function openDankDash(tab, x, y, width, section, screen) {
        _at("openDankDash", x, y, width, section, screen, tab);
    }

    function toggleDankDash(tab, x, y, width, section, screen) {
        _at("toggleDankDash", x, y, width, section, screen, tab);
    }

    function closeDankDash() {
        _call("closeDankDash", []);
    }

    function openSettings() {
        _call("openSettings", []);
    }

    function openSettingsWithTab(tabName) {
        _call("openSettingsWithTab", [String(tabName ?? "")]);
    }

    function focusOrToggleSettingsWithTab(tabName) {
        _call("focusOrToggleSettingsWithTab", [String(tabName ?? "")]);
    }

    function openSwitchUser() {
        _call("openSwitchUser", []);
    }

    function openDankLauncherV2WithQuery(query) {
        _call("openDankLauncherV2WithQuery", [String(query ?? "")]);
    }

    function toggleDankLauncherV2WithQuery(query) {
        _call("toggleDankLauncherV2WithQuery", [String(query ?? "")]);
    }

    function closeSettings() {
        _call("closeSettings", []);
    }

    function toggleSettings() {
        _call("toggleSettings", []);
    }

    function openClipboardHistory() {
        _call("openClipboardHistory", []);
    }

    function closeClipboardHistory() {
        _call("closeClipboardHistory", []);
    }

    function toggleClipboardHistory() {
        _call("toggleClipboardHistory", []);
    }

    function openDankLauncherV2() {
        _call("openDankLauncherV2", []);
    }

    function closeDankLauncherV2() {
        _call("closeDankLauncherV2", []);
    }

    function toggleDankLauncherV2() {
        _call("toggleDankLauncherV2", []);
    }

    function openSpotlightBar() {
        _call("openSpotlightBar", []);
    }

    function closeSpotlightBar() {
        _call("closeSpotlightBar", []);
    }

    function toggleSpotlightBar() {
        _call("toggleSpotlightBar", []);
    }

    function openPowerMenu() {
        _call("openPowerMenu", []);
    }

    function closePowerMenu() {
        _call("closePowerMenu", []);
    }

    function togglePowerMenu() {
        _call("togglePowerMenu", []);
    }

    function showProcessListModal() {
        _call("showProcessListModal", []);
    }

    function hideProcessListModal() {
        _call("hideProcessListModal", []);
    }

    function toggleProcessListModal() {
        _call("toggleProcessListModal", []);
    }

    function showNotificationModal() {
        _call("showNotificationModal", []);
    }

    function hideNotificationModal() {
        _call("hideNotificationModal", []);
    }

    function showNetworkInfoModal() {
        _call("showNetworkInfoModal", []);
    }

    function hideNetworkInfoModal() {
        _call("hideNetworkInfoModal", []);
    }

    function hideWifiPasswordModal() {
        _call("hideWifiPasswordModal", []);
    }

    function openNotepad() {
        _call("openNotepad", []);
    }

    function closeNotepad() {
        _call("closeNotepad", []);
    }

    function toggleNotepad() {
        _call("toggleNotepad", []);
    }

    function showKeybindsModal() {
        _call("showKeybindsModal", []);
    }

    function showWifiPasswordModal(ssid) {
        _call("showWifiPasswordModal", [String(ssid ?? "")]);
    }

    function showColorPicker() {
        colorPickerModal.show();
    }

    function hideColorPicker() {
        colorPickerModal.hide();
    }

    // The shell's color picker. The shell shows it and answers with the color that was picked.
    readonly property QtObject colorPickerModal: QtObject {
        id: picker

        property string pickerTitle: ""
        property color selectedColor: "#000000"
        property var onColorSelectedCallback: null
        property int asked: 0

        signal colorSelected(color selectedColor)

        function show(overlayLayer) {
            const ticket = ++asked;
            Bridge.call("pick.color", {
                color: selectedColor.toString(),
                title: pickerTitle
            }, (result, error) => {
                // A later show() took this one's place.
                if (ticket !== picker.asked)
                    return;
                const callback = picker.onColorSelectedCallback;
                picker.onColorSelectedCallback = null;
                if (error || typeof result?.color !== "string")
                    return;
                picker.selectedColor = result.color;
                picker.colorSelected(picker.selectedColor);
                if (typeof callback === "function")
                    callback(picker.selectedColor);
            });
        }

        function hide() {
            Bridge.call("pick.cancel", null);
        }

        function close() {
            hide();
        }

        function toggle() {
            show();
        }
    }
}
