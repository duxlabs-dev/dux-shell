import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common

// Makes room for files the user chose, which the shell then puts there, and tells the shell when
// the plugin has written one it was given to save to.
QtObject {
    id: root

    // Path -> what watches it.
    property var _watched: ({})

    // { id, saving, batch, paths }
    function take(pick) {
        const folders = pick.paths.map(path => path.substring(0, path.lastIndexOf("/")) || "/");
        Proc.runCommand(null, ["mkdir", "-p", "--"].concat(folders), (output, exitCode) => {
            if (exitCode !== 0) {
                _ready(pick, false);
                return;
            }
            if (!pick.saving) {
                _fetch(pick, 0);
                return;
            }
            pick.paths.forEach((path, i) => {
                _watched[path]?.destroy();
                _watched[path] = watcher.createObject(root, {
                    path: path,
                    name: pick.id + "/" + i
                });
            });
            _ready(pick, true);
        }, 0, Proc.noTimeout);
    }

    // What was to be saved elsewhere stays for a month, as the only copy if that failed.
    Component.onCompleted: Quickshell.execDetached(["sh", "-c", '[ ! -d "$HOME/.saved" ] || find "$HOME/.saved" -mindepth 1 -mtime +30 -delete'])

    function _fetch(pick, first) {
        if (first >= pick.paths.length)
            _ready(pick, true);
        else
            Proc.runCommand(null, ["dms", "picked", pick.id, String(first)], (output, exitCode) => {
                if (exitCode === 0)
                    _fetch(pick, first + pick.batch);
                else
                    _ready(pick, false);
            }, 0, Proc.noTimeout);
    }

    function _ready(pick, there) {
        Bridge.call("pick.ready", {
            id: pick.id,
            there: there
        });
    }

    readonly property Component watcher: Component {
        FileView {
            id: view

            required property string name

            preload: false
            printErrors: false
            watchChanges: true
            onFileChanged: written.restart()

            // Once it is all there.
            readonly property Timer written: Timer {
                interval: 300
                onTriggered: Proc.runCommand(null, ["dms", "saved", view.name], (output, exitCode) => {
                    if (exitCode !== 0)
                        Bridge.call("pick.unsaved", {
                            name: view.name
                        });
                }, 0, Proc.noTimeout)
            }
        }
    }
}
