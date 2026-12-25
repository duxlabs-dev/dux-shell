pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import qs.Modals.FileBrowser
import "../../../Common/PluginGrants.js" as PluginGrants

// What a plugin asks the shell to show: a file or a color for the user to pick, and the shell's
// own popouts and modals. The plugin gets the answer and nothing of what was on screen.
QtObject {
    id: root

    // The SandboxSession this works for.
    required property var session

    // The one chooser the plugin has open: { request, modal, saving } for a file, { request, ticket }
    // for a color.
    property var filePick: null
    property var colorPick: null
    property int tickets: 0
    property var pickBucket: ({})
    property var popoutBucket: ({})

    // PopoutService functions a plugin may call, by what they take: "at" a bar position,
    // "tab" a dash tab and a bar position, "text" one string, "" nothing.
    readonly property var popoutCalls: ({
            openControlCenter: "at",
            toggleControlCenter: "at",
            closeControlCenter: "",
            openNotificationCenter: "at",
            toggleNotificationCenter: "at",
            closeNotificationCenter: "",
            openAppDrawer: "at",
            toggleAppDrawer: "at",
            closeAppDrawer: "",
            openProcessList: "at",
            toggleProcessList: "at",
            closeProcessList: "",
            openBattery: "at",
            toggleBattery: "at",
            closeBattery: "",
            openVpn: "at",
            toggleVpn: "at",
            closeVpn: "",
            openSystemUpdate: "at",
            toggleSystemUpdate: "at",
            closeSystemUpdate: "",
            openDankDash: "tab",
            toggleDankDash: "tab",
            closeDankDash: "",
            openSettings: "",
            openSettingsWithTab: "text",
            focusOrToggleSettingsWithTab: "text",
            openSwitchUser: "",
            openDankLauncherV2WithQuery: "text",
            toggleDankLauncherV2WithQuery: "text",
            closeSettings: "",
            toggleSettings: "",
            openClipboardHistory: "",
            closeClipboardHistory: "",
            toggleClipboardHistory: "",
            openDankLauncherV2: "",
            closeDankLauncherV2: "",
            toggleDankLauncherV2: "",
            openSpotlightBar: "",
            closeSpotlightBar: "",
            toggleSpotlightBar: "",
            openPowerMenu: "",
            closePowerMenu: "",
            togglePowerMenu: "",
            showProcessListModal: "",
            hideProcessListModal: "",
            toggleProcessListModal: "",
            showNotificationModal: "",
            hideNotificationModal: "",
            showNetworkInfoModal: "",
            hideNetworkInfoModal: "",
            showWifiPasswordModal: "text",
            hideWifiPasswordModal: "",
            openNotepad: "",
            closeNotepad: "",
            toggleNotepad: "",
            showKeybindsModal: "",
            controlCenterPopout: "instant",
            dankDashPopout: "instant",
            batteryPopout: "instant",
            processListPopout: "instant"
        })

    readonly property Component browser: Component {
        FileBrowserSurfaceModal {}
    }

    readonly property Connections sandboxWatcher: Connections {
        target: root.session.sandbox

        function onRunningChanged() {
            if (!root.session.sandbox.running)
                root.cancel();
        }
    }

    // The picker drops its callback when it closes without a color, and takes another when
    // something else asks it for one.
    readonly property Connections pickerWatcher: Connections {
        target: root.colorPick ? PopoutService.colorPickerModal : null

        function onOnColorSelectedCallbackChanged() {
            const pick = root.colorPick;
            if (!pick || PopoutService.colorPickerModal.onColorSelectedCallback?.ticket === pick.ticket)
                return;
            root.colorPick = null;
            if (pick.request.pending)
                pick.request.fail("cancelled");
        }
    }

    function _title(text) {
        const asked = typeof text === "string" ? text.slice(0, 80) : "";
        return asked ? session.pluginName + ": " + asked : session.pluginName;
    }

    function _settleFile(paths) {
        const pick = filePick;
        if (!pick)
            return;
        filePick = null;
        pick.modal?.destroy(1000);
        if (!pick.request.pending)
            return;
        const answer = given => given.length > 0 ? pick.request.reply({
                paths: given
            }) : pick.request.fail("cancelled");
        if (paths && paths.length > 0)
            session.chosen.give(pick.request, paths.map(path => String(path).replace(/^file:\/\//, "")), pick.saving, answer);
        else
            answer([]);
    }

    function _pickFile(request) {
        if (filePick || !PluginGrants.takeToken(pickBucket, Date.now(), 12, 4)) {
            request.fail("a chooser is already open");
            return;
        }
        const args = request.args ?? {};
        const filters = Array.isArray(args.filters) ? args.filters.filter(filter => typeof filter === "string" && /^[*.A-Za-z0-9_-]{1,32}$/.test(filter)).slice(0, 32) : [];
        const name = typeof args.defaultName === "string" && !args.defaultName.includes("/") ? args.defaultName.slice(0, 255) : "";
        const saving = args.mode === "save";
        const start = PluginGrants.isCleanPath(args.startPath) ? args.startPath : "";
        request.hold();
        filePick = {
            request: request,
            modal: null,
            saving: saving
        };
        // It opens in a folder, with no file chosen already.
        PluginSandboxService.lookAt(start ? [start] : [], found => {
            if (filePick?.request === request)
                _browse(args, filters, name, found[start]?.folder === false && !saving ? start.substring(0, start.lastIndexOf("/")) || "/" : start);
        });
    }

    function _browse(args, filters, name, start) {
        const modal = browser.createObject(session, {
            browserTitle: _title(args.title),
            browserType: "generic",
            folderMode: args.mode === "openFolder",
            saveMode: filePick.saving,
            multiple: args.multiple === true,
            fileExtensions: filters,
            defaultFileName: name,
            revealPath: start,
            showHiddenFiles: args.showHidden === true
        });
        if (!modal) {
            filePick.request.fail("the file browser could not be opened");
            filePick = null;
            return;
        }
        filePick.modal = modal;
        modal.accepted.connect(paths => root._settleFile(paths));
        modal.rejected.connect(() => root._settleFile(null));
        modal.open();
    }

    function _pickColor(request) {
        const modal = PopoutService.colorPickerModal;
        if (!modal || !PluginGrants.takeToken(pickBucket, Date.now(), 12, 4)) {
            request.fail("the color picker is not available");
            return;
        }
        const args = request.args ?? {};
        const replaced = colorPick;
        colorPick = null;
        if (replaced?.request.pending)
            replaced.request.fail("cancelled");
        const ticket = ++tickets;
        const callback = selected => {
            if (root.colorPick?.ticket !== ticket)
                return;
            root.colorPick = null;
            if (request.pending)
                request.reply({
                    color: selected.toString()
                });
        };
        callback.ticket = ticket;
        request.hold();
        modal.selectedColor = typeof args.color === "string" && /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/.test(args.color) ? args.color : Theme.primary;
        modal.pickerTitle = _title(args.title);
        // Before the callback, so that the one it replaces is told it was cancelled.
        colorPick = {
            request: request,
            ticket: ticket
        };
        modal.onColorSelectedCallback = callback;
        modal.show(true);
    }

    // Closes whatever the plugin has open.
    function cancel() {
        if (filePick?.modal)
            filePick.modal.close();
        else
            _settleFile(null);
        if (colorPick)
            PopoutService.colorPickerModal?.hide();
    }

    function _popout(request) {
        const name = request.args?.name;
        const kind = typeof name === "string" && popoutCalls.hasOwnProperty(name) ? popoutCalls[name] : undefined;
        if (kind === undefined) {
            request.fail("not a popout a plugin can ask for");
            return;
        }
        if (!PluginGrants.takeToken(popoutBucket, Date.now(), 60, 10)) {
            request.fail("too many requests");
            return;
        }
        if (kind === "instant") {
            PopoutService[name]?.instantClose?.();
            request.reply();
            return;
        }
        const given = Array.isArray(request.args.args) ? request.args.args.slice() : [];
        const args = [];
        if (kind === "text")
            args.push(typeof given[0] === "string" ? given[0].slice(0, 256) : "");
        if (kind === "tab") {
            const tab = given.shift();
            args.push(Number.isInteger(tab) && tab >= 0 && tab < 32 ? tab : typeof tab === "string" && /^[A-Za-z0-9_.:-]{1,64}$/.test(tab) ? tab : 0);
        }
        if (kind === "at" || kind === "tab") {
            const screen = Quickshell.screens.find(candidate => candidate.name === given[4]);
            const numbers = given.slice(0, 3).every(value => Number.isFinite(value) && Math.abs(value) < 100000);
            if (screen && numbers && ["left", "center", "right"].includes(given[3]))
                args.push(given[0], given[1], given[2], given[3], screen);
        }
        // Some are only loaded when they are first opened, which is up to whoever opens them.
        const loader = /^(open|toggle)(Battery|ProcessList|Vpn)$/.exec(name)?.[2];
        if (loader)
            PopoutService[loader.charAt(0).toLowerCase() + loader.slice(1) + "PopoutLoader"].active = true;
        PopoutService[name](...args);
        request.reply();
    }

    // True if the request was one of this broker's, answered or held.
    function handle(request) {
        switch (request.name) {
        case "pick.file":
            _pickFile(request);
            return true;
        case "pick.color":
            _pickColor(request);
            return true;
        case "pick.cancel":
            cancel();
            request.reply();
            return true;
        case "popout.call":
            _popout(request);
            return true;
        }
        return false;
    }

    // True if the message was one of this broker's.
    function message(name, data) {
        return false;
    }

    Component.onDestruction: cancel()
}
