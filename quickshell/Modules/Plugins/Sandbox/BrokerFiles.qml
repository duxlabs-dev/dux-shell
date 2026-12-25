pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import "../../../Common/PluginGrants.js" as PluginGrants
import "../../../Common/PluginShared.js" as PluginShared

// The files the user chose for a plugin. The worker's file system is made when it starts, so a
// file chosen later is copied to where the plugin is told it is, before it is told. What the
// plugin writes to a file it was given to save to is copied to the user's.
QtObject {
    id: root

    // The SandboxWorker this works for.
    required property var session

    // Not a number an earlier worker had, whose files may still be there.
    property int _count: Math.floor(Date.now() / 1000)
    property var _told: ({})
    // Number of a choice -> { files: [{ from, to }], done }, while the worker makes room for it.
    property var _coming: ({})
    // The same -> { from, to } of a file to save to, for as long as the worker runs.
    property var _saves: ({})
    // If a file that was chosen to save to is still waited for.
    property bool _saving: false

    // If the worker is needed for a file the user chose.
    readonly property bool busy: _saving || Object.keys(_coming).length > 0

    // done(paths): what the plugin may be told of `paths`, once it can use them. What reaches more
    // than a file does is asked about first, and left out if the user refuses it.
    function give(request, paths, saving, done) {
        const asker = session.derived && !session.open ? session._asker(request.args) : "";
        const chosen = paths.slice(0, PluginService.mostChosen);
        if (!asker) {
            done(chosen);
            return;
        }
        request.hold();
        PluginService.lookAtChosen(asker, chosen, saving, files => _ask(request, files, () => _give(request, asker, files, saving, done)));
    }

    function _ask(request, files, then) {
        if (!request.pending)
            return;
        const next = files.findIndex(file => file.ask);
        if (next === -1) {
            then();
            return;
        }
        session.ask(request, {
            permission: files[next].permission
        }, () => {
            files[next].ask = false;
            files[next].asked = true;
            _ask(request, files, then);
        }, () => {
            files.splice(next, 1);
            _ask(request, files, then);
        });
    }

    function _give(request, asker, files, saving, done) {
        const launch = session.launch;
        const plan = PluginShared.chosenPlan(files, saving, PluginSandboxService.home, launch.readPaths, launch.writePaths, ++_count);
        if (!saving)
            PluginService.allowChosen(asker, files.filter(file => !file.asked).map(file => file.permission), plan.late);
        const answer = there => {
            if (!there)
                ToastService.showError(saving ? I18n.tr("%1 cannot save a file there", "error message, %1 is a plugin name").arg(session.pluginName) : I18n.tr("%1 cannot open what you chose", "error message, %1 is a plugin name").arg(session.pluginName));
            if (request.pending)
                done(there ? plan.paths : []);
        };
        if (plan.files.length === 0) {
            answer(plan.paths.length > 0 || files.length === 0);
            return;
        }
        const id = String(_count);
        if (saving) {
            plan.files.forEach((file, i) => _saves[id + "/" + i] = file);
            _saving = true;
            unsaved.restart();
        }
        _coming = Object.assign({}, _coming, {
            [id]: {
                files: saving ? [] : plan.files,
                done: answer
            }
        });
        session.send("picked", {
            id: id,
            saving: saving,
            batch: PluginShared.MOST_FILES,
            paths: plan.files.map(file => saving ? file.from : file.to)
        });
        late.createObject(root, {
            pick: id
        });
    }

    function _come(id, there) {
        const coming = Object.assign({}, _coming);
        const pick = coming[id];
        delete coming[id];
        _coming = coming;
        pick?.done(there);
    }

    // Runs what the worker says it is ready for: "dms picked <choice> <first file>" for files to
    // come, and "dms saved <choice>/<file>" for one that was written. True if it was one of those.
    function carry(request, command) {
        if (command[0] !== "dms" || (command[1] !== "picked" && command[1] !== "saved"))
            return false;
        const picked = command[1] === "picked";
        const first = Number(command[3]);
        const files = picked ? (_coming[command[2]]?.files ?? []).slice(first, first + PluginShared.MOST_FILES) : [_saves[command[2]]].filter(Boolean);
        if (files.length === 0) {
            request.fail("not a file the user chose");
            return true;
        }
        const run = picked ? PluginShared.givesFiles(files) : PluginShared.savesFile(files[0]);
        session._spawn(request, run.command, ({}), "", 0, false, true, run.files);
        if (!picked && request.pending)
            request.pendingChanged.connect(() => root._saving = false);
        return true;
    }

    function handle(request) {
        if (request.name === "pick.ready") {
            request.reply();
            _come(String(request.args?.id), request.args?.there === true);
            return true;
        }
        if (request.name !== "pick.unsaved")
            return false;
        request.reply();
        const file = _saves[String(request.args?.name)];
        if (!file || !PluginGrants.takeToken(_told, Date.now(), 6, 2))
            return true;
        const home = PluginSandboxService.home;
        ToastService.showError(I18n.tr("%1 could not save %2", "error message, %1 is a plugin name, %2 is a file").arg(session.pluginName).arg(file.to), file.from.startsWith(home + "/") && session.launch.home ? I18n.tr("What it wrote is still in %1", "error details, %1 is a file").arg(session.launch.home + file.from.substring(home.length)) : "");
        return true;
    }

    // True if the message was one of this broker's.
    function message(name, data) {
        return false;
    }

    // A worker that says nothing does not keep the plugin waiting.
    readonly property Component late: Component {
        Timer {
            required property string pick

            interval: 60000
            running: true
            onTriggered: {
                root._come(pick, false);
                destroy();
            }
        }
    }

    // Nor does one that never writes the file it was given.
    readonly property Timer unsaved: Timer {
        interval: 60000
        onTriggered: root._saving = false
    }

    readonly property Connections stopped: Connections {
        target: root.session.sandbox

        function onRunningChanged() {
            if (root.session.sandbox.running)
                return;
            root._coming = ({});
            root._saves = ({});
            root._saving = false;
        }
    }
}
