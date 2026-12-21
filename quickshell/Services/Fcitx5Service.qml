pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.Common

Singleton {
    id: root

    property int consumers: 0
    readonly property bool active: consumers > 0

    // No D-Bus event to check for IME changes, so use the system tray item to check
    readonly property var fcitxItem: findItem(SystemTray.items.values)
    readonly property bool capable: DMSService.isConnected && (DMSService.capabilities?.includes("fcitx5") ?? false)
    readonly property bool available: fcitxItem !== null
    readonly property bool configurable: capable && (DMSService.capabilities?.includes("fcitx5.running") ?? false)
    property string currentIM: ""
    readonly property string currentIMLabel: displayName(fcitxItem ? fcitxItem.tooltipTitle : "", currentIM)
    readonly property string currentIMShort: shortName(currentIM)
    readonly property string currentIMIcon: TrayMenuManager.iconSourceFor(fcitxItem)
    readonly property string trayIdentity: trayIdentityOf(fcitxItem)

    onTrayIdentityChanged: {
        if (active && configurable)
            resolveTimer.restart();
    }

    onConfigurableChanged: {
        if (active && configurable)
            resolveTimer.restart();
    }

    onActiveChanged: {
        if (active && configurable)
            resolveTimer.restart();
    }

    Timer {
        id: resolveTimer

        interval: Timing.debounceShort
        repeat: false
        onTriggered: root.resolve()
    }

    function findItem(items) {
        return items.find(item => item?.id === "Fcitx") ?? null;
    }

    function trayIdentityOf(item) {
        return item ? item.icon + "\u0000" + item.tooltipTitle : "";
    }

    // Keyboard variants are like "Keyboard - English (US) - English (US, intl.)", only use the part after " - "
    function displayName(tooltipTitle, rawName) {
        const title = String(tooltipTitle ?? "").trim();
        if (title === "" || title === "Input Method")
            return rawName;
        const separator = title.lastIndexOf(" - ");
        return separator > 0 ? title.slice(separator + 3) : title;
    }

    // "keyboard-us-intl" -> "us-intl"; non-keyboard IMs keep their name
    function shortName(rawName) {
        const name = String(rawName ?? "");
        return name.startsWith("keyboard-") ? name.slice(9) : name;
    }

    function request(method, params, callback, quiet) {
        DMSService.sendRequest("fcitx5." + method, params, response => {
            const error = response?.error ?? "";
            if (error && !quiet)
                ToastService.showError(error);
            if (callback)
                callback(response?.result ?? null, error);
        });
    }

    function getConfig(uri, callback) {
        request("getConfig", {
            "uri": uri
        }, (result, error) => {
            if (!error)
                callback(result);
        });
    }

    function setConfig(uri, tree, reload) {
        request("setConfig", {
            "uri": uri,
            "value": tree
        }, reload);
    }

    function resolve() {
        if (!active || !configurable)
            return;
        request("currentIM", {}, (result, error) => {
            const name = String(result?.name ?? "").trim();
            if (name !== "")
                root.currentIM = name;
        }, true);
    }
}
