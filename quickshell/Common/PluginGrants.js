.pragma library
.import "PluginCommands.js" as PluginCommands

// What a plugin that lists `grants` in plugin.json may reach outside of its own process:
// shown to the user, enforced by the shell. Pure functions, the manifest in and a decision out.

const ID = /^[a-zA-Z][a-zA-Z0-9_.-]{0,63}$/;
const PLACEHOLDER = /\{([a-zA-Z][a-zA-Z0-9_]*):(string|int|number|path)\}/g;
const HOST = /^(\*\.)?([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]([a-z0-9-]{0,61}[a-z0-9])?$/;

const MAX_GRANTS = 32;
const MAX_ARGV = 32;
const MAX_ARG_LENGTH = 4096;
const MAX_REASON = 200;
const DEFAULT_TIMEOUT = 10000;
const MAX_TIMEOUT = 60000;

// Programs that run what they are handed. An exec grant on one is full access whatever its
// arguments are.
const BROAD_PROGRAMS = ["sh", "bash", "zsh", "fish", "dash", "ksh", "csh", "tcsh", "busybox", "env", "sudo", "doas", "pkexec", "su", "xargs", "find", "nohup", "setsid", "timeout", "nice", "ionice", "stdbuf", "script", "watch", "strace", "gdb", "perl", "ruby", "node", "deno", "bun", "lua", "luajit", "php", "tclsh", "awk", "gawk", "mawk", "sed", "make", "systemd-run", "systemctl", "flatpak", "distrobox", "toolbox", "nix", "nix-shell", "docker", "podman", "ssh", "scp", "rsync", "curl", "wget", "nc", "ncat", "socat", "telnet", "ftp", "dms", "qs", "quickshell", "busctl", "dbus-send", "gdbus", "qdbus", "qdbus6", "gio", "xdg-open", "kitty", "foot", "alacritty", "wezterm", "ghostty", "tmux", "screen", "git", "tar", "vim", "nvim", "emacs", "tee", "dd", "cp", "mv", "ln", "install", "chmod", "rm"];
const SYSTEM_PREFIXES = ["/usr/", "/bin/", "/sbin/", "/opt/", "/nix/store/", "/run/current-system/", "/gnu/store/"];
// Services whose calls are about one thing each.
const NARROW_BUS_NAMES = ["org.mpris.MediaPlayer2", "org.kde.kdeconnect", "org.freedesktop.UPower", "org.bluez", "org.freedesktop.Notifications", "org.freedesktop.hostname1", "org.freedesktop.timedate1", "net.hadess.PowerProfiles", "org.freedesktop.UPower.PowerProfiles", "org.freedesktop.GeoClue2", "net.hadess.SensorProxy", "org.kde.StatusNotifierItem", "org.kde.StatusNotifierWatcher", "org.freedesktop.FileManager1", "org.freedesktop.ScreenSaver", "org.fcitx.Fcitx5", "org.clight.clight", "org.clightd.clightd", "xyz.ljones.Asusd", "org.scx.Loader", "ca.andyholmes.Valent", "dev.duxlabs.connect.daemon", "org.gnome.Mutter.IdleMonitor", "org.gnome.SettingsDaemon.Color"];
// dms subcommands that do one thing with their arguments. The rest of dms can run anything.
const NARROW_DMS = ["notify", "color"];
// Variables that make a program load or run something of the caller's choosing.
const LOADER_ENV = /^(LD_|DYLD_|PATH$|HOME$|SHELL$|IFS$|ENV$|BASH_ENV$|PROMPT_COMMAND$|PYTHON|PERL|RUBY|NODE_|LUA_|GCONV_PATH$|GIO_|GTK_|QT_|QML|XDG_|DBUS_|GIT_|EDITOR$|VISUAL$|PAGER$|BROWSER$|TERM$|DISPLAY$|WAYLAND_|XAUTHORITY$)/;
const ENV_NAME = /^[A-Za-z_][A-Za-z0-9_]{0,63}$/;
const BUS_NAME = /^([A-Za-z_][A-Za-z0-9_-]*)(\.[A-Za-z_][A-Za-z0-9_-]*)+(\.\*)?$/;
// Services that hand out whatever their caller asks for: units to run, secrets, other sandboxes.
const BROAD_BUS_NAMES = ["org.freedesktop.DBus", "org.freedesktop.systemd1", "org.freedesktop.secrets", "org.freedesktop.Flatpak", "org.freedesktop.PolicyKit1", "org.freedesktop.impl.portal", "org.freedesktop.portal", "org.gnome.keyring", "org.kde.kwalletd", "org.gnome.Shell", "org.freedesktop.login1", "org.freedesktop.PackageKit", "org.freedesktop.UDisks2", "org.bluez.obex"];
// What the shell knows that a plugin has to ask for. Each name is one group in PluginShared.js.
const STATE_NAMES = ["apps", "audio", "battery", "compositor", "display", "media", "network", "notifications", "session", "system", "wallpaper", "weather"];

function _isObject(value) {
    return !!value && typeof value === "object" && !Array.isArray(value);
}

function _list(value) {
    if (!value || typeof value !== "object" || typeof value.length !== "number")
        return null;
    const out = [];
    for (let i = 0; i < value.length; i++)
        out.push(value[i]);
    return out;
}

function _reason(value) {
    return typeof value === "string" ? value.trim().slice(0, MAX_REASON) : "";
}

function _basename(path) {
    return path.substring(path.lastIndexOf("/") + 1);
}

// "/a/b" is beneath "/a" and beneath itself.
function isBeneath(path, parent) {
    if (parent === "/")
        return true;
    return path === parent || path.startsWith(parent + "/");
}

function isCleanPath(path) {
    if (typeof path !== "string" || !path.startsWith("/") || path.indexOf("\0") !== -1)
        return false;
    if (path === "/")
        return true;
    if (path.endsWith("/"))
        return false;
    const parts = path.split("/").slice(1);
    return parts.every(part => part !== "" && part !== "." && part !== "..");
}

function _placeholders(text) {
    const found = [];
    PLACEHOLDER.lastIndex = 0;
    let match;
    while ((match = PLACEHOLDER.exec(text)) !== null)
        found.push({
            name: match[1],
            type: match[2]
        });
    return found;
}

function _normalizeExec(grant) {
    if (typeof grant.id !== "string" || !ID.test(grant.id))
        return "exec grant needs an id of letters, digits, '.', '_' and '-'";
    const argv = _list(grant.argv);
    if (!argv || argv.length === 0 || argv.length > MAX_ARGV)
        return "exec grant '" + grant.id + "' needs an argv list";
    const types = {};
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i];
        if (typeof arg !== "string" || arg.length > MAX_ARG_LENGTH || arg.indexOf("\0") !== -1)
            return "exec grant '" + grant.id + "' has an argument that is not a string";
        const found = _placeholders(arg);
        if (i === 0 && (found.length > 0 || arg === ""))
            return "exec grant '" + grant.id + "' must name a fixed program";
        // Whatever is left in braces after the known forms would otherwise reach the program as is.
        if (/\{[^}]*:[^}]*\}/.test(arg.replace(PLACEHOLDER, "")))
            return "exec grant '" + grant.id + "' has a placeholder of an unknown type";
        for (const placeholder of found) {
            if (types[placeholder.name] && types[placeholder.name] !== placeholder.type)
                return "exec grant '" + grant.id + "' uses '" + placeholder.name + "' with two types";
            types[placeholder.name] = placeholder.type;
        }
    }
    const program = argv[0];
    if (program.indexOf("/") !== -1 && !isCleanPath(program))
        return "exec grant '" + grant.id + "' must name a program on PATH or by absolute path";
    let timeout = DEFAULT_TIMEOUT;
    if (grant.timeout !== undefined) {
        if (typeof grant.timeout !== "number" || !(grant.timeout >= 100) || grant.timeout > MAX_TIMEOUT)
            return "exec grant '" + grant.id + "' has a timeout outside 100 to " + MAX_TIMEOUT + " ms";
        timeout = Math.round(grant.timeout);
    }
    const env = [];
    if (grant.env !== undefined) {
        const names = _list(grant.env);
        if (!names || names.length > 16)
            return "exec grant '" + grant.id + "' needs env to be a short list of variable names";
        for (const name of names) {
            if (typeof name !== "string" || !ENV_NAME.test(name))
                return "exec grant '" + grant.id + "' has an env entry that is not a variable name";
            if (env.indexOf(name) === -1)
                env.push(name);
        }
        env.sort();
    }
    return {
        kind: "exec",
        id: grant.id,
        argv: argv,
        timeout: timeout,
        // A Process the plugin keeps running is not cut off unless the manifest says when.
        timeoutSet: grant.timeout !== undefined,
        env: env,
        reason: _reason(grant.reason)
    };
}

function _normalizeClipboard(grant) {
    if (grant.mode !== "write" && grant.mode !== "read")
        return "clipboard grant needs \"mode\": \"write\" or \"read\"";
    return {
        kind: "clipboard",
        mode: grant.mode,
        reason: _reason(grant.reason)
    };
}

function _normalizeDbus(grant) {
    if (grant.bus !== "session" && grant.bus !== "system")
        return "dbus grant needs \"bus\": \"session\" or \"system\"";
    if (typeof grant.name !== "string" || grant.name.length > 255 || !BUS_NAME.test(grant.name))
        return "dbus grant needs the name of a service, like org.example.Service or org.example.*";
    return {
        kind: "dbus",
        bus: grant.bus,
        name: grant.name,
        reason: _reason(grant.reason)
    };
}

function _normalizeState(grant) {
    const names = _list(grant.names);
    if (!names || names.length === 0)
        return "state grant needs a names list";
    const out = [];
    for (const name of names) {
        if (STATE_NAMES.indexOf(name) === -1)
            return "state grant has an unknown name '" + name + "'";
        if (out.indexOf(name) === -1)
            out.push(name);
    }
    out.sort();
    return {
        kind: "state",
        names: out,
        reason: _reason(grant.reason)
    };
}

function _normalizeNetwork(grant) {
    const hosts = _list(grant.hosts);
    if (!hosts || hosts.length === 0 || hosts.length > 32)
        return "network grant needs a hosts list";
    const out = [];
    for (const host of hosts) {
        if (typeof host !== "string")
            return "network grant has a host that is not a string";
        const lower = host.toLowerCase();
        // Every host: what a search or a feed reader needs, and what sends anything anywhere.
        if (lower !== "*" && (lower.length > 253 || !HOST.test(lower)))
            return "network grant host '" + host + "' is not a host name";
        if (out.indexOf(lower) === -1)
            out.push(lower);
    }
    out.sort();
    return {
        kind: "network",
        hosts: out,
        reason: _reason(grant.reason)
    };
}

function _normalizeFs(grant) {
    if (grant.mode !== "read" && grant.mode !== "write")
        return "fs grant needs \"mode\": \"read\" or \"write\"";
    const path = grant.path;
    if (typeof path !== "string" || path === "")
        return "fs grant needs a path";
    const rooted = path === "~" || path.startsWith("~/") ? "/home" + path.substring(1) : path;
    if (!isCleanPath(rooted) || rooted === "/")
        return "fs grant path '" + path + "' must be '~/...' or absolute, without '.' or '..' parts";
    return {
        kind: "fs",
        path: path,
        mode: grant.mode,
        reason: _reason(grant.reason)
    };
}

// { grants: canonical list, errors: [text] }. Any error means the manifest is not loaded.
function normalize(manifest) {
    const errors = [];
    const grants = [];
    const raw = manifest ? manifest.grants : undefined;
    if (raw === undefined || raw === null)
        return {
            grants: grants,
            errors: errors
        };
    const list = _list(raw);
    if (!list) {
        errors.push("grants must be a list");
        return {
            grants: grants,
            errors: errors
        };
    }
    if (list.length > MAX_GRANTS)
        errors.push("more than " + MAX_GRANTS + " grants");
    const execIds = {};
    for (const entry of list) {
        if (!_isObject(entry)) {
            errors.push("a grant is not an object");
            continue;
        }
        let result;
        switch (entry.kind) {
        case "exec":
            result = _normalizeExec(entry);
            break;
        case "clipboard":
            result = _normalizeClipboard(entry);
            break;
        case "network":
            result = _normalizeNetwork(entry);
            break;
        case "fs":
            result = _normalizeFs(entry);
            break;
        case "dbus":
            result = _normalizeDbus(entry);
            break;
        case "state":
            result = _normalizeState(entry);
            break;
        default:
            result = "unknown grant kind '" + entry.kind + "'";
        }
        if (typeof result === "string") {
            errors.push(result);
            continue;
        }
        if (result.kind === "exec") {
            if (execIds[result.id]) {
                errors.push("two exec grants are named '" + result.id + "'");
                continue;
            }
            execIds[result.id] = true;
        }
        grants.push(result);
    }
    // What is in a directory the plugin may write is the plugin's to replace, with a link to
    // anywhere for one: a directory in it cannot be a grant of its own.
    const folders = grants.filter(grant => grant.kind === "fs");
    for (const outer of folders) {
        for (const inner of folders) {
            if (outer !== inner && outer.mode === "write" && isBeneath(inner.path, outer.path))
                errors.push("fs grant '" + inner.path + "' is in '" + outer.path + "', which is writable");
        }
    }
    // The shell's daemon runs a provider's command as the user, which no list holds it to.
    if (manifest.lyrics?.command || manifest.weather?.command)
        errors.push("a plugin that lists grants cannot provide lyrics or the weather");
    return {
        grants: grants,
        errors: errors
    };
}

function _hostCovered(host, approvedHosts) {
    return approvedHosts.some(pattern => pattern === host || pattern === "*" || (pattern.startsWith("*.") && !host.startsWith("*") && host.endsWith(pattern.substring(1))));
}

function _programName(program) {
    return _basename(program).toLowerCase();
}

// An exec grant that is not known to only show or set what its program is about: none of
// its arguments, as the manifest has them, makes it run another program, read or write a
// file it is pointed at, or change what the session does next. These run as the user, so a
// program that reads a file reads any of the user's.
function execIsBroad(grant) {
    // With one of these set, the program runs what the plugin points it at.
    if (grant.env.some(variable => LOADER_ENV.test(variable)))
        return true;
    return _lineIsBroad(grant.argv.map((arg, i) => i === 0 ? arg : arg.replace(PLACEHOLDER, (whole, placeholder, type) => type === "path" ? "/x" : type === "string" ? "x" : "1")));
}

function _lineIsBroad(argv) {
    const program = argv[0];
    const name = _programName(program);
    const args = argv.slice(1);
    if (name === "dms")
        return program !== "dms" || NARROW_DMS.indexOf(args[0]) === -1 || (args[0] === "notify" && !PluginCommands.notifyIsNarrow(args.slice(1)));
    // A program by path outside the system's own directories is one the plugin, or anything
    // else running as the user, can replace.
    if (program.indexOf("/") !== -1 && !SYSTEM_PREFIXES.some(prefix => program.startsWith(prefix)))
        return true;
    return BROAD_PROGRAMS.indexOf(name) !== -1 || !PluginCommands.isNarrow(name, args);
}

// A service that does for its caller what the caller could not do from inside a sandbox, or that
// nobody looked at.
function dbusIsBroad(grant) {
    const name = grant.name.endsWith(".*") ? grant.name.slice(0, -2) : grant.name;
    if (!NARROW_BUS_NAMES.some(narrow => name === narrow || name.startsWith(narrow + ".")))
        return true;
    return BROAD_BUS_NAMES.some(broad => name === broad || name.startsWith(broad + ".") || (grant.name.endsWith(".*") && broad.startsWith(name + ".")));
}

// One that is known to do anything it is asked, by its name.
function servesAnything(name) {
    const base = name.endsWith(".*") ? name.slice(0, -2) : name;
    return BROAD_BUS_NAMES.some(broad => base === broad || base.startsWith(broad + "."));
}

function isBroad(grant) {
    switch (grant.kind) {
    case "exec":
        return execIsBroad(grant);
    case "dbus":
        return dbusIsBroad(grant);
    }
    return false;
}

function hasBroadAccess(grants) {
    return grants.some(isBroad);
}

function findExec(grants, id) {
    for (const grant of grants) {
        if (grant.kind === "exec" && grant.id === id)
            return grant;
    }
    return null;
}

function _argValue(type, value, roots) {
    switch (type) {
    case "string":
        if (typeof value !== "string" || value.length > MAX_ARG_LENGTH || value.indexOf("\0") !== -1)
            return null;
        return value;
    case "int":
        if (typeof value === "number" && Number.isSafeInteger(value))
            return String(value);
        if (typeof value === "string" && /^-?[0-9]{1,15}$/.test(value))
            return value;
        return null;
    case "number":
        if (typeof value === "number" && isFinite(value))
            return String(value);
        if (typeof value === "string" && /^-?[0-9]{1,15}(\.[0-9]{1,15})?$/.test(value))
            return value;
        return null;
    case "path":
        if (!isCleanPath(value) || value.length > MAX_ARG_LENGTH)
            return null;
        if (!roots.some(root => isBeneath(value, root)))
            return null;
        return value;
    }
    return null;
}

// The command line for a call, or why the call is refused.
// roots: the directories a path argument may point into.
function buildArgv(grant, args, roots) {
    const values = _isObject(args) ? args : {};
    const used = {};
    const argv = [];
    // The paths among the values. They fit the roots as written; where they lead is the
    // caller's to check before the command runs.
    const paths = [];
    let afterSeparator = false;
    for (let i = 0; i < grant.argv.length; i++) {
        const template = grant.argv[i];
        let failure = "";
        PLACEHOLDER.lastIndex = 0;
        const arg = template.replace(PLACEHOLDER, (whole, name, type, offset) => {
            if (!(name in values)) {
                failure = "missing argument '" + name + "'";
                return "";
            }
            const text = _argValue(type, values[name], roots || []);
            if (text === null) {
                failure = "argument '" + name + "' is not a valid " + type;
                return "";
            }
            // A value at the start of an argument would be read as an option. After "--" the
            // program takes everything as an operand.
            if (offset === 0 && text.startsWith("-") && !afterSeparator && type !== "int" && type !== "number") {
                failure = "argument '" + name + "' starts with '-' and the grant has no '--' before it";
                return "";
            }
            used[name] = true;
            if (type === "path")
                paths.push(text);
            return text;
        });
        if (failure)
            return {
                error: failure
            };
        if (template === "--")
            afterSeparator = true;
        argv.push(arg);
    }
    for (const name in values) {
        if (!used[name])
            return {
                error: "unknown argument '" + name + "'"
            };
    }
    // The user was told what the command does by its template.
    if (!execIsBroad(grant) && _lineIsBroad(argv))
        return {
            error: "with these arguments the command does more than the grant says"
        };
    return {
        argv: argv,
        paths: paths
    };
}

// One argument against its template: the placeholder values, or null if it does not fit.
function _matchArg(template, arg, values, types) {
    const names = [];
    let pattern = "^";
    let last = 0;
    PLACEHOLDER.lastIndex = 0;
    let match;
    while ((match = PLACEHOLDER.exec(template)) !== null) {
        pattern += template.substring(last, match.index).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        pattern += match[2] === "int" ? "(-?[0-9]{1,15})" : match[2] === "number" ? "(-?[0-9]{1,15}(?:\\.[0-9]{1,15})?)" : "([\\s\\S]*)";
        names.push(match[1]);
        types[match[1]] = match[2];
        last = match.index + match[0].length;
    }
    pattern += template.substring(last).replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "$";
    const found = new RegExp(pattern).exec(arg);
    if (!found)
        return false;
    for (let i = 0; i < names.length; i++) {
        const value = found[i + 1];
        if (names[i] in values && values[names[i]] !== value)
            return false;
        values[names[i]] = value;
    }
    return true;
}

// The exec grant a command line written out by the plugin fits, for a plugin that runs its
// commands with Process instead of naming a grant. { grant, argv } or { error }.
// The command line that runs is rebuilt from the grant, so what holds for buildArgv holds here.
function matchArgv(grants, command, roots) {
    const asked = _list(command);
    if (!asked || asked.length === 0 || asked.length > MAX_ARGV || asked.some(arg => typeof arg !== "string"))
        return {
            error: "not a command line"
        };
    let reason = "";
    for (const grant of grants) {
        if (grant.kind !== "exec" || grant.argv.length !== asked.length || grant.argv[0] !== asked[0])
            continue;
        const values = {};
        const types = {};
        let fits = true;
        for (let i = 1; i < asked.length && fits; i++)
            fits = _matchArg(grant.argv[i], asked[i], values, types);
        if (!fits)
            continue;
        const built = buildArgv(grant, values, roots);
        if (built.error) {
            reason = built.error;
            continue;
        }
        return {
            grant: grant,
            argv: built.argv,
            paths: built.paths
        };
    }
    return {
        error: reason || "no exec grant for this command"
    };
}

// The variables of an environment the grant lets the plugin set.
function allowedEnv(grant, environment) {
    const out = {};
    if (!_isObject(environment))
        return out;
    for (const name of grant.env) {
        const value = environment[name];
        if (typeof value === "string" && value.length <= 65536 && value.indexOf("\0") === -1)
            out[name] = value;
    }
    return out;
}

// The name of a program given by its name or as a file of the system's: "" for a file
// anywhere else, which is not the program of that name.
function _systemProgram(program) {
    const match = /^(?:\/usr\/bin\/|\/bin\/|\/usr\/local\/bin\/)?([^\/]+)$/.exec(program);
    return match ? match[1] : "";
}

// What a command line does to the clipboard, when it is one of the usual ways to reach it:
// { mode: "write", text } or { mode: "write", url } or { mode: "read" }, the last two with
// the `argv` to run for it. Null for anything else. The program is a name and never a path:
// which file runs for the name is the shell's to say, and a plugin can make a file of any
// name.
function clipboardCommand(command) {
    const argv = _list(command);
    if (!argv || argv.some(arg => typeof arg !== "string"))
        return null;
    const program = _systemProgram(argv[0] || "");
    if (program === "dms" && argv[1] === "cl") {
        if (argv[2] === "copy" && argv.length === 4 && !argv[3].startsWith("-"))
            return {
                mode: "write",
                text: argv[3]
            };
        if (argv[2] === "copy" && argv.length === 5 && argv[3] === "--")
            return {
                mode: "write",
                text: argv[4]
            };
        // Fetched by the shell's program, which is told to hold to what a plugin's own
        // requests are held to.
        if (argv[2] === "copy" && argv.length === 5 && (argv[3] === "--download" || argv[3] === "-d"))
            return {
                mode: "write",
                url: argv[4],
                argv: ["dms", "cl", "copy", "--download", "--public", argv[4]]
            };
        if (argv[2] === "paste" && argv.length === 3)
            return {
                mode: "read",
                argv: ["dms", "cl", "paste"]
            };
        return null;
    }
    if (program === "wl-copy") {
        if (argv.length === 2 && !argv[1].startsWith("-"))
            return {
                mode: "write",
                text: argv[1]
            };
        if (argv.length === 3 && argv[1] === "--")
            return {
                mode: "write",
                text: argv[2]
            };
        return null;
    }
    if (program === "wl-paste" && (argv.length === 1 || (argv.length === 2 && (argv[1] === "-n" || argv[1] === "--no-newline"))))
        return {
            mode: "read",
            argv: ["wl-paste"].concat(argv.slice(1))
        };
    return null;
}

// If the plugin may talk to this service on this bus.
function dbusAllowed(grants, bus, name) {
    if (typeof name !== "string" || name === "")
        return false;
    // "org.example.*" is org.example and every name under it.
    return grants.some(grant => grant.kind === "dbus" && grant.bus === bus && (grant.name === name || (grant.name.endsWith(".*") && (name === grant.name.slice(0, -2) || name.startsWith(grant.name.slice(0, -1))))));
}

const DBUS_PATH = /^\/([A-Za-z0-9_]+(\/[A-Za-z0-9_]+)*)?$/;
const DBUS_INTERFACE = /^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)+$/;
const DBUS_MEMBER = /^[A-Za-z_][A-Za-z0-9_]*$/;
const DBUS_REQUESTS = ["call", "getProperty", "setProperty", "getAllProperties", "introspect", "listNames", "subscribe"];

function _dbusText(value, pattern, optional) {
    if (optional && (value === undefined || value === null || value === ""))
        return "";
    return typeof value === "string" && value.length <= 255 && pattern.test(value) ? value : null;
}

const DBUS_DRIVER = "org.freedesktop.DBus";

// The bus itself, for a plugin without a grant on it: enough to tell whether a service the
// plugin was granted is there, and to hear it come and go. The result carries `driver`:
// "owner" when the signals to pass on are the ones about a granted name, "names" when the
// answer is a list to cut down to the granted names.
function _dbusDriverRequest(grants, what, a, out) {
    const refused = {
        error: "no dbus grant for " + DBUS_DRIVER
    };
    if (!grants.some(grant => grant.kind === "dbus" && grant.bus === a.bus))
        return refused;
    if ((a.path !== undefined && a.path !== null && a.path !== "" && a.path !== "/" && a.path !== "/org/freedesktop/DBus") || (a.interface !== undefined && a.interface !== null && a.interface !== "" && a.interface !== DBUS_DRIVER))
        return refused;
    out.path = "/org/freedesktop/DBus";
    out.interface = DBUS_DRIVER;
    if (what === "subscribe") {
        if (a.member !== "NameOwnerChanged")
            return refused;
        out.sender = DBUS_DRIVER;
        out.member = a.member;
        out.driver = "owner";
        return out;
    }
    if (what !== "call")
        return refused;
    out.dest = DBUS_DRIVER;
    out.method = a.method;
    const list = _list(a.args) || [];
    if (a.method === "NameHasOwner" || a.method === "GetNameOwner") {
        if (list.length !== 1 || !dbusAllowed(grants, a.bus, list[0]))
            return refused;
        out.args = [list[0]];
        return out;
    }
    // Starting a granted service is what any call to it does anyway.
    if (a.method === "StartServiceByName") {
        if (list.length !== 2 || !dbusAllowed(grants, a.bus, list[0]) || typeof list[1] !== "number")
            return refused;
        out.args = [list[0], 0];
        return out;
    }
    if ((a.method === "ListNames" || a.method === "ListActivatableNames") && list.length === 0) {
        out.args = [];
        out.driver = "names";
        return out;
    }
    return refused;
}

// What a D-Bus request of a plugin comes to, checked against its grants: the fields to pass
// on, or { error }. Every name, path and member is of the form D-Bus gives them, so none of
// them can add to the match rule a subscription is made of. `what` is one of DBUS_REQUESTS.
// The service a call to the bus itself is about, "" if it is about none.
function askedOfDriver(args) {
    const name = ["NameHasOwner", "GetNameOwner", "StartServiceByName"].indexOf(args?.method) !== -1 ? _list(args.args)?.[0] : "";
    return typeof name === "string" && name !== DBUS_DRIVER ? name : "";
}

function dbusRequest(grants, what, args) {
    const a = _isObject(args) ? args : {};
    if (DBUS_REQUESTS.indexOf(what) === -1)
        return {
            error: "not a D-Bus request"
        };
    if (a.bus !== "session" && a.bus !== "system")
        return {
            error: "the bus is \"session\" or \"system\""
        };
    const out = {
        bus: a.bus
    };
    if (what === "listNames")
        return grants.some(grant => grant.kind === "dbus" && grant.bus === a.bus) ? out : {
            error: "no dbus grant for this bus"
        };
    const subscribe = what === "subscribe";
    // A subscription without a sender would hear every service on the bus.
    const peer = subscribe ? a.sender : a.dest;
    if (peer === DBUS_DRIVER && !dbusAllowed(grants, a.bus, peer))
        return _dbusDriverRequest(grants, what, a, out);
    if (typeof peer !== "string" || !BUS_NAME.test(peer) || peer.endsWith(".*") || !dbusAllowed(grants, a.bus, peer))
        return {
            error: "no dbus grant for " + (typeof peer === "string" && peer !== "" ? peer.slice(0, 255) : "a request without a service name")
        };
    out[subscribe ? "sender" : "dest"] = peer;
    out.path = _dbusText(a.path, DBUS_PATH, subscribe || what === "introspect");
    if (what !== "introspect")
        out.interface = _dbusText(a.interface, DBUS_INTERFACE, subscribe);
    if (what === "call")
        out.method = _dbusText(a.method, DBUS_MEMBER, false);
    if (what === "getProperty" || what === "setProperty")
        out.property = _dbusText(a.property, DBUS_MEMBER, false);
    if (subscribe)
        out.member = _dbusText(a.member, DBUS_MEMBER, true);
    for (const field in out) {
        if (out[field] === null)
            return {
                error: "not a D-Bus " + field
            };
    }
    if (what === "call" && (PluginCommands.DBUS_LOADS[peer] ?? []).indexOf(out.method) !== -1)
        return {
            error: "a plugin may not call " + out.method + " of " + peer
        };
    if (what === "call") {
        const list = a.args === undefined || a.args === null ? [] : _list(a.args);
        if (!list || list.length > 32)
            return {
                error: "not a list of arguments"
            };
        out.args = list;
    }
    if (what === "setProperty") {
        if (a.value === undefined)
            return {
                error: "no value to set"
            };
        out.value = a.value;
    }
    return out;
}

function stateAllowed(grants, name) {
    return grants.some(grant => grant.kind === "state" && grant.names.indexOf(name) !== -1);
}

function clipboardAllowed(grants, mode) {
    return grants.some(grant => grant.kind === "clipboard" && grant.mode === mode);
}

// A list of grants as one text: the same for the same access, whatever is said about why,
// and different for any other. What the user agreed to is kept as this, in full: a short
// digest of it could be met by another list made to fit.
function identity(grants) {
    return JSON.stringify(sorted(grants).map(grant => {
        const copy = Object.assign({}, grant);
        delete copy.reason;
        return copy;
    }));
}

// Every host the network grants name, for the worker's own requests.
function networkHosts(grants) {
    const hosts = [];
    for (const grant of grants) {
        if (grant.kind !== "network")
            continue;
        for (const host of grant.hosts) {
            if (hosts.indexOf(host) === -1)
                hosts.push(host);
        }
    }
    return hosts;
}

// { host } when the URL is one the plugin may fetch, else { error }.
function checkUrl(grants, url) {
    if (typeof url !== "string" || url.length > 4096)
        return {
            error: "not a URL"
        };
    const match = /^https:\/\/([^\/?#@:\s\\]+)(?::([0-9]{1,5}))?(?:[\/?#]\S*)?$/i.exec(url);
    if (!match)
        return {
            error: "only https URLs without credentials can be fetched"
        };
    if (match[2] !== undefined && match[2] !== "443")
        return {
            error: "only the default https port can be used"
        };
    const host = match[1].toLowerCase();
    if (!HOST.test(host))
        return {
            error: "not a host name: " + host
        };
    const hosts = [];
    for (const grant of grants) {
        if (grant.kind === "network")
            for (const pattern of grant.hosts)
                hosts.push(pattern);
    }
    if (!_hostCovered(host, hosts))
        return {
            error: "host not granted: " + host
        };
    // Never the machine itself or the network it sits in, whatever the grant says.
    if (host === "localhost" || host.endsWith(".localhost") || host.endsWith(".local") || host.endsWith(".internal") || /^[0-9.]+$/.test(host))
        return {
            error: "not a public host: " + host
        };
    return {
        host: host,
        hosts: hosts
    };
}

// A picture a plugin names for the shell to show: "" unless it is one the plugin could
// have fetched or opened itself. The shell loads it as itself, so anything else would be
// the plugin reaching, through the shell, what it was not given.
function _picture(value, grants, roots) {
    if (typeof value !== "string" || value.length > 4096)
        return "";
    if (value.startsWith("/"))
        return value.length <= 1024 && !/[\x00-\x1f]/.test(value) && isCleanPath(value) && roots.some(root => isBeneath(value, root)) ? value : "";
    return checkUrl(grants, value).error ? "" : value;
}

function _icon(value, grants, roots) {
    if (typeof value !== "string" || value.length > 4096)
        return "";
    if (value.startsWith("material:") || value.startsWith("unicode:"))
        return value.slice(0, 128);
    if (value.startsWith("image:")) {
        const picture = _picture(value.substring(6), grants, roots);
        return picture ? "image:" + picture : "";
    }
    // A name of the icon theme, or a picture.
    return /^[A-Za-z0-9._+-]{1,128}$/.test(value) ? value : _picture(value, grants, roots);
}

function _short(value, most) {
    return typeof value === "string" ? value.slice(0, most) : "";
}

// A launcher item of a plugin that does not reach everything, made again from what the
// launcher shows of one. What happens when it is chosen is the plugin's to do, in its
// worker: the launcher's own actions (open a path, run a terminal) are not a plugin's to
// name. `roots` are the directories whose files the plugin can read.
function launcherItem(item, grants, roots) {
    if (!_isObject(item))
        return null;
    const out = {
        id: _short(item.id, 256),
        name: _short(item.name, 512),
        comment: _short(item.comment, 1024) || _short(item.description, 1024),
        icon: _icon(item.icon, grants, roots),
        keywords: (_list(item.keywords) ?? []).slice(0, 32).filter(word => typeof word === "string").map(word => word.slice(0, 64)),
        animated: item.animated === true
    };
    if (["material", "unicode", "nerd", "image"].indexOf(item.iconType) !== -1)
        out.iconType = item.iconType;
    for (const key of ["imageUrl", "imagePath", "attribution"]) {
        const picture = _picture(item[key], grants, roots);
        if (picture)
            out[key] = picture;
    }
    if (Number.isFinite(item._preScored))
        out._preScored = item._preScored;
    for (const key of ["keepOpen", "preferSelect"]) {
        if (item[key] === true)
            out[key] = true;
    }
    const extra = _isObject(item._sandbox) ? item._sandbox : {};
    out._sandbox = {
        index: Number.isInteger(extra.index) ? extra.index : -1
    };
    const paste = _list(extra.pasteArgs);
    if (paste && paste.length <= 64 && paste.every(arg => typeof arg === "string"))
        out._sandbox.pasteArgs = paste;
    if (typeof extra.pasteText === "string")
        out._sandbox.pasteText = extra.pasteText.slice(0, 65536);
    const actions = _list(extra.actions);
    if (actions)
        out._sandbox.actions = actions.slice(0, 16).map(action => ({
                    text: _short(action?.text, 128),
                    icon: /^[a-z0-9_]{1,64}$/.test(action?.icon) ? action.icon : ""
                }));
    return out;
}

// A launcher item with its pictures replaced by the files the shell found for them: `files`
// is what the plugin named -> file, "" for one there is none for. For an address that is
// what the shell's daemon fetched it to, so that none is asked for from the shell's own
// place in the network; for a path it is where the path leads. One that is not in `files` is
// added to `missing` and the item goes without it.
function localPictures(item, files, missing) {
    const out = Object.assign({}, item);
    const local = picture => {
        if (typeof picture !== "string" || !(picture.startsWith("/") || /^https:/i.test(picture)))
            return picture;
        if (Object.prototype.hasOwnProperty.call(files, picture))
            return files[picture];
        if (missing.indexOf(picture) === -1)
            missing.push(picture);
        return "";
    };
    for (const key of ["imagePath", "attribution"]) {
        if (out[key] !== undefined) {
            out[key] = local(out[key]);
            if (!out[key])
                delete out[key];
        }
    }
    if (out.imageUrl !== undefined) {
        const file = local(out.imageUrl);
        delete out.imageUrl;
        if (file)
            out.imagePath = file;
    }
    if (typeof out.icon === "string") {
        const prefix = out.icon.startsWith("image:") ? "image:" : "";
        const file = local(out.icon.substring(prefix.length));
        out.icon = file ? prefix + file : "";
    }
    return out;
}

// The command that says where paths lead: a line for each root, then one for each path,
// which is empty unless the path leads to an ordinary file. Not a pipe: whoever opens one
// waits for it.
function resolveCommand(roots, paths) {
    return ["sh", "-c", 'n=$1; shift; for p in "$@"; do r=$(realpath -m -- "$p") || r=; [ "$n" -gt 0 ] || [ -f "$r" ] || r=; n=$((n - 1)); printf "%s\\n" "$r"; done', "resolve", String(roots.length)].concat(roots, paths);
}

// What it said, as path -> file, "" for a path that leads out of the roots or to no file.
function resolved(output, roots, paths) {
    const lines = String(output ?? "").split("\n");
    const out = {};
    const real = lines.length === roots.length + paths.length + 1 ? lines : [];
    const within = real.slice(0, roots.length).filter(root => root !== "");
    paths.forEach((path, i) => {
        const file = real[roots.length + i] ?? "";
        out[path] = file !== "" && within.some(root => isBeneath(file, root)) ? file : "";
    });
    return out;
}

function launcherCategory(category) {
    return _isObject(category) && typeof category.id === "string" ? {
        id: category.id.slice(0, 128),
        name: _short(category.name, 128) || category.id.slice(0, 128)
    } : null;
}

function expandHome(path, home) {
    if (path === "~")
        return home;
    return path.startsWith("~/") ? home + path.substring(1) : path;
}

// The directories the fs grants name, as { read: [path], write: [path], errors: [text] }.
// `reserved` is never granted, in whole or in part, nor is anything that contains it: the
// shell's own files, where approvals are kept, and other plugins. `kept`, which is what
// programs keep keys in and what the session runs, a manifest's own list cannot name; the user
// can allow it by its name. `found` has what there is at each path the user allowed,
// { path: { real, folder } }: one that is not there is left out, as is one that leads to
// something else that is not the plugin's to have.
function resolveFs(grants, home, reserved, kept, found) {
    const near = (path, others) => others.some(other => isBeneath(path, other) || isBeneath(other, path));
    const out = {
        read: [],
        write: [],
        skipped: [],
        errors: []
    };
    for (const grant of grants) {
        if (grant.kind !== "fs")
            continue;
        const path = expandHome(grant.path, home);
        if (grant.asked) {
            const at = found?.[path];
            const led = at && kept.some(other => isBeneath(at.real, other) && !isBeneath(path, other));
            if (!at || led || path === "/" || isBeneath(home, path) || near(path, reserved) || near(at.real, reserved) || isBeneath(home, at.real))
                out.skipped.push(grant.path);
            else
                out[grant.mode === "write" && at.folder ? "write" : "read"].push(path);
            continue;
        }
        if (!isCleanPath(path) || path === "/" || isBeneath(home, path)) {
            out.errors.push("'" + grant.path + "' cannot be granted");
            continue;
        }
        if (near(path, reserved.concat(kept))) {
            out.errors.push("'" + grant.path + "' holds files of the shell or of another plugin");
            continue;
        }
        if (grant.mode === "write") {
            // Writable means the user's own documents: nothing hidden, where programs keep what
            // they later run, and nothing outside of home.
            const inHome = isBeneath(path, home) && path !== home;
            if (!inHome || path.substring(home.length + 1).startsWith(".")) {
                out.errors.push("'" + grant.path + "' cannot be made writable");
                continue;
            }
            out.write.push(path);
            continue;
        }
        out.read.push(path);
    }
    return out;
}

// A read grant on a hidden directory of home is some program's configuration or data.
function fsIsSensitive(grant) {
    if (grant.kind !== "fs")
        return false;
    if (grant.mode === "write")
        return true;
    return grant.path.startsWith("~/.") || !grant.path.startsWith("~");
}

function isSensitive(grant) {
    switch (grant.kind) {
    case "exec":
        return execIsBroad(grant) || grant.env.length > 0;
    case "fs":
        return fsIsSensitive(grant);
    case "dbus":
        return true;
    case "clipboard":
        return grant.mode === "read";
    case "network":
        return grant.hosts.indexOf("*") !== -1;
    case "state":
        // Not something it sees: it starts programs.
        return grant.names.indexOf("apps") !== -1;
    }
    return false;
}

// Sensitive first, then as declared.
function sorted(grants) {
    return grants.slice().sort((a, b) => (isSensitive(b) ? 1 : 0) - (isSensitive(a) ? 1 : 0));
}

function commandLine(grant) {
    return grant.argv.map(arg => /^[A-Za-z0-9_@%+=:,.\/{}-]+$/.test(arg) ? arg : PluginCommands.commandText([arg])).join(" ");
}

// Text from a plugin without anything the shell's toasts would make a link of.
function withoutLinks(text) {
    return text.replace(/:\/\//g, ": //");
}

// Why `added` is too much for what is kept already, or "".
function overfull(kept, added, maxKeys, maxLength) {
    const after = Object.assign({}, kept, added);
    if (Object.keys(after).length > maxKeys)
        return "too many values";
    return JSON.stringify(after).length > maxLength ? "too much to keep" : "";
}

// Tokens for a rate limit: at most `burst` at once, refilled at `perMinute`.
function takeToken(bucket, now, perMinute, burst) {
    const elapsed = Math.max(0, now - (bucket.at || now));
    const tokens = Math.min(burst, (bucket.tokens === undefined ? burst : bucket.tokens) + elapsed * perMinute / 60000);
    bucket.at = now;
    if (tokens < 1) {
        bucket.tokens = tokens;
        return false;
    }
    bucket.tokens = tokens - 1;
    return true;
}
