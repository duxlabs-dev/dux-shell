.pragma library
.import "PluginCommands.js" as PluginCommands
.import "PluginGrants.js" as PluginGrants

// What a plugin may reach. A plugin wants the `permissions` of its manifest and what its
// code shows it uses; it has the ones of those the user allowed when enabling it, and no
// others until the user allows them. The shell holds a plugin that runs outside of it to
// that, making its commands, its connections and its files for it. What a manifest says
// and what the code shows are both the author's word, so neither is trusted: what counts
// is that the list the user agreed to is the list that is enforced, and that an update
// cannot add to it.

// A plugin with one of these reaches everything the account can. `in_shell` is not a name
// for manifests: it is what a plugin wants that only runs inside the shell, where nothing
// can be kept from it. `filesystem_all` is every file of the user's, which includes the
// ones the session runs when it starts.
const FULL = ["in_shell", "process", "shell_execute", "dbus", "filesystem_all"];

// The names the shell enforces, most far reaching first. Any other name in a manifest is
// shown and changes nothing.
const ENFORCED = ["in_shell", "shell_execute", "process", "dbus", "filesystem_all", "local_network", "network", "filesystem_write", "filesystem_read", "clipboard_read", "notepad", "apps", "microphone", "compositor", "windows"];

// Calls of the shell's services that are more than following what they know: permission ->
// { service: [method] }.
const GUARDED_CALLS = {
    microphone: {
        AudioService: ["toggleMicMute", "setMicVolume", "setDefaultSourceByName"]
    },
    compositor: {
        NiriService: ["focusWindow", "switchToWorkspace", "focusMonitor", "toggleOverview", "closeOverview", "cycleKeyboardLayout"]
    }
};

// The permission a call needs, "" for none.
function guardOf(service, method) {
    return Object.keys(GUARDED_CALLS).find(name => (GUARDED_CALLS[name][service] ?? []).indexOf(method) !== -1) ?? "";
}

// What a running plugin can ask for by name. Not the inside of the shell, which it would
// have to be loaded into, and not what only one plugin is ever shown.
function canAsk(name) {
    return ENFORCED.indexOf(name) !== -1 && name !== "in_shell" && name !== "notepad";
}

// Settings the shell keeps under a plugin's id beside `enabled`: what the user decided about
// the plugin, which is neither the plugin's to change nor a setting of its own.
const RECORD_KEYS = ["runInShell", "grantedPermissions", "grantedTo", "askedAccess", "ownWorker"];

// The one name of a permission that manifests know under two.
function canonical(name) {
    return name === "shell_execute" ? "process" : name;
}

// What tells one thing asked for at run time from another: { permission } or { command }.
function askKey(need) {
    return need.command ? JSON.stringify(need.command) : canonical(need.permission);
}

// The plugin the notepad shows what is open in it, for a preview. Any plugin can have this
// id, so being shown it is a permission: one this plugin wants and no other can have.
const NOTEPAD_PLUGIN = "dankNotepadModule";

// What the shell's services show and do that is not for every plugin: each is a permission
// of the same name.
const GUARDED_STATE = ["apps"];

// Windows of a plugin's own, which the shell shows for it.
const WINDOW_TYPES = ["PanelWindow", "FloatingWindow", "WlrLayershell", "DModal", "DankModal", "ConfirmModal", "InputModal", "DFloatingWindow", "DankFloatingWindow", "FileBrowserModal", "FileBrowserSurfaceModal"];

// What a path in a plugin's code asks for. A plugin outside of the shell has a home of its
// own, so a path into the user's means files it would not find there.
function _path(text) {
    if (text === "/etc/os-release" || text.startsWith("/etc/os-release"))
        return "";
    return /^~\/(Documents|Downloads|Pictures|Music|Videos|Desktop)(\/|$)/.test(text) ? "filesystem_write" : "filesystem_all";
}

const _HOME_VARIABLES = ["HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_RUNTIME_DIR"];
const _HOME_PATHS = ["home", "config", "state", "data", "cache", "xdgCache", "expandTilde"];

function _token(token) {
    const space = token.indexOf(" ");
    return [token.substring(0, space), token.substring(space + 1)];
}

// What an address in a plugin's code asks for: "network" for https on its usual port to a
// public host, "local_network" for anything else, "" for what is not asked for at all.
function _address(text) {
    if (text === "XMLHttpRequest" || text === "imageUrl")
        return "network";
    const match = /^(https?|wss?):\/\/([A-Za-z0-9._-]*)(?::(\d+))?/.exec(text);
    if (!match)
        return "";
    const host = match[2].toLowerCase();
    // What documents and placeholders name.
    if (/(^|\.)w3\.org$|(^|\.)example\.(com|org|net|test)$|\.example$|\.test$|^x(\.[a-z])?$|sourceforge\.net$|calendarserver\.org$/.test(host))
        return "";
    if (match[1] === "http" || match[1] === "ws")
        return "local_network";
    if (host === "")
        return "network";
    if (match[3] !== undefined && match[3] !== "443")
        return "local_network";
    const local = host.indexOf(".") === -1 || /^(127\.|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.)/.test(host) || /\.(local|lan|home|internal|localdomain)$/.test(host);
    return local ? "local_network" : "network";
}

// The permissions the code of a plugin needs, from what PluginCompat found in its files:
// { file: [token] }. Code that hides what it uses is not found; it is then held to what
// was found.
function detect(found) {
    const out = {};
    const commands = [];
    let runs = false;
    for (const file in found) {
        for (const token of found[file]) {
            const [kind, text] = _token(token);
            if (kind === "net") {
                const asks = _address(text);
                if (asks !== "")
                    out.network = true;
                if (asks === "local_network")
                    out.local_network = true;
            } else if (kind === "path") {
                const asks = _path(text);
                if (asks !== "")
                    out[asks] = true;
            } else if (kind === "env") {
                if (_HOME_VARIABLES.indexOf(text) !== -1)
                    out.filesystem_all = true;
            } else if (kind === "member" && text.startsWith("Paths.")) {
                if (_HOME_PATHS.indexOf(text.substring(6)) !== -1)
                    out.filesystem_all = true;
                else if (text === "Paths.pictures")
                    out.filesystem_read = true;
            } else if (kind === "member" && /^StandardPaths\.[A-Z][A-Za-z]*Location$/.test(text)) {
                out[/\.(Documents|Download|Pictures|Music|Movies|Desktop)Location$/.test(text) ? "filesystem_read" : "filesystem_all"] = true;
            } else if (kind === "cmd") {
                const command = JSON.parse(text);
                commands.push(command);
                runs = runs || command.call;
            } else if (kind === "type" && text === "Process") {
                runs = true;
            } else if (kind === "type" && WINDOW_TYPES.indexOf(text) !== -1) {
                out.windows = true;
            } else if (kind === "member" && (text === "Quickshell.execDetached" || text.startsWith("Proc.run"))) {
                // Named and not called where it is named: what it runs is made elsewhere.
                out.process = true;
            } else if (kind === "member" && text.startsWith("SessionService.launchDesktop")) {
                out.apps = true;
            } else if (kind === "member" && guardOf(text.split(".")[0], text.split(".")[1])) {
                out[guardOf(text.split(".")[0], text.split(".")[1])] = true;
            } else if (kind === "member" && text.startsWith("DMSService.dbus")) {
                out.dbus = true;
            } else if (kind === "member" && text.startsWith("XMLHttpRequest.")) {
                out.network = true;
            }
        }
    }
    if (runs) {
        // A Process whose command line was not found has one made at run time.
        const needs = commands.length === 0 ? {
            process: true
        } : PluginCommands.needs(commands);
        if (needs.process)
            out.process = true;
        if (needs.network)
            out.network = true;
        if (needs.clipboardRead)
            out.clipboard_read = true;
        if (needs.microphone)
            out.microphone = true;
        if (needs.compositor)
            out.compositor = true;
    }
    return ENFORCED.filter(name => out[name]);
}

function _names(list) {
    return Array.isArray(list) ? list.filter(name => typeof name === "string") : [];
}

function _has(list, name) {
    if (list.indexOf(name) !== -1)
        return true;
    // One thing under two names.
    return (name === "process" && list.indexOf("shell_execute") !== -1) || (name === "shell_execute" && list.indexOf("process") !== -1);
}

// The enforced permissions a plugin wants: declared or detected, and `in_shell` if it can
// only run inside the shell.
function wanted(declared, detected, inShell, pluginId) {
    const asked = _names(declared).filter(name => name !== "in_shell" && name !== "notepad").concat(_names(detected), inShell ? ["in_shell"] : [], pluginId === NOTEPAD_PLUGIN ? ["notepad"] : []).map(canonical);
    return ENFORCED.filter(name => asked.indexOf(name) !== -1);
}

// What the user can allow besides: the local network for a plugin that uses the network,
// which may be for an address the user gave it.
function optional(wants) {
    return wants.indexOf("network") !== -1 && wants.indexOf("local_network") === -1 ? ["local_network"] : [];
}

// The permissions a plugin has: what it wants, or may be given besides, and the user allowed.
function effective(wants, granted) {
    const allowed = _names(granted);
    const offered = wants.concat(optional(wants));
    return ENFORCED.filter(name => offered.indexOf(name) !== -1 && _has(allowed, name));
}

// What a plugin wants and does not have: what the user is asked when enabling it.
function pending(wants, granted) {
    const allowed = _names(granted);
    return wants.filter(name => !_has(allowed, name));
}

// The plugin's page: [{ id, declared, detected, optional, granted, lasting }] for every
// permission it wants or may be given besides. One that is neither declared nor detected it
// asked for while it ran. `granted` is all it is allowed now, `kept` what it is allowed for
// good.
function listed(declared, detected, wants, granted, kept) {
    const stated = _names(declared);
    const seen = _names(detected);
    const allowed = _names(granted);
    const lasting = _names(kept);
    const extra = optional(wants);
    return ENFORCED.filter(name => wants.indexOf(name) !== -1 || extra.indexOf(name) !== -1).map(name => ({
                id: name,
                declared: _has(stated, name),
                detected: _has(seen, name),
                optional: extra.indexOf(name) !== -1,
                granted: _has(allowed, name),
                lasting: _has(lasting, name)
            }));
}

// `granted` with one permission allowed or taken away.
function withGrant(granted, name, allowed) {
    const twin = name === "process" ? "shell_execute" : name === "shell_execute" ? "process" : "";
    const rest = _names(granted).filter(other => other !== name && other !== twin);
    return allowed ? rest.concat([name]) : rest;
}

function isFull(permissions) {
    return permissions.some(name => FULL.indexOf(name) !== -1);
}

// The grants a list of permissions comes to, in the form PluginGrants checks requests
// against. Null for a plugin that reaches everything anyway. `folders` are the user's
// document folders, as "~/Pictures": what the two file permissions are about.
function grants(permissions, folders) {
    if (isFull(permissions))
        return null;
    const has = name => permissions.indexOf(name) !== -1;
    const out = [
        {
            kind: "clipboard",
            mode: "write"
        },
        {
            kind: "state",
            names: PluginGrants.STATE_NAMES.filter(name => GUARDED_STATE.indexOf(name) === -1 || has(name))
        }
    ];
    if (has("clipboard_read"))
        out.push({
            kind: "clipboard",
            mode: "read"
        });
    if (has("microphone"))
        out.push({
            kind: "microphone"
        });
    if (has("compositor"))
        out.push({
            kind: "compositor"
        });
    if (has("network") || has("local_network"))
        out.push({
            kind: "network",
            hosts: ["*"]
        });
    if (has("filesystem_read") || has("filesystem_write")) {
        for (const folder of folders ?? [])
            out.push({
                kind: "fs",
                path: folder,
                mode: has("filesystem_write") ? "write" : "read"
            });
    }
    return out;
}

// Which worker a plugin runs in. Plugins in one worker can reach each other, so they share
// one only where that gives none of them anything: all of them reach everything already,
// or none of them has a way to send what it finds anywhere. A plugin with the network and
// nothing more could send off another's settings, and gets a worker of its own, as does
// one whose manifest lists its own grants and one the user set apart.
function workerKey(pluginId, permissions, options) {
    const renderer = options?.software ? "software" : "gpu";
    if (options?.ownGrants || options?.alone)
        return "plugin:" + pluginId;
    // Whether its plugins may open windows is settled for a worker when it starts.
    if (isFull(permissions))
        return "full:" + renderer + (permissions.indexOf("windows") !== -1 ? ":windows" : "");
    if (permissions.indexOf("network") !== -1 || permissions.indexOf("local_network") !== -1)
        return "plugin:" + pluginId;
    return "confined:" + renderer + ":" + permissions.join(",");
}

function isShared(key) {
    return !key.startsWith("plugin:");
}

// The directory name of a worker's home: the plugin's id for a plugin's own worker, and
// the permissions of a shared one, whatever it draws with. No id starts as a shared one's
// name does, so no plugin can name itself into a home that is not its own.
function homeName(key) {
    const parts = key.split(":");
    if (parts[0] === "plugin")
        return parts.slice(1).join(":");
    return "_shared" + (parts[0] === "confined" && parts[2] ? "-" + parts[2].replace(/,/g, "+") : "");
}
