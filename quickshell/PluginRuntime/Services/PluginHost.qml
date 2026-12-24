pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// What a plugin whose manifest lists grants can ask of the shell by their names. Such a
// plugin has a worker to itself, and the shell refuses what its manifest does not list.
Singleton {
    readonly property string pluginId: Bridge.soleId
    readonly property string pluginDir: Bridge.plugins[pluginId]?.dir ?? ""
    // A directory of the plugin's own that it can write to.
    readonly property string dataDir: Bridge.plugins[pluginId]?.dataDir ?? ""

    // Runs the exec grant `id` on the host. `args` fills the grant's placeholders.
    // callback(result, error): result is { exitCode, stdout, stderr, timedOut }.
    function exec(id, args, callback) {
        Bridge.call("exec", {
            id: id,
            args: args ?? {}
        }, callback);
    }

    // Needs the clipboard write grant.
    function copy(text, callback) {
        Bridge.call("clipboard.copy", {
            text: String(text ?? "")
        }, callback);
    }

    // An https request to a host of the network grant, made by the shell.
    // options: { method, headers, body }. callback(result, error): result is { status, body }.
    function fetch(url, options, callback) {
        Bridge.call("fetch", {
            url: url,
            method: options?.method ?? "GET",
            headers: options?.headers ?? {},
            body: options?.body ?? "",
            files: Bridge.files()
        }, callback);
    }
}
