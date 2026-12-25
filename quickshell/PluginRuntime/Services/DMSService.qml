pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Runtime

// The shell's DMSService as a sandboxed plugin sees it. Of what the daemon does, a plugin
// gets D-Bus, for the services its dbus grants name, and the requests in the shell's
// PluginCompat.REQUESTS; the shell makes each call for it.
Singleton {
    id: root

    readonly property var d: Bridge.shared.DMSService ?? ({})
    readonly property bool isConnected: d.isConnected ?? false
    readonly property bool subscribeConnected: d.subscribeConnected ?? false
    readonly property var capabilities: d.capabilities ?? []
    readonly property int apiVersion: d.apiVersion ?? 0

    // The shell's own signals, so that a plugin's handler for one finds it. The ones a state
    // grant passes on are emitted here as the shell emits them.
    signal pluginsListReceived(var plugins)
    signal installedPluginsReceived(var plugins)
    signal searchResultsReceived(var plugins)
    signal themesListReceived(var themes)
    signal installedThemesReceived(var themes)
    signal themeSearchResultsReceived(var themes)
    signal operationSuccess(string message)
    signal operationError(string error)
    signal connectionStateChanged
    signal networkStateUpdate(var data)
    signal cupsStateUpdate(var data)
    signal loginctlStateUpdate(var data)
    signal capabilitiesReceived
    signal credentialsRequest(var data)
    signal credentialsClosedEvent(var data)
    signal bluetoothPairingRequest(var data)
    signal mprisCommandReceived(string command)
    signal brightnessStateUpdate(var data)
    signal brightnessDeviceUpdate(var device)
    signal wlrOutputStateUpdate(var data)
    signal evdevStateUpdate(var data)
    signal rfkillStateUpdate(var data)
    signal gammaStateUpdate(var data)
    signal themeAutoStateUpdate(var data)
    signal wallpaperCycleUpdate(var data)
    signal openUrlRequested(string url)
    signal appPickerRequested(var data)
    signal screensaverStateUpdate(var data)
    signal freedesktopStateUpdate(var data)
    signal clipboardStateUpdate(var data)
    signal locationStateUpdate(var data)
    signal sysupdateStateUpdate(var data)
    signal tailscaleStateUpdate(var data)
    signal firewallStateUpdate(var data)
    signal wellbeingStateUpdate(var data)
    signal globalShortcutsStateUpdate(var data)
    signal filesEvent(var data)
    signal dbusSignalReceived(string subscriptionId, var data)

    onIsConnectedChanged: connectionStateChanged()

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "dbus.signal")
                root.dbusSignalReceived(data.subscriptionId ?? "", data.data);
            else if (name === "shared.signal" && data.service === "DMSService" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }

    property int _lastRequest: 0
    // Request id -> who waits for its answer.
    property var _waiting: ({})

    // The answer may wait for the user, which is no part of `timeoutMs`: the shell gives up on
    // the daemon by itself.
    function sendRequest(method, params, callback, timeoutMs) {
        const id = ++_lastRequest;
        const files = Bridge.files();
        if (callback)
            _waiting[id] = callback;
        const ask = (values, done) => Bridge.call("request", {
                files: files,
                method: String(method),
                params: values ?? {}
            }, (response, error) => {
                const waiting = _waiting[id];
                delete _waiting[id];
                done?.();
                waiting?.(error ? {
                    error: error
                } : (response ?? {}));
            });
        if (method === "clipboard.copyFile" || method === "clipboard.copyFileContents")
            _withFiles(params, id, ask);
        else
            ask(params);
        return id;
    }

    function cancelRequest(id) {
        delete _waiting[id];
    }

    // The shell sees nothing of the worker's /tmp: a file in it is put where it does until the
    // shell has taken it. ask(params, done).
    function _withFiles(params, id, ask) {
        const list = Array.isArray(params?.filePaths) ? params.filePaths : [params?.filePath];
        const apart = list.filter(path => typeof path === "string" && path.startsWith("/tmp/"));
        if (apart.length === 0) {
            ask(params);
            return;
        }
        const dir = Paths.strip(Paths.cache) + "/clipboard-files-" + id;
        const moved = path => apart.indexOf(path) === -1 ? path : dir + "/" + path.substring(path.lastIndexOf("/") + 1);
        Proc.runCommand(null, ["sh", "-c", "d=$1; shift; mkdir -p -- \"$d\" && cp -- \"$@\" \"$d/\"", "copy", dir].concat(apart), () => {
            ask(Array.isArray(params.filePaths) ? Object.assign({}, params, {
                filePaths: list.map(moved)
            }) : Object.assign({}, params, {
                filePath: moved(params.filePath)
            }), () => Quickshell.execDetached(["rm", "-rf", "--", dir]));
        }, 0);
    }

    // The answer comes as it does from the daemon: { result } or { error }.
    function _dbus(what, args, callback) {
        Bridge.call("dbus." + what, Object.assign({
            files: Bridge.files()
        }, args), (response, error) => {
            if (callback)
                callback(error ? {
                    error: error
                } : (response ?? {}));
        });
    }

    function dbusCall(bus, dest, path, iface, method, args, callback) {
        _dbus("call", {
            bus: bus,
            dest: dest,
            path: path,
            interface: iface,
            method: method,
            args: args || []
        }, callback);
    }

    function dbusGetProperty(bus, dest, path, iface, property, callback) {
        _dbus("getProperty", {
            bus: bus,
            dest: dest,
            path: path,
            interface: iface,
            property: property
        }, callback);
    }

    function dbusSetProperty(bus, dest, path, iface, property, value, callback) {
        _dbus("setProperty", {
            bus: bus,
            dest: dest,
            path: path,
            interface: iface,
            property: property,
            value: value
        }, callback);
    }

    function dbusGetAllProperties(bus, dest, path, iface, callback) {
        _dbus("getAllProperties", {
            bus: bus,
            dest: dest,
            path: path,
            interface: iface
        }, callback);
    }

    function dbusIntrospect(bus, dest, path, callback) {
        _dbus("introspect", {
            bus: bus,
            dest: dest,
            path: path || "/"
        }, callback);
    }

    function dbusListNames(bus, callback) {
        _dbus("listNames", {
            bus: bus
        }, callback);
    }

    function dbusSubscribe(bus, sender, path, iface, member, callback) {
        _dbus("subscribe", {
            bus: bus,
            sender: sender || "",
            path: path || "",
            interface: iface || "",
            member: member || ""
        }, callback);
    }

    function dbusUnsubscribe(subscriptionId, callback) {
        _dbus("unsubscribe", {
            subscriptionId: subscriptionId
        }, callback);
    }
}
