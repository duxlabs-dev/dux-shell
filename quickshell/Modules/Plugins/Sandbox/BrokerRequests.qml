pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import "../../../Common/PluginCompat.js" as PluginCompat
import "../../../Common/PluginGrants.js" as PluginGrants

// What a plugin asks of the shell's daemon by name, with DMSService.sendRequest(). The daemon
// answers whoever asks it anything, so only the methods in PluginCompat.REQUESTS get there, with
// the values that are checked here and no others.
QtObject {
    id: root

    // The SandboxWorker this works for.
    required property var session

    property var bucket: ({})
    property var weatherBucket: ({})
    property var fileBucket: ({})

    readonly property int maxFiles: 16
    readonly property int maxFileBytes: 256 * 1024 * 1024

    function _send(request, method, params) {
        request.hold();
        DMSService.sendRequest(method, params, response => {
            if (!request?.pending)
                return;
            if (response?.error) {
                request.fail(String(response.error));
                return;
            }
            // Nothing is an answer too: there is no such entry.
            const result = response?.result ?? null;
            const fitting = result === null ? null : PluginCompat.requestAnswer(method, result);
            if (result !== null && fitting === null)
                request.fail("the entry is too large");
            else
                request.reply({
                    result: fitting
                });
        }, 20000);
    }

    // Files the plugin has itself, put on the clipboard as files or as what is in one of them.
    function _copyFiles(request, method, params) {
        const contents = method === "clipboard.copyFileContents";
        const paths = !contents && Array.isArray(params?.filePaths) ? params.filePaths : [params?.filePath];
        // Not a list of files, which the daemon would open.
        if (contents && !(typeof params?.mimeType === "string" && /^(image\/[A-Za-z0-9.+-]{1,64}|text\/plain(;charset=utf-8)?)$/.test(params.mimeType))) {
            request.fail("not a type that can be copied");
            return;
        }
        if (params?.cut === true) {
            request.fail("a sandboxed plugin cannot cut files");
            return;
        }
        if (!session.open && !PluginGrants.clipboardAllowed(session.granted, "write")) {
            request.fail("no clipboard grant");
            return;
        }
        // Where the shell finds them.
        const files = paths.length > 0 && paths.length <= maxFiles ? paths.map(path => session.brokers[0].image(path)) : [null];
        if (files.some(file => !file || file.endsWith("/"))) {
            request.fail("not a file the plugin has");
            return;
        }
        if (!PluginGrants.takeToken(fileBucket, Date.now(), 30, 10)) {
            request.fail("too many clipboard requests");
            return;
        }
        if (!/^image\//.test(params.mimeType ?? "") && !session.copies(true)) {
            request.fail("not while it pastes");
            return;
        }
        const launch = session.launch;
        const roots = session.open ? ["/"] : [launch.home].concat(launch.readPaths ?? [], launch.writePaths ?? []).filter(Boolean);
        const names = files.map(file => file.substring(file.lastIndexOf("/") + 1));
        const command = PluginCompat.copyCommand(Paths.strip(Paths.cache) + "/plugin-clipboard", maxFileBytes, roots, files);
        request.hold();
        Proc.runCommand(null, command, (output, exitCode) => {
            if (!request?.pending)
                return;
            const dir = String(output ?? "").trim();
            if (exitCode !== 0 || !dir.startsWith("/")) {
                request.fail(exitCode === 3 ? "the file is too large" : "not a file the plugin has");
                return;
            }
            const copies = names.map((name, i) => dir + "/" + i + "/" + name);
            _send(request, method, contents ? {
                filePath: copies[0],
                mimeType: params.mimeType
            } : {
                filePaths: copies
            });
        }, 0, 25000);
    }

    // True if the request was one of this broker's, answered or held.
    function handle(request) {
        if (request.name !== "request")
            return false;
        const method = request.args?.method;
        const params = request.args?.params;
        if (typeof method !== "string" || PluginCompat.REQUESTS.indexOf(method) === -1) {
            request.fail("not available to a sandboxed plugin: " + session._text(method, 64));
            return true;
        }
        if (method === "clipboard.copy") {
            const error = session._copyText(params?.text, request, {
                result: {
                    success: true,
                    message: "copied to clipboard"
                }
            });
            if (error)
                request.fail(error);
            return true;
        }
        if (method === "clipboard.copyFile" || method === "clipboard.copyFileContents") {
            _copyFiles(request, method, params);
            return true;
        }
        const checked = PluginCompat.requestParams(method, params);
        if (!checked) {
            request.fail("not what " + method + " takes");
            return true;
        }
        const weather = method === "weather.get";
        if (!PluginGrants.takeToken(weather ? weatherBucket : bucket, Date.now(), weather ? 20 : 600, weather ? 20 : 60)) {
            request.fail("too many requests");
            return true;
        }
        // What an earlier entry holds was not looked at.
        if (method === "clipboard.copyEntry" && !session.copies(true)) {
            request.fail("not while it pastes");
            return true;
        }
        const allowed = PluginCompat.requestAllowed(method, {
            open: session.open,
            derived: session.derived,
            clipboardRead: PluginGrants.clipboardAllowed(session.granted, "read"),
            weather: PluginGrants.stateAllowed(session.granted, "weather")
        });
        if (allowed === "no")
            request.fail("the plugin may not do this");
        else if (allowed === "ask")
            session.ask(request, {
                permission: "clipboard_read"
            }, () => _send(request, method, checked), () => request.fail("no permission to read the clipboard"));
        else
            _send(request, method, checked);
        return true;
    }

    // True if the message was one of this broker's.
    function message(name, data) {
        return false;
    }
}
