.pragma library

// Whether a plugin's code can run outside of the shell, told from what it mentions. A plugin
// reaches the shell's own singletons, modules and window types by name, and a worker has
// stand-ins for some of them and not for others. Nothing of the plugin is run to find out.

// What `grep -oE` picks out of a line, and tokens() below picks the same way: an import, a
// Name.member, a service that is assigned as a whole, a Name {, a quoted file name, a request
// or an address on the network, a member of a service a plugin is handed, what is asked of the
// shell's daemon by name, the cameras, and a member a plugin looks for before it uses it. The
// first one takes the rest of a line that is a comment, so that nothing in it is a find. What a
// plugin runs and which files it names is PluginScan's to find.
const PATTERNS = ["(^|[[:space:]])//.*", "^[[:space:]]*import[[:space:]]+(\"[^\"]+\"([[:space:]]+as[[:space:]]+[A-Z][A-Za-z0-9_]*)?|[A-Za-z][A-Za-z0-9_.]*)", "(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[?]?\\.[A-Za-z_][A-Za-z0-9_]*", "[:=?][[:space:]]*[A-Z][A-Za-z0-9_]*(Service|Controller)([?]?\\.[A-Za-z_][A-Za-z0-9_]*)?", "(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[[:space:]]*\\{", "[\"'][^\"'[:space:]]+\\.(qml|js)[\"']", "XMLHttpRequest|[\"'](https?|wss?)://[A-Za-z0-9.:_-]*", "(^|[^A-Za-z0-9_])(pluginService|popoutService)[?]?\\.[A-Za-z_][A-Za-z0-9_]*", "(^|[^A-Za-z0-9_.])imageUrl[[:space:]]*:", "(([:=?][[:space:]]*|^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[?]?\\.)?sendRequest\\([[:space:]]*[\"'][A-Za-z0-9_.]+[\"']", "videoInputs|defaultVideoInput", "(^|[^A-Za-z0-9_.])(typeof[[:space:]]+|Array\\.isArray\\()[A-Z][A-Za-z0-9_]*[?]?\\.[A-Za-z_][A-Za-z0-9_]*", "(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[?]?\\.[A-Za-z_][A-Za-z0-9_]*[?]\\.\\("];

const MATCHERS = [/(^|\s)\/\/.*/g, /^[ \t]*import[ \t]+("[^"]+"([ \t]+as[ \t]+[A-Z][A-Za-z0-9_]*)?|[A-Za-z][A-Za-z0-9_.]*)/g, /(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[?]?\.[A-Za-z_][A-Za-z0-9_]*/g, /[:=?]\s*[A-Z][A-Za-z0-9_]*(?:Service|Controller)(?:[?]?\.[A-Za-z_][A-Za-z0-9_]*)?/g, /(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[ \t]*\{/g, /["'][^"'\s]+\.(qml|js)["']/g, /XMLHttpRequest|["'](?:https?|wss?):\/\/[A-Za-z0-9.:_-]*/g, /(?:^|[^A-Za-z0-9_])(?:pluginService|popoutService)[?]?\.[A-Za-z_][A-Za-z0-9_]*/g, /(?:^|[^A-Za-z0-9_.])imageUrl\s*:/g, /(?:(?:[:=?]\s*|^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[?]?\.)?sendRequest\(\s*["'][A-Za-z0-9_.]+["']/g, /videoInputs|defaultVideoInput/g, /(^|[^A-Za-z0-9_.])(typeof\s+|Array\.isArray\()[A-Z][A-Za-z0-9_]*[?]?\.[A-Za-z_][A-Za-z0-9_]*/g, /(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[?]?\.[A-Za-z_][A-Za-z0-9_]*\?\.\(/g];

// Modules of the runtime that work without the session's services or the real compositor, and
// the ones a worker has a stand-in of (PluginRuntime/Quickshell).
const QUICKSHELL_MODULES = ["Quickshell", "Quickshell.Io", "Quickshell.Widgets", "Quickshell.Sandbox", "Quickshell.Wayland", "Quickshell.Services.Mpris", "Quickshell.Services.Pipewire", "Quickshell.Services.UPower", "Quickshell.Hyprland", "Quickshell.X11", "Quickshell.Bluetooth", "Quickshell.WindowManager"];
// What the stand-ins show comes from these services of the shell's, by the name a plugin
// reads it under. Only what a plugin uses is sent to its worker.
const STAND_IN_USES = {
    Mpris: ["MprisController"],
    Pipewire: ["Pipewire", "AudioService"],
    UPower: ["UPower"],
    PowerProfiles: ["PowerProfiles"],
    Hyprland: ["Hyprland", "CompositorService"],
    ToplevelManager: ["CompositorService"],
    "AudioService.getAvailableSinks": ["Pipewire"],
    "AudioService.pipewireNodes": ["Pipewire"],
    "AudioService.pipewireReady": ["Pipewire"],
    "AudioService.typedSinks": ["Pipewire"],
    "AudioService.typedSources": ["Pipewire"],
    "SettingsData.dockReservationForEdge": ["ShellLayout"],
    "SettingsData.barConfigs": ["BarSettings"],
    "SettingsData.barConfigsChanged": ["BarSettings"],
    "SettingsData.barConfigCoversScreen": ["BarSettings"],
    "SettingsData.controlCenterWidgets": ["BarSettings"],
    "SettingsData.controlCenterWidgetsChanged": ["BarSettings"],
    "SettingsData.frameBarSize": ["BarSettings"],
    "SettingsData.frameEnabled": ["BarSettings"],
    "SettingsData.frameEnabledChanged": ["BarSettings"],
    "SettingsData.frameThickness": ["BarSettings"],
    "SettingsData.getBarConfig": ["BarSettings"],
    "SettingsData.getPrimaryBarConfig": ["BarSettings"],
    "SettingsData.isBarIpcRevealed": ["BarSettings"],
    "SettingsData.setBarIpcReveal": ["BarSettings"],
    "SessionData.hiddenInputDeviceNames": ["HiddenDevices"],
    "SessionData.hiddenOutputDeviceNames": ["HiddenDevices"],
    "SessionData.resolveTerminal": ["MuxService"],
    ClipboardService: ["CompositorService"],
    PowerProfileWatcher: ["PowerProfiles"],
    TrackArtService: ["MprisController"],
    VPNService: ["DMSNetworkService"]
};
// What of those modules the stand-ins lack: who records what, sound itself, and keys of the
// compositor's.
const STAND_IN_LACKS = ["XPanelWindow", "Bluetooth", "BluetoothDeviceState", "BluetoothAdapterState", "PwNodeLinkTracker", "PwNodePeakMonitor", "PwLinkState", "PwAudioChannel", "Pipewire.links", "Pipewire.linkGroups", "GlobalShortcut"];
// Windows a worker cannot have. A panel or a floating window of its own it can: the shell
// shows it in a window of the shell's. The lock screen it cannot.
const WINDOW_TYPES = ["WlSessionLock", "WlSessionLockSurface"];
// What Quickshell.Wayland has that asks the user's compositor directly, which a worker is
// not connected to: what is on the screen, whether the user is idle.
const WAYLAND_ONLY = ["ScreencopyView", "ShortcutInhibitor"];

// What DMSService.sendRequest() does in a worker, by the names the daemon has for it. BrokerRequests
// checks each of them. Any other fails there.
const REQUESTS = ["clipboard.clearHistory", "clipboard.copy", "clipboard.copyEntry", "clipboard.copyFile", "clipboard.copyFileContents", "clipboard.deleteEntry", "clipboard.getConfig", "clipboard.getEntry", "clipboard.getHistory", "clipboard.getPinnedCount", "clipboard.getState", "clipboard.paste", "clipboard.pinEntry", "clipboard.search", "clipboard.unpinEntry", "mime.appsForMime", "mime.getDefault", "mime.handlersForMime", "mime.queryDefaults", "weather.get"];
// What the daemon's names begin with. A sendRequest() with another is a function of the plugin's own.
const DAEMON = ["apppicker", "bluetooth", "brightness", "browser", "clipboard", "cups", "dbus", "dgop", "drives", "evdev", "fcitx5", "files", "firewall", "freedesktop", "globalshortcuts", "location", "loginctl", "lyrics", "matugen", "mime", "network", "notify", "plugins", "registries", "rfkill", "shell", "sysupdate", "tailscale", "theme", "themes", "wallpaper", "wayland", "weather", "wellbeing", "wlroutput"];

const _MAX_ENTRIES = 2000;
// A message to a worker holds 4 MiB.
const _MAX_DATA = 4000000;

// What is passed on of the values a request came with, or null if one is not as the method
// takes it.
function requestParams(method, given) {
    const params = given && typeof given === "object" ? given : {};
    const mime = value => typeof value === "string" && value.length <= 128 && /^[A-Za-z0-9][A-Za-z0-9.+-]*\/[A-Za-z0-9*][A-Za-z0-9.+*-]*$/.test(value);
    const out = {};
    switch (method) {
    case "clipboard.getEntry":
    case "clipboard.copyEntry":
    case "clipboard.deleteEntry":
    case "clipboard.pinEntry":
    case "clipboard.unpinEntry":
        if (!Number.isSafeInteger(params.id) || params.id <= 0)
            return null;
        out.id = params.id;
        if (method === "clipboard.copyEntry" && params.textOnly === true)
            out.textOnly = true;
        return out;
    case "clipboard.search":
        out.limit = Number.isFinite(params.limit) && params.limit >= 1 ? Math.min(_MAX_ENTRIES, Math.floor(params.limit)) : 50;
        out.offset = Number.isFinite(params.offset) ? Math.max(0, Math.min(1000000, Math.floor(params.offset))) : 0;
        for (const name of ["query", "type", "mimeType"]) {
            if (typeof params[name] === "string")
                out[name] = params[name].slice(0, 256);
        }
        for (const name of ["isImage", "pinned"]) {
            if (typeof params[name] === "boolean")
                out[name] = params[name];
        }
        for (const name of ["before", "after"]) {
            if (Number.isSafeInteger(params[name]))
                out[name] = params[name];
        }
        return out;
    case "weather.get":
        // No finer than the weather is, which leaves little room to write in it.
        for (const [name, most] of [["latitude", 90], ["longitude", 180]]) {
            if (!Number.isFinite(params[name]) || Math.abs(params[name]) > most)
                return null;
            out[name] = Math.round(params[name] * 1000) / 1000;
        }
        // "plugin_<id>" is the command of another plugin.
        if (Array.isArray(params.providers))
            out.providers = params.providers.filter(name => typeof name === "string" && /^[a-z0-9_-]{1,32}$/.test(name) && !name.startsWith("plugin")).slice(0, 8);
        out.air_quality = params.air_quality === true;
        return out;
    case "mime.getDefault":
        if (mime(params.mimeType)) {
            out.mimeType = params.mimeType;
        } else if (params.mimeType === undefined && typeof params.path === "string") {
            // The type goes by the name. The daemon looks at the path too, for a directory.
            const name = params.path.substring(params.path.lastIndexOf("/") + 1);
            if (name === "" || name === "." || name === ".." || name.length > 255 || name.indexOf("\0") !== -1)
                return null;
            out.path = "/nonexistent/" + name;
        } else {
            return null;
        }
        return out;
    case "mime.appsForMime":
    case "mime.handlersForMime":
        return mime(params.mimeType) ? {
            mimeType: params.mimeType
        } : null;
    case "mime.queryDefaults":
        return Array.isArray(params.mimeTypes) && params.mimeTypes.length <= 64 && params.mimeTypes.every(mime) ? {
            mimeTypes: params.mimeTypes.slice()
        } : null;
    }
    return out;
}

// An answer that is too long for a worker, cut where it is a list. Null if it cannot be.
function requestAnswer(method, result) {
    if (method === "clipboard.getHistory" && Array.isArray(result))
        return result.slice(0, _MAX_ENTRIES);
    if (method === "clipboard.getEntry" && (result?.data?.length ?? 0) + (result?.altData?.length ?? 0) > _MAX_DATA)
        return null;
    return result ?? {};
}

// If a plugin may ask it: "yes", "ask" if the user has to allow it first, or "no". `has` is
// { open: may do anything, derived: has permissions rather than a manifest's own list,
// clipboardRead, weather }.
function requestAllowed(method, has) {
    const clipboard = method.startsWith("clipboard.");
    if (has.open)
        return "yes";
    // A manifest's own list has the clipboard, which is what was copied last, and no more.
    if (!has.derived)
        return (method === "clipboard.paste" && has.clipboardRead) || (method === "weather.get" && has.weather) ? "yes" : "no";
    return clipboard && !has.clipboardRead ? "ask" : "yes";
}

// Copies files to a directory of the shell's own, which is printed: $1 is where, $2 how much
// all of them may be, $3 how many directories follow that the files may be in, and then each
// file with the name to give it. A plugin could put a link to something else in the place of a
// file after it was looked at, so what is looked at is the file that was opened.
const _COPY = `umask 077
base=$1; left=$2; n=$3; shift 3
mkdir -p -- "$base" && out=$(mktemp -d -- "$base/XXXXXXXXXX") || exit 1
trap 'rm -rf -- "$out"' EXIT
i=0
roots=$n
while [ "$n" -gt 0 ]; do
    r=$(realpath -- "$1") && [ -n "$r" ] || r=/dev/null
    [ "$r" = / ] && r=
    eval "root$n=\\$r"
    n=$((n - 1)); shift
done
while [ $# -gt 1 ]; do
    [ -f "$1" ] || exit 2
    mkdir -- "$out/$i" || exit 1
    {
        [ -f /proc/self/fd/0 ] || exit 2
        real=$(readlink /proc/self/fd/0) || exit 2
        n=$roots; ok=
        while [ "$n" -gt 0 ]; do
            eval "r=\\$root$n"
            case $real in "$r"/*) ok=1 ;; esac
            n=$((n - 1))
        done
        [ -n "$ok" ] || exit 2
        head -c "$((left + 1))" > "$out/$i/$2" || exit 1
    } < "$1" || exit 2
    left=$((left - $(wc -c < "$out/$i/$2")))
    [ "$left" -ge 0 ] || exit 3
    i=$((i + 1)); shift 2
done
trap - EXIT
printf '%s' "$out"
ls -1t -- "$base" | tail -n +5 | while read -r old; do rm -rf -- "$base/$old"; done`;

// The command that does it for `files`, which may only be in `roots`. It ends with 2 if one is
// not, and with 3 if they are more than `most` bytes.
function copyCommand(base, most, roots, files) {
    const command = ["timeout", "20", "sh", "-c", _COPY, "plugin-copy", base, String(most), String(roots.length)].concat(roots);
    for (const file of files)
        command.push(file, file.substring(file.lastIndexOf("/") + 1));
    return command;
}

// Directories that are not part of what the shell loads, the same as PluginScan has.
const _ASIDE = ["tests", "test", "docs", "doc", "examples", "example", "demo", "demos", "node_modules", ".git", ".github", "screenshots"];

// The command that lists what the files of a plugin mention, a line per find: "file:token".
// By bytes, which grep is several times faster with.
function command(dir) {
    const aside = _ASIDE.map(name => "--exclude-dir=" + name).join(" ");
    return ["sh", "-c", "export LC_ALL=C; grep -arHoE --include='*.qml' --include='*.js' " + aside + " -e \"$2\" -- \"${1%/}/\" | grep -avE '\\.(qml|js):[[:space:]]*//' | sort -u", "plugin-scan", dir, PATTERNS.join("|")];
}

// "" for a comment.
function _token(raw) {
    const text = raw.trim();
    if (text.startsWith("//"))
        return "";
    if (text.startsWith("import"))
        return "import " + text.substring(6).trim();
    if (text === "videoInputs" || text === "defaultVideoInput")
        return "device camera";
    const asked = /sendRequest\(\s*["']([^"']+)["']$/.exec(text);
    if (asked)
        return "request " + asked[1];
    if (text === "XMLHttpRequest" || /^["'](https?|wss?):\/\//.test(text))
        return "net " + text.replace(/["']/g, "");
    // A launcher item's picture at an address, which the shell fetches for the plugin.
    if (/(^|[^A-Za-z0-9_.])imageUrl\s*:$/.test(text))
        return "net imageUrl";
    // The two services a plugin component is handed, by the names it is handed them under.
    const handed = /(pluginService|popoutService)[?]?\.([A-Za-z_][A-Za-z0-9_]*)$/.exec(text);
    if (handed)
        return "member " + (handed[1] === "pluginService" ? "PluginService." : "PopoutService.") + handed[2];
    if (text.startsWith("\"") || text.startsWith("'"))
        return "file " + text.slice(1, -1);
    const looked = /(?:typeof\s+|Array\.isArray\()([A-Z]\w*)\??\.(\w+)$/.exec(text) ?? /([A-Z]\w*)\??\.(\w+)\?\.\($/.exec(text);
    if (looked)
        return "guard " + looked[1] + "." + looked[2];
    const name = text.replace(/^[^A-Z]+/, "");
    if (name.endsWith("{"))
        return "type " + name.slice(0, -1).trim();
    return name.indexOf(".") === -1 ? "name " + name : "member " + name.replace("?.", ".");
}

// A file's finds, with "device camera" if it opens one: QtMultimedia's Camera, not another of
// that name.
function _withCamera(list) {
    return !_has(list, "device camera") && _has(list, "import QtMultimedia") && list.some(token => /^(type |member \w+\.)Camera$/.test(token)) ? list.concat(["device camera"]) : list;
}

// The same finds as the command makes, for one file's text.
function tokens(text) {
    const out = [];
    for (const line of text.split("\n")) {
        let position = 0;
        while (position <= line.length) {
            let best = null;
            for (const matcher of MATCHERS) {
                matcher.lastIndex = position;
                const match = matcher.exec(line);
                if (match && match[0].length > 0 && (!best || match.index < best.index || (match.index === best.index && match[0].length > best[0].length)))
                    best = match;
            }
            if (!best)
                break;
            const token = _token(best[0]);
            if (token)
                out.push(token);
            position = best.index + best[0].length;
        }
    }
    return _withCamera(out);
}

// The command's output as { file relative to dir: [token] }.
function parse(output, dir) {
    const found = {};
    const prefix = dir.endsWith("/") ? dir : dir + "/";
    for (const line of String(output || "").split("\n")) {
        const match = /^(.*?\.(?:qml|js)):(.*)$/.exec(line);
        if (!match || !match[1].startsWith(prefix))
            continue;
        const token = _token(match[2]);
        if (!token)
            continue;
        const file = match[1].substring(prefix.length);
        (found[file] = found[file] || []).push(token);
    }
    for (const file in found)
        found[file] = _withCamera(found[file]);
    return found;
}

function _join(dir, path) {
    const parts = dir ? dir.split("/") : [];
    for (const part of path.split("/")) {
        if (part === "" || part === ".")
            continue;
        if (part === "..")
            parts.pop();
        else
            parts.push(part);
    }
    return parts.join("/");
}

function _dirname(path) {
    const slash = path.lastIndexOf("/");
    return slash === -1 ? "" : path.substring(0, slash);
}

function _has(list, value) {
    return list.indexOf(value) !== -1;
}

// A type a worker has no file of, rather than one that does not work there.
function _isAbsent(api, name) {
    return Object.keys(api.ABSENT ?? {}).some(module => _has(api.ABSENT[module], name));
}

// What one file mentions that a worker does not have, added to `blockers`, and the shell
// singletons it uses, added to `uses`. `own` has the names of the types of its own that the
// file sees, which are what it gets where a worker has nothing of that name.
function _check(list, api, blockers, uses, own) {
    for (const token of list) {
        const space = token.indexOf(" ");
        const kind = token.substring(0, space);
        const text = token.substring(space + 1);
        if (kind === "import") {
            if (text.startsWith("\""))
                continue;
            const known = text.startsWith("qs.") ? _has(api.MODULES, text) : !text.startsWith("Quickshell") || _has(QUICKSHELL_MODULES, text);
            if (!known)
                blockers[text] = true;
        } else if (kind === "type") {
            if (_has(WINDOW_TYPES, text) || _has(WAYLAND_ONLY, text) || _has(STAND_IN_LACKS, text) || (_has(api.TYPES, text) && !(own[text] && _isAbsent(api, text))))
                blockers[text] = true;
        } else if (kind === "request") {
            if (!_has(DAEMON, text.split(".")[0]))
                continue;
            uses.DMSService = true;
            if (!_has(REQUESTS, text))
                blockers["DMSService " + text] = true;
        } else if (kind === "name") {
            // Handed on or listened to as a whole, which says nothing of what is used of it.
            if (_has(api.SHELL, text) && (api.SANDBOX[text] !== undefined || !own[text]))
                (api.SANDBOX[text] === undefined ? blockers : uses)[text] = true;
        } else if (kind === "guard") {
            // What a plugin does without if the shell is too old to have it, it does without in
            // a worker. That is about a member: a singleton that is not there is an error.
            const name = text.substring(0, text.indexOf("."));
            if (_has(api.SHELL, name) && api.SANDBOX[name] === undefined && !own[name])
                blockers[name] = true;
            else if (_has(api.SHELL, name))
                uses[name] = true;
            for (const service of (STAND_IN_USES[name] ?? []).concat(STAND_IN_USES[text] ?? []))
                uses[service] = true;
        } else if (kind === "member") {
            const dot = text.indexOf(".");
            const name = text.substring(0, dot);
            const member = text.substring(dot + 1);
            if (_has(WAYLAND_ONLY, name) || _has(STAND_IN_LACKS, name))
                blockers[name] = true;
            if (_has(STAND_IN_LACKS, text))
                blockers[text] = true;
            for (const service of (STAND_IN_USES[name] ?? []).concat(STAND_IN_USES[text] ?? []))
                uses[service] = true;
            if (!_has(api.SHELL, name))
                continue;
            const lacking = api.SANDBOX[name];
            if (lacking === undefined) {
                if (!own[name])
                    blockers[name] = true;
                continue;
            }
            uses[name] = true;
            if (_has(list, "guard " + text))
                continue;
            if (_has(lacking, member) || (member.endsWith("Changed") && _has(lacking, member.slice(0, -7))))
                blockers[name + "." + member] = true;
        }
    }
}

// What the plugin's surfaces reach: the files they name, and every QML file of their own
// directories and of the ones they import. A type or a singleton of a directory is there
// for all of it by its bare name, which is not something the scan picks out. Each with the
// names it sees of its own: { file: { name: true } }.
function _reachable(found, entries) {
    const reached = {};
    const inDir = {};
    // A manifest may name its files as addresses, "./Widget.qml?v=2", or from "/".
    const queue = entries.map(entry => _join("", String(entry).replace(/[?#].*$/, "")));
    while (queue.length > 0) {
        const file = queue.pop();
        if (reached[file] || !found[file])
            continue;
        const own = reached[file] = {};
        const here = _dirname(file);
        const dirs = [here];
        for (const token of found[file]) {
            const space = token.indexOf(" ");
            const kind = token.substring(0, space);
            const text = token.substring(space + 1);
            if (kind === "import" && text.startsWith("\"")) {
                const end = text.lastIndexOf("\"");
                const path = _join(here, text.substring(1, end));
                // What it is imported as is what the name means in this file.
                const alias = /\s(\w+)$/.exec(text.substring(end + 1));
                if (alias)
                    own[alias[1]] = true;
                if (path.endsWith(".js"))
                    queue.push(path);
                else
                    dirs.push(path);
            } else if (kind === "file") {
                queue.push(_join(here, text));
            }
        }
        for (const dir of dirs) {
            const files = inDir[dir] ?? (inDir[dir] = Object.keys(found).filter(other => other.endsWith(".qml") && _dirname(other) === dir));
            for (const other of files) {
                own[other.substring(other.lastIndexOf("/") + 1, other.length - 4)] = true;
                queue.push(other);
            }
        }
    }
    return reached;
}

// { blockers: [what a worker does not have], uses: [shell singletons the plugin reads] } for
// the plugin whose surfaces are the files in `entries`, relative to its directory. `hasDesktop`
// is if one of them is a desktop widget.
function analyze(found, entries, api, hasDesktop) {
    const blockers = {};
    const uses = {};
    const reached = _reachable(found, entries);
    for (const file in reached)
        _check(found[file], api, blockers, uses, reached[file]);
    // A worker sees the plugin's own desktop widgets. A plugin without any is after the others'.
    if (hasDesktop === false && Object.keys(reached).some(file => _has(found[file], "member SettingsData.updateDesktopWidgetInstance")))
        blockers["SettingsData.updateDesktopWidgetInstance"] = true;
    return {
        blockers: Object.keys(blockers).sort(),
        uses: Object.keys(uses).sort()
    };
}
