.pragma library
.import "PluginCommands.js" as PluginCommands
.import "PluginGrants.js" as PluginGrants
.import "PluginScan.js" as PluginScan

// What a plugin may reach. A plugin wants the `permissions` of its manifest and what its
// code shows it uses; it has the ones of those the user allowed when enabling it, and no
// others until the user allows them. The shell holds a plugin that runs outside of it to
// that, making its commands, its connections and its files for it. What a manifest says
// and what the code shows are both the author's word, so neither is trusted: what counts
// is that the list the user agreed to is the list that is enforced, and that an update
// cannot add to it.

// Most permissions are for one thing: a name, or a kind of name and which one it is.
//   use:<what>             the command lines PluginCommands.CONTROL has for it
//   run:<program>          any command line of a program, outside of the sandbox
//   fs:<path>:read|write   a file or folder of the user's
//   dbus:<bus>:<service>   a service on the session's or the system's bus
//   secret:<name>=<value>  the saved password that is kept under that

// A plugin with one of these reaches everything the account can, as does one with a `run:`
// and some of the others: see isFullAccess(). `in_shell` is not a name for manifests: it is
// what a plugin wants that only runs inside the shell, where nothing can be kept from it.
// `filesystem_all` is every file of the user's, which includes the ones the session runs
// when it starts.
const FULL = ["in_shell", "process", "shell_execute", "dbus", "filesystem_all"];
// Of those, what opens a worker: it is on the user's files and the network as they are. With
// any other permission a plugin keeps the rest of its sandbox, also if that one permission is
// enough to reach everything.
const OPEN = ["process", "shell_execute", "dbus", "filesystem_all"];
// What manifests say that the shell does not take their word for, because it was all there was
// to say for a plugin that runs any command: the code is looked at instead.
const VAGUE = ["process", "shell_execute", "dbus", "filesystem_all"];

// The names the shell enforces, most far reaching first. Any other name in a manifest is
// shown and changes nothing.
const ENFORCED = ["in_shell", "shell_execute", "process", "dbus", "filesystem_all", "local_network", "network", "filesystem_write", "filesystem_read", "clipboard_read", "notepad", "notifications_read", "processes", "apps", "camera", "microphone", "compositor", "appearance", "windows"];

// Calls of the shell's services that are more than following what they know: permission ->
// { service: [method] }.
const GUARDED_CALLS = {
    microphone: {
        AudioService: ["toggleMicMute", "setMicVolume", "setDefaultSourceByName", "setSource"]
    },
    compositor: {
        NiriService: ["focusWindow", "switchToWorkspace", "focusMonitor", "toggleOverview", "closeOverview", "cycleKeyboardLayout", "send"],
        CompositorService: ["activateToplevel", "toggleToplevel"],
        MangoService: ["dispatch"],
        Hyprland: ["dispatch"]
    },
    appearance: {
        Theme: ["setDesiredTheme", "setLightMode", "generateSystemThemesFromCurrentTheme"],
        SettingsData: ["setMatugenTargetMonitor"],
        SessionData: ["setNightModeTemperature", "setNightModeHighTemperature", "setNightModeAutoEnabled", "setNightModeAutoMode"]
    },
    // What a command line needs that does the same.
    "use:power": {
        SessionService: ["executePowerAction", "reboot", "poweroff", "suspend", "hibernate", "logout"],
        CompositorService: ["powerOffMonitors"]
    },
    "use:power-profile": {
        PowerProfileWatcher: ["applyProfile", "cycleProfile"]
    },
    "use:networks": {
        DMSNetworkService: ["connectVpn", "disconnectVpn", "disconnectAllVpns"]
    },
    "use:paste": {
        ClipboardService: ["sendPasteKeystroke"]
    },
    "fs:~/.local/share/Trash:write": {
        TrashService: ["emptyTrash"]
    }
};

// The permission a call needs, "" for none.
function guardOf(service, method) {
    return Object.keys(GUARDED_CALLS).find(name => (GUARDED_CALLS[name][service] ?? []).indexOf(method) !== -1) ?? "";
}

// What a running plugin can ask for by name. Not the inside of the shell, which it would
// have to be loaded into, and not what only one plugin is ever shown.
function canAsk(name) {
    return isKnown(name) && name !== "in_shell" && name !== "notepad";
}

// Settings the shell keeps under a plugin's id beside `enabled`: what the user decided about
// the plugin, which is neither the plugin's to change nor a setting of its own.
const RECORD_KEYS = ["runInShell", "grantedPermissions", "grantedTo", "askedAccess", "ownWorker", "accessVersion"];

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
const GUARDED_STATE = ["apps", "notifications_read", "processes", "use:calendar"];
// What code mentions that is only there with one of them.
const GUARDED_READS = {
    "NotificationService": "notifications_read",
    "CalendarService": "use:calendar",
    "DgopService.allProcesses": "processes"
};

// Windows of a plugin's own, which the shell shows for it.
const WINDOW_TYPES = ["PanelWindow", "FloatingWindow", "WlrLayershell", "DModal", "DankModal", "ConfirmModal", "InputModal", "DFloatingWindow", "DankFloatingWindow", "DOSD", "DankOSD", "DSlideout", "DankSlideout", "DContextMenu", "FileBrowserModal", "FileBrowserSurfaceModal", "DPopout", "DankPopout", "PluginPopout"];

const MAX_FOUND = 100;

const _PARTS = /^(use|run|fs|dbus|secret):(.+)$/;

function _isExact(name) {
    const parts = _PARTS.exec(name);
    if (!parts || name.length > 512)
        return false;
    switch (parts[1]) {
    case "use":
        return Object.prototype.hasOwnProperty.call(PluginCommands.CONTROL, name);
    case "run":
        return /^[A-Za-z0-9][A-Za-z0-9_.+-]*$/.test(parts[2]);
    case "fs":
        return folderOf(name) !== null;
    case "dbus":
        return /^(session|system):[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z_][A-Za-z0-9_-]*)+(\.\*)?$/.test(parts[2]);
    }
    return /^[A-Za-z0-9_.:-]+=[A-Za-z0-9 _.:@\/-]+$/.test(parts[2]);
}

function isKnown(name) {
    return ENFORCED.indexOf(name) !== -1 || _isExact(name);
}

// { path, mode } of an fs: permission, or null.
function folderOf(name) {
    const parts = /^fs:(~\/.+|\/.+):(read|write)$/.exec(name);
    if (!parts || !PluginGrants.isCleanPath(parts[1].replace(/^~/, "/home")))
        return null;
    return {
        path: parts[1],
        mode: parts[2]
    };
}

// Services whose name goes on with whose it is: one permission is for all of them.
const _MANY = ["org.mpris.MediaPlayer2", "org.kde.StatusNotifierItem", "org.freedesktop.Notifications"];

// The permission for a service on a bus, "" if the two are not one.
function servicePermission(bus, name) {
    const base = _MANY.find(many => String(name).startsWith(many + "."));
    const permission = "dbus:" + bus + ":" + (base ? base + ".*" : name);
    return _isExact(permission) ? permission : "";
}

// The programs it is given by name, which the shell runs for it beside the ones it knows.
function programs(permissions) {
    return permissions.filter(name => name.startsWith("run:")).map(name => name.substring(4));
}

// The order they are shown in, most far reaching first.
function _rank(name) {
    const at = ENFORCED.indexOf(name);
    if (at !== -1)
        return at < ENFORCED.indexOf("local_network") ? at : 100 + at;
    return 50 + ["run", "fs", "dbus", "secret", "use"].indexOf(name.substring(0, name.indexOf(":")));
}

function _ordered(names) {
    return names.filter((name, i) => isKnown(name) && names.indexOf(name) === i).sort((a, b) => _rank(a) - _rank(b) || (a < b ? -1 : a > b ? 1 : 0));
}

// Without a folder that is in another one, unless only it may be written: a plugin could put
// a link to somewhere else in the place of the inner one.
function _withoutInner(names) {
    const folders = names.map(folderOf);
    return names.filter((name, i) => !folders[i] || !folders.some((outer, j) => outer && i !== j && PluginGrants.isBeneath(folders[i].path, outer.path) && (outer.mode === "write" || folders[i].mode === "read") && (outer.path !== folders[i].path || outer.mode !== folders[i].mode)));
}

// Folders whose files say what programs do, or what the session or a shell runs.
const _DOCUMENTS = /^~\/(Documents|Downloads|Pictures|Music|Videos|Desktop)(\/|$)/;
const _KEPT = /^~\/(\.cache\/thumbnails|\.local\/share\/(Trash|icons|fonts|sounds|wallpapers|backgrounds|recently-used\.xbel))(\/|$)/;
const _BROWSERS = "mozilla|zen|librewolf|waterfox|floorp|thunderbird";
const _CHROMES = "chromium|google-chrome|BraveSoftware|vivaldi|microsoft-edge|opera";
const _KEYS = new RegExp("^~\\/\\.(ssh|gnupg|pki|netrc|git-credentials|password-store|aws|azure|kube|" + _BROWSERS + "|local\\/share\\/(keyrings|kwalletd|atuin)|config\\/((" + _BROWSERS + "|" + _CHROMES + "|Bitwarden|1Password|keepassxc)[^\\/]*|rbw|op|gcloud|sops)|var\\/app\\/[^\\/]*(firefox|chrom|brave|vivaldi|librewolf|zen|edge|opera|waterfox|floorp|thunderbird|bitwarden|keepass|1password)[^\\/]*)(\\/|$)|^~\\/snap\\/[^\\/]*(firefox|chrom|brave|vivaldi|librewolf|opera|thunderbird|bitwarden|keepass)[^\\/]*(\\/|$)", "i");
// What has all of those in it.
const _ABOVE_KEYS = /^~\/(\.(config|local|local\/share|var|var\/app)|snap)$/;
// Where one program keeps what signs the user in with one service.
const _ACCOUNTS = /^~\/\.(config\/(gh|glab-cli|rclone|github-copilot|discord|vesktop|Slack|Signal|Element|spotify)|docker|openhue|npmrc|pypirc|claude\.json|local\/share\/(opencode|TelegramDesktop))(\/|$)|^~\/\.(claude|codex|gemini|cargo)(\/[^\/]*(auth|cred|token|config)[^\/]*)?$/;
// Beneath where the user's own files are too, by a name that does not say whose they are.
const _ELSEWHERE = /^\/$|^\/(home|root|proc|dev|var|run\/user|run\/host)(\/|$)|^\/run$/;
const _PROGRAMS = ["applications", "flatpak", "firefox", "chromium", "containers", "docker", "npm", "cargo", "pnpm", "python", "powerlevel10k", "gitstatus", "nix", "home-manager", "direnv", "lazygit", "starship", "plasma", "kwin", "gtk-3.0", "gtk-4.0", "fontconfig", "pipewire", "wireplumber", "dconf", "claude", "codex", "gemini", "opencode", "obsidian", "mise", "zed", "kitty", "alacritty", "ghostty", "foot", "wezterm", "niri", "hypr", "hyprland", "sway", "river", "waybar", "nvim", "vim", "emacs", "git", "fish", "zsh", "bash", "tmux", "systemd", "autostart", "environment.d", "quickshell", "rofi", "mpv", "code", "helix", "dunst", "swaync", "swayidle", "hypridle", "plasma-workspace", "qt5ct", "qt6ct", "kvantum", "pulse", "ranger", "yazi", "lf", "nnn", "labwc", "wayfire", "mango", "swaylock", "hyprlock", "eww", "ags", "wofi", "fuzzel", "mako", "zellij", "nushell", "xonsh", "neovim", "doom", "sublime-text", "jetbrains", "cursor", "vscodium", "neofetch", "fastfetch", "i3", "xsettingsd", "uwsm", "xdg-desktop-portal", "user-dirs.dirs", "mimeapps.list"];

function _bare(text) {
    return String(text ?? "").toLowerCase().replace(/[^a-z0-9]/g, "");
}

// The shell's own, which hold what it keeps for every plugin. None of it is asked for: a plugin
// has its settings and its state from the shell.
const _SHELLS = /^~\/\.(config|cache|local\/(share|state))\/(DankMaterialShell|dms|quickshell)(\/|$)/;

// What a plugin is called, with and without what many are called.
function _calls(text) {
    const bare = _bare(text);
    return [bare, bare.replace(/^(dms|dank)|(plugin|widget)$/g, "")];
}

// If a folder in one of the hidden ones is a plugin's own: it has the plugin's name, and no
// program here has it too.
function _isOwn(path, plugin) {
    if (/^~\/(\.local\/bin|bin)(\/|$)/.test(path) || (plugin?.programs ?? []).indexOf(path) !== -1)
        return false;
    const parts = path.split("/").slice(1);
    // Not one that is in the home itself, where the shells and others look for theirs.
    const name = parts[0] === ".config" || parts[0] === ".cache" ? parts[1] : parts[0] === ".local" ? parts[2] : "";
    const bare = _bare(name);
    const own = _calls(plugin?.id).concat(_calls(plugin?.name));
    return bare.length > 3 && _PROGRAMS.every(program => _bare(program) !== bare) && _calls(name).some(call => call.length > 3 && own.indexOf(call) !== -1);
}

// What is on another drive, which no program looks through by itself, without what is hidden there.
const _DRIVES = /^\/(mnt|media|run\/media)(\/[^.\/][^\/]*){2,}$/;

// If a permission is enough to reach everything the account can: also by a file that a
// program or the session runs or follows later, or by a key that is kept in one. `plugin` is
// { id, name, programs }: what it keeps in a folder with its name nothing else follows, unless
// that is one of `programs`, the folders that have a program's name.
function isFullAccess(name, plugin) {
    if (FULL.indexOf(name) !== -1 || name.startsWith("run:"))
        return true;
    const folder = folderOf(name);
    if (folder)
        return _KEYS.test(folder.path) || _ABOVE_KEYS.test(folder.path) || _ELSEWHERE.test(folder.path) || (folder.mode === "write" && !(/^~\/[^.]/.test(folder.path) && !/^~\/(bin|snap)(\/|$)/.test(folder.path)) && !_DRIVES.test(folder.path) && !_KEPT.test(folder.path) && !_isOwn(folder.path, plugin));
    if (name.startsWith("dbus:"))
        return PluginGrants.dbusIsBroad({
            name: name.split(":")[2]
        });
    return false;
}

// If a file or folder has what signs the user in with some service.
function signsIn(path) {
    return _ACCOUNTS.test(path);
}

// A permission by the name it has here, where the user's own files start with "~". `home` is
// the user's home directory.
function spelled(name, home) {
    const text = String(name);
    return home && text.startsWith("fs:" + home + "/") ? "fs:~" + text.substring(3 + home.length) : text;
}

// The folder a path in a plugin's code is asked for with: what one program keeps its things
// in, or one folder of the user's documents. "" for a path that is too wide to ask for, and
// for the plugin's own cache, which it has a place for in its sandbox.
function _folder(path, writes) {
    if (_SHELLS.test(path))
        return "";
    const parts = path.split("/");
    const depth = parts[1] === ".config" || parts[1] === ".cache" ? 3 : parts[1] === ".local" || parts[1] === ".var" ? 4 : parts[1] === ".cargo" ? 3 : _DOCUMENTS.test(path) ? 3 : 2;
    if (parts.length < depth && !_DOCUMENTS.test(path))
        return "";
    if ((parts[1] === ".cache" || path.startsWith("~/.local/state/")) && writes)
        return "";
    const cut = parts.slice(0, depth);
    // A picture among the pictures.
    if (_DOCUMENTS.test(path) && cut.length === 3 && /\.[A-Za-z0-9]{1,5}$/.test(cut[2]))
        cut.pop();
    return cut.join("/");
}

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
    if (host === "")
        return "network";
    if (match[1] === "http" || match[1] === "ws")
        return "local_network";
    if (match[3] !== undefined && match[3] !== "443")
        return "local_network";
    const local = host.indexOf(".") === -1 || /^(127\.|10\.|192\.168\.|169\.254\.|172\.(1[6-9]|2\d|3[01])\.)/.test(host) || /\.(local|lan|home|internal|localdomain)$/.test(host);
    return local ? "local_network" : "network";
}

// The user's files and folders among the values of a plugin's settings, which are what the user
// told it to use: each as the permission to read it, or to change it.
function named(settings, home) {
    const out = [];
    const look = (value, depth, key) => {
        if (typeof value === "string") {
            const path = value.replace(/^file:\/\//, "");
            const inHome = path.startsWith(home + "/") ? "~" + path.substring(home.length) : path;
            // Where it is to save things, by what the setting is called.
            const saves = /^~\/[^.]/.test(inHome) && /save|output|download|record|export|vault|notes/i.test(key);
            const permission = "fs:" + inHome.replace(/\/+$/, "") + (saves ? ":write" : ":read");
            if (inHome.startsWith("~/") && !_SHELLS.test(inHome) && _isExact(permission) && out.indexOf(permission) === -1)
                out.push(permission);
        } else if (value && typeof value === "object" && depth < 4) {
            for (const inner in value)
                look(value[inner], depth + 1, Array.isArray(value) ? key : inner);
        }
    };
    look(settings, 0, "");
    return out.slice(0, 16);
}

// The permissions the code of a plugin needs, from what PluginCompat found in its files,
// { file: [token] }, and the lines PluginScan did, { file: [line] }. Code that hides what it
// uses is not found: that is asked about once it does it. `plugin` is { id, name }.
function detect(found, lines, plugin) {
    const out = {};
    for (const file in found) {
        for (const token of found[file]) {
            const [says, text] = _token(token);
            const kind = says === "guard" ? "member" : says;
            if (kind === "net") {
                const asks = _address(text);
                if (asks !== "")
                    out.network = true;
                if (asks === "local_network")
                    out.local_network = true;
            } else if (kind === "member" && (GUARDED_READS[text] || GUARDED_READS[text.split(".")[0]])) {
                out[GUARDED_READS[text] ?? GUARDED_READS[text.split(".")[0]]] = true;
            } else if (kind === "type" && WINDOW_TYPES.indexOf(text) !== -1) {
                out.windows = true;
            } else if (kind === "member" && text.startsWith("SessionService.launchDesktop")) {
                out.apps = true;
            } else if (kind === "member" && guardOf(text.split(".")[0], text.split(".")[1])) {
                out[guardOf(text.split(".")[0], text.split(".")[1])] = true;
            } else if (kind === "member" && text.startsWith("XMLHttpRequest.")) {
                out.network = true;
            } else if (kind === "device") {
                out[text] = true;
            } else if (kind === "request" && /^clipboard\.(?!copy(File|FileContents)?$)/.test(text)) {
                out.clipboard_read = true;
            }
        }
    }
    const read = PluginScan.read(lines ?? {});
    for (const address of read.addresses) {
        const asks = _address(address);
        if (asks !== "")
            out.network = true;
        if (asks === "local_network")
            out.local_network = true;
    }
    for (const run of read.runs) {
        for (const name of PluginCommands.wants(run.args, run.open))
            out[name] = true;
    }
    for (const service in read.services)
        out["dbus:" + read.services[service] + ":" + service] = true;
    // Nobody reads a longer list, and a plugin could make one that takes long to go through.
    for (const path of Object.keys(read.paths).slice(0, MAX_FOUND)) {
        const folder = _folder(path, read.paths[path]);
        // Its own cache it has a place for in its sandbox.
        const cached = folder.startsWith("~/.cache/") ? _bare(folder.substring(9)) : "";
        if (!folder || (cached && _calls(plugin?.id).concat(_calls(plugin?.name)).some(own => own.length > 3 && cached.indexOf(own) !== -1)))
            continue;
        const writes = "fs:" + folder + ":write";
        // What it keeps in a folder of its own it wrote there.
        if (read.paths[path] || _isOwn(folder, plugin)) {
            out[writes] = true;
            delete out["fs:" + folder + ":read"];
        } else if (!out[writes]) {
            out["fs:" + folder + ":read"] = true;
        }
    }
    if (read.asks)
        out.process = true;
    return _withoutInner(_ordered(Object.keys(out)));
}

function _names(list) {
    return Array.isArray(list) ? list.filter(name => typeof name === "string") : [];
}

function _has(list, name) {
    if (list.indexOf(name) !== -1)
        return true;
    // Who may write a folder may read it.
    if (name.startsWith("fs:") && name.endsWith(":read") && list.indexOf(name.replace(/:read$/, ":write")) !== -1)
        return true;
    // One thing under two names.
    return (name === "process" && list.indexOf("shell_execute") !== -1) || (name === "shell_execute" && list.indexOf("process") !== -1);
}

// The enforced permissions a plugin wants: declared or detected, and `in_shell` if it can
// only run inside the shell.
function wanted(declared, detected, inShell, pluginId) {
    const asked = _names(declared).filter(name => name !== "in_shell" && name !== "notepad" && VAGUE.indexOf(name) === -1).concat(_names(detected), inShell ? ["in_shell"] : [], pluginId === NOTEPAD_PLUGIN ? ["notepad"] : []).map(canonical);
    return _withoutInner(_ordered(asked));
}

// What the user can allow besides: the local network for a plugin that uses the network,
// which may be for an address the user gave it, any command for one that runs some, which
// may be ones the user writes, and the programs it runs that reach everything (`programs`).
function optional(wants, runs, programs) {
    const out = wants.indexOf("network") !== -1 && wants.indexOf("local_network") === -1 ? ["local_network"] : [];
    const more = (programs ?? []).filter(name => wants.indexOf(name) === -1);
    return (runs && wants.indexOf("process") === -1 ? ["process"] : []).concat(more, out);
}

// The permissions a plugin has: what it wants, or may be given besides, and the user allowed.
function effective(wants, granted, extra) {
    const allowed = _names(granted);
    const offered = wants.concat(extra ?? optional(wants));
    return _ordered(offered).filter(name => _has(allowed, name));
}

// What a plugin that was in use keeps when what its permissions mean has changed: `granted` is
// what it was allowed as it was called then. One that reached everything has all it wants now,
// apart from the inside of the shell, and no more. Without `wants` it was not in use, and
// keeps what still means the same.
function carriedOver(granted, wants) {
    const had = _names(granted);
    if (!wants)
        return had.filter(name => FULL.indexOf(name) === -1);
    if (!had.some(name => FULL.indexOf(name) !== -1))
        return had;
    return wants.filter(name => name !== "in_shell" || had.indexOf(name) !== -1);
}

// If a file or folder is within what a plugin has. `folders` are the user's document folders.
function covers(permissions, name, folders) {
    const asked = folderOf(name);
    const all = asked?.mode === "write" ? "filesystem_write" : "filesystem_read";
    if (_has(permissions, name) || isOpen(permissions))
        return true;
    return !!asked && (permissions.map(folderOf).some(folder => folder && (folder.mode === "write" || asked.mode === "read") && PluginGrants.isBeneath(asked.path, folder.path)) || ((permissions.indexOf(all) !== -1 || permissions.indexOf("filesystem_write") !== -1) && (folders ?? []).some(folder => PluginGrants.isBeneath(asked.path, folder))));
}

// { kind, value } of a permission for one thing, null for one that is a name.
function parts(name) {
    const match = _PARTS.exec(name);
    return match ? {
        kind: match[1],
        value: match[2]
    } : null;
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
function listed(declared, detected, wants, granted, kept, besides) {
    const stated = _names(declared);
    const seen = _names(detected);
    const allowed = _names(granted);
    const lasting = _names(kept);
    const extra = besides ?? optional(wants);
    return _ordered(wants.concat(extra)).map(name => ({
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

function isFull(permissions, plugin) {
    return permissions.some(name => isFullAccess(name, plugin));
}

function isOpen(permissions) {
    return permissions.some(name => OPEN.indexOf(name) !== -1);
}

// The grants a list of permissions comes to, in the form PluginGrants checks requests
// against. Null for a plugin that may run any command, whose worker is open. `folders` are the user's
// document folders, as "~/Pictures": what the two file permissions are about.
function grants(permissions, folders) {
    if (isOpen(permissions))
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
    for (const name of permissions) {
        const folder = folderOf(name);
        if (folder)
            out.push(Object.assign(folder, {
                kind: "fs",
                asked: true
            }));
        const service = /^dbus:(session|system):(.+)$/.exec(name);
        if (service)
            out.push({
                kind: "dbus",
                bus: service[1],
                name: service[2]
            });
    }
    return out;
}

// Which worker a plugin runs in. Plugins in one worker can reach each other, so they share
// one only where that gives none of them anything: all of them may run any command,
// or none of them has a way to send what it finds anywhere. A plugin with the network and
// nothing more could send off another's settings, and gets a worker of its own, as does
// one whose manifest lists its own grants and one the user set apart.
function workerKey(pluginId, permissions, options) {
    const renderer = options?.software ? "software" : "gpu";
    if (options?.ownGrants || options?.alone)
        return "plugin:" + pluginId;
    // Whether its plugins may open windows is settled for a worker when it starts.
    if (isOpen(permissions))
        return "full:" + renderer + (permissions.indexOf("windows") !== -1 ? ":windows" : "");
    // What is allowed one plugin by name is not for the others of a worker.
    if (permissions.some(name => name === "network" || name === "local_network" || _PARTS.test(name)))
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
