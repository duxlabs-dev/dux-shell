pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Runtime
import qs.Services

// The shell's Proc for the plugins of a worker. A command may wait for the user to allow it,
// which is no part of its time, and is refused by never starting. It is run for the plugin
// that called, which the shell is told.
Singleton {
    id: root

    readonly property var log: Log.scoped("Proc")

    readonly property int noTimeout: -1
    readonly property string dmsBin: Quickshell.env("DMS_EXECUTABLE") || "dms"
    property int defaultDebounceMs: 50
    property int defaultTimeoutMs: 10000
    // Id -> the call that waits to be made: { timer, command, callback, timeout, owner, files }.
    property var _waiting: ({})
    // Id -> the last call made by it that is still running.
    property var _running: ({})
    property int _unnamed: 0

    function runCommand(id, command, callback, debounceMs, timeoutMs, owner) {
        const name = id ? "id:" + id : "call:" + ++_unnamed;
        const waiting = _waiting[name] ?? (_waiting[name] = {
                timer: wait.createObject(root, {
                    name: name
                })
            });
        Object.assign(waiting, {
            command: command,
            callback: callback,
            timeout: typeof timeoutMs === "number" ? timeoutMs : defaultTimeoutMs,
            owner: owner,
            files: Bridge.files()
        });
        waiting.timer.interval = typeof debounceMs === "number" && debounceMs >= 0 ? debounceMs : defaultDebounceMs;
        waiting.timer.restart();
    }

    function release(id) {
        const name = "id:" + id;
        if (_running[name])
            _running[name].callback = null;
        if (!_waiting[name])
            return;
        _waiting[name].timer.destroy();
        delete _waiting[name];
    }

    function _launch(name) {
        const call = _waiting[name];
        if (!call)
            return;
        delete _waiting[name];
        call.timer.destroy();
        if (!call.command || (call.owner && !Qt.isQtObject(call.owner)))
            return;
        _running[name] = call;
        runner.createObject(root, {
            name: name,
            command: call.command,
            callers: call.files,
            call: call
        }).running = true;
    }

    Component {
        id: wait

        Timer {
            required property string name

            onTriggered: root._launch(name)
        }
    }

    Component {
        id: runner

        Process {
            id: process

            property list<string> callers
            property string name
            property var call
            property bool ran: false
            property int code: -1
            property int left: 3
            property bool done: false

            function part() {
                if (--left === 0)
                    finish(code);
            }

            function finish(exitCode) {
                if (done)
                    return;
                done = true;
                deadline.stop();
                if (root._running[name] === call)
                    delete root._running[name];
                const live = !call.owner || Qt.isQtObject(call.owner);
                try {
                    if (live && typeof call.callback === "function")
                        call.callback(out.text ?? "", exitCode);
                } catch (e) {
                    root.log.warn("runCommand callback error for command:", call.command, "Error:", e);
                }
                destroy();
            }

            stdout: StdioCollector {
                id: out
                onStreamFinished: process.part()
            }
            stderr: StdioCollector {
                onStreamFinished: process.part()
            }

            onStarted: {
                ran = true;
                if (call.timeout !== root.noTimeout)
                    deadline.start();
            }
            onExited: exitCode => {
                code = exitCode;
                part();
            }
            onRunningChanged: {
                if (!running && !ran)
                    finish(-1);
            }

            property Timer deadline: Timer {
                interval: Math.max(0, process.call?.timeout ?? 0)
                onTriggered: {
                    process.running = false;
                    process.finish(124);
                }
            }
        }
    }
}
