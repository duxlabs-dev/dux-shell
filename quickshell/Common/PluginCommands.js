.pragma library

// The commands of a plugin that may not run commands on this computer. Such a plugin's
// commands run inside its sandbox, where they reach what the plugin reaches. A few programs
// mean nothing there, because they talk to the session: for those the shell runs the
// command lines below itself, and no others. Each rule is what cannot be turned into
// running a program, reading or writing a file, or changing the system's configuration,
// and what does not take the session away from the user: nothing here locks it or turns a
// screen off, and only what may control windows closes one.

function _name(program) {
    const slash = program.lastIndexOf("/");
    return slash === -1 ? program : program.substring(slash + 1);
}

// The arguments left once the options are taken out, or null if one is not in `flags`
// (which take no value) or `valued` (which take the next argument, or theirs after "=").
function _positional(args, flags, valued) {
    const out = [];
    for (let i = 0; i < args.length; i++) {
        const arg = args[i];
        if (!arg.startsWith("-") || arg === "-") {
            out.push(arg);
            continue;
        }
        const equals = arg.indexOf("=");
        const name = equals === -1 ? arg : arg.substring(0, equals);
        if (flags.indexOf(arg) !== -1)
            continue;
        if (valued.indexOf(name) === -1)
            return null;
        if (equals === -1)
            i++;
    }
    return out;
}

function _all(args, test) {
    return args.every(arg => test.test(arg));
}

// The arguments that are not options, or null unless every option is one the rule names:
// `flags` exactly as written, `valued` with a value that fits its pattern, given as the
// next argument or after "=". Options written any other way, joined or doubled up with
// others, are not known and refuse the command: a rule must not read a command line
// differently than the program does. With `dashes`, what follows "--" is not an option.
function _strict(args, flags, valued, dashes) {
    const out = [];
    for (let i = 0; i < args.length; i++) {
        const arg = args[i];
        if (dashes && arg === "--")
            return out.concat(args.slice(i + 1));
        if (!arg.startsWith("-") || arg === "-") {
            out.push(arg);
            continue;
        }
        if (flags.indexOf(arg) !== -1)
            continue;
        const equals = arg.startsWith("--") ? arg.indexOf("=") : -1;
        const name = equals === -1 ? arg : arg.substring(0, equals);
        const pattern = Object.prototype.hasOwnProperty.call(valued, name) ? valued[name] : null;
        const value = equals === -1 ? args[++i] : arg.substring(equals + 1);
        if (!pattern || typeof value !== "string" || !pattern.test(value))
            return null;
    }
    return out;
}

// A word that is no option and has nothing a shell or a request syntax would act on.
const WORD = /^[A-Za-z0-9@_.:,%+=\/-]*$/;
const NAME = /^[A-Za-z0-9_.:@-]+$/;
const NUMBER = /^[0-9]+$/;
const ANY = /^[^\0]*$/;

function _words(list, pattern) {
    return list.every(word => !word.startsWith("-") && pattern.test(word));
}

// An http(s) address on its usual port at a host that is not this computer or this network.
function _isPublicHttps(address) {
    const match = /^https:\/\/([A-Za-z0-9.-]+)(?::443)?(\/[^\s]*)?$/.exec(address);
    if (!match)
        return false;
    const host = match[1].toLowerCase();
    // A name under a domain, which begins with a letter: a number written any way is not one.
    return /^([a-z0-9]([a-z0-9-]*[a-z0-9])?\.)+[a-z][a-z0-9-]*[a-z0-9]$/.test(host) && !/\.(local|lan|home|internal|localdomain|localhost)$/.test(host);
}

// IPC targets of the shell that show something or change what a control changes. "*" is
// every function of the target. Not the ones that keep something under any name they are given.
const IPC = {
    "audio": ["setvolume", "increment", "decrement", "mute", "setmic", "micmute", "setmono", "getmono", "status", "getmaxvolume", "setmaxvolume", "getmaxvolumefor", "cycleoutput"],
    "bar": ["hide", "toggle", "reveal", "toggleReveal", "status", "getPosition", "autoHide", "manualHide", "toggleAutoHide"],
    "brightness": ["set", "increment", "decrement", "status", "list"],
    "clipboard": "*",
    "color-picker": "*",
    "control-center": "*",
    "dankdash": "*",
    "dash": "*",
    "dock": ["hide", "toggle", "reveal", "status", "autoHide", "manualHide", "toggleAutoHide"],
    "hypr": "*",
    "inhibit": "*",
    "keybinds": ["open", "toggle", "close"],
    "launcher": "*",
    "lock": ["isLocked", "status"],
    "mic": "*",
    "mpris": "*",
    "mux": "*",
    "night": "*",
    "notepad": ["open", "toggle", "close", "collapse", "expand", "toggleExpand", "getFocusedScreenName", "getActiveNotepadInstance"],
    "notifications": ["open", "close", "toggle", "toggleDoNotDisturb", "enableDoNotDisturbFor", "enableDoNotDisturbUntil", "enableDoNotDisturbIndefinitely", "enableDoNotDisturbUntilTomorrowMorning", "disableDoNotDisturb", "getDoNotDisturb", "getDoNotDisturbUntil", "dismissAllPopups"],
    "outputs": ["status", "current", "listProfiles"],
    "powermenu": "*",
    "powerprofile": "*",
    "processlist": "*",
    "settings": ["open", "openWith", "toggle", "toggleWith", "focusOrToggle", "focusOrToggleWith", "close", "tabs"],
    "spotlight": "*",
    "spotlight-bar": "*",
    "systemupdater": ["open", "close", "toggle"],
    "theme": "*",
    "tmux": "*",
    // Only saying something: the toasts the shell shows of its own are not a plugin's to
    // take down or to put its words under.
    "toast": ["info", "warn", "error"],
    "wallpaper": ["next", "prev", "nextFor", "prevFor", "get", "getFor"],
    "widget": "*",
    "window-rules": ["open", "toggle", "close"],
    "workspace-rename": "*"
};

// What of them changes the microphone.
const IPC_MICROPHONE = {
    "audio": ["setmic", "micmute"],
    "mic": ["setvolume", "increment", "decrement", "mute"]
};

function _ipc(args, access) {
    const call = args[0] === "call" ? args.slice(1) : args;
    const functions = Object.prototype.hasOwnProperty.call(IPC, call[0]) ? IPC[call[0]] : undefined;
    if (call.length < 2 || functions === undefined || (functions !== "*" && functions.indexOf(call[1]) === -1))
        return false;
    if (call[0] === "toast" && call.length !== 3)
        return false;
    return access.microphone === true || (IPC_MICROPHONE[call[0]] ?? []).indexOf(call[1]) === -1;
}

const HYPR_READ = ["monitors", "workspaces", "activeworkspace", "workspacerules", "clients", "activewindow", "layers", "devices", "version", "cursorpos", "binds", "animations", "globalshortcuts", "instances", "layouts", "configerrors", "locked", "descriptions", "submap", "systeminfo", "splash", "getoption", "decorations", "switchxkblayout", "notify", "dismissnotify", "setcursor"];
const HYPR_DISPATCH = ["workspace", "focuswindow", "focusmonitor", "movetoworkspace", "movetoworkspacesilent", "togglefloating", "setfloating", "settiled", "fullscreen", "fullscreenstate", "cyclenext", "focuscurrentorlast", "focusurgentorlast", "togglespecialworkspace", "movefocus", "movewindow", "swapwindow", "centerwindow", "resizeactive", "moveactive", "pin", "togglegroup", "changegroupactive", "layoutmsg", "swapnext", "alterzorder", "bringactivetotop", "togglesplit", "pseudo", "focusworkspaceoncurrentmonitor", "moveworkspacetomonitor", "movecurrentworkspacetomonitor", "swapactiveworkspaces", "renameworkspace", "killactive", "closewindow"];
// The same with a configuration in Lua, where a dispatch is a call: what does it, by name,
// with nothing in it but plain values. Not the ones that start programs, press keys for
// another window or end the session.
const HYPR_LUA = /^hl\.dsp\.(focus|layout|group\.(active|lock|lock_active|move_window|next|prev|toggle)|window\.(alter_zorder|bring_to_top|center|close|cycle_next|float|fullscreen|fullscreen_state|move|pin|pseudo|resize|swap)|workspace\.(change_id|move|rename|swap_monitors|toggle_special))\((.*)\)$/;
const _LUA_VALUE = "(?:true|false|-?[0-9]+(?:\\.[0-9]+)?|\"[A-Za-z0-9_.,:@%+=~# -]*\"|'[A-Za-z0-9_.,:@%+=~# -]*')";
const LUA_VALUES = new RegExp("^\\s*(?:" + _LUA_VALUE + "|\\{\\s*(?:[a-z_]+\\s*=\\s*" + _LUA_VALUE + "\\s*(?:,\\s*(?=[a-z_}])|(?=\\})))*\\})?\\s*$");

// What the ones of HYPR_READ that take arguments take, one pattern each. The others take none.
const HYPR_ARGUMENTS = {
    "monitors": [/^all$/],
    "getoption": [/^[A-Za-z0-9_.:-]+$/],
    "decorations": [/^[A-Za-z0-9_.: -]+$/],
    "switchxkblayout": [/^[A-Za-z0-9_.:-]+$/, /^(next|prev|[0-9]+)$/],
    "notify": [/^-?[0-9]+$/, NUMBER, /^(0|rgba?\([0-9a-fA-F]{6,8}\))$/],
    "dismissnotify": [/^-?[0-9]+$/],
    "setcursor": [/^[A-Za-z0-9_. -]+$/, NUMBER]
};
// A word of a request that is a word in all that Hyprland may take a request for: a list of
// requests, where "/" and ";" mean something, and Lua, where brackets, braces, quotes and
// backslashes do.
const HYPR_WORD = /^[A-Za-z0-9_.,:@%+=~# -]*$/;
const HYPR_TEXT = /^[^\/;()[\]{}"'\\\0]*$/;

function _hyprctl(args, access) {
    const rest = _strict(args, ["-j"], {
        "-i": NUMBER,
        "--instance": NUMBER
    });
    if (!rest || rest.length === 0)
        return false;
    const words = rest.slice(1);
    if (rest[0] === "dispatch") {
        if (access.compositor !== true)
            return false;
        if (HYPR_DISPATCH.indexOf(words[0]) !== -1)
            return words.every(word => HYPR_WORD.test(word));
        const call = HYPR_LUA.exec(words.join(" "));
        return !!call && LUA_VALUES.test(call[5]);
    }
    if (HYPR_READ.indexOf(rest[0]) === -1)
        return false;
    const takes = HYPR_ARGUMENTS[rest[0]] ?? [];
    // The text of a notification comes last, in as many words as it has.
    return words.every((word, i) => i < takes.length ? takes[i].test(word) : rest[0] === "notify" && HYPR_TEXT.test(word));
}

const NIRI_READ = ["outputs", "workspaces", "windows", "layers", "keyboard-layouts", "focused-output", "focused-window", "pick-window", "pick-color", "version", "overview-state", "event-stream"];
const NIRI_ACTION = /^(close-window$|focus-|move-|center-|consume-|expel-|swap-window-|switch-layout$|switch-preset-|toggle-overview$|open-overview$|close-overview$|maximize-column$|fullscreen-window$|toggle-windowed-fullscreen$|toggle-window-floating$|toggle-column-tabbed-display$|set-column-width$|set-window-height$|set-window-width$|reset-window-height$|expand-column-to-available-width$|show-hotkey-overlay$)/;

function _niri(args, access) {
    if (args[0] !== "msg")
        return false;
    const at = args.indexOf("action");
    if (at !== -1)
        return access.compositor === true && _strict(args.slice(1, at), ["-j", "--json"], {})?.length === 0 && typeof args[at + 1] === "string" && NIRI_ACTION.test(args[at + 1]) && _all(args.slice(at + 2), /^(--[a-z-]+|[A-Za-z0-9_:.+%-]+)$/);
    const rest = _strict(args.slice(1), ["-j", "--json"], {});
    if (!rest || rest.length === 0)
        return false;
    return NIRI_READ.indexOf(rest[0]) !== -1 && rest.length === 1;
}

// Commands about windows and workspaces: one, with words that end none and start none.
const SWAY_COMMAND = /^(\[(con_id|con_mark|app_id|class|title|workspace)=[A-Za-z0-9_.:"' -]*\] ?)?(workspace|focus|move|fullscreen|floating|sticky|kill|layout|split|splith|splitv|splitt|scratchpad|resize|swap|mark|unmark)( [A-Za-z0-9_.:+%"' -]*)?$/;

// What sway says without a permission. Not get_config, which is a file of the user's, or
// get_bar_config, which has the command of the status line in it.
const SWAY_READ = ["get_workspaces", "get_outputs", "get_inputs", "get_seats", "get_tree", "get_marks", "get_version", "get_binding_modes", "get_binding_state"];

// Reading: one message type, and it is one of those. `subscribe` takes the list of events to
// hear of. Otherwise it is a command.
function _swaymsg(args, access) {
    const types = [];
    const type = {
        test: value => types.push(value) > 0
    };
    const rest = _strict(args, ["-r", "--raw", "-p", "--pretty", "-q", "--quiet", "-m", "--monitor"], {
        "-t": type,
        "--type": type
    });
    if (!rest || types.length > 1)
        return false;
    if (types.length === 0 || types[0] === "command")
        return access.compositor === true && SWAY_COMMAND.test(rest.join(" "));
    if (types[0] === "subscribe")
        return rest.length === 1 && /^\[[a-z_", ]*\]$/.test(rest[0]);
    return SWAY_READ.indexOf(types[0]) !== -1 && rest.length === 0;
}

const PACTL = ["list", "info", "stat", "subscribe", "get-default-sink", "get-default-source", "get-sink-volume", "get-sink-mute", "get-source-volume", "get-source-mute", "set-sink-volume", "set-sink-mute", "set-source-volume", "set-source-mute", "set-default-sink", "set-default-source", "set-sink-port", "set-source-port", "set-card-profile", "move-sink-input", "move-source-output", "set-sink-input-volume", "set-sink-input-mute", "set-source-output-volume", "set-source-output-mute"];

// What changes where sound is taken from, which is the microphone.
const PACTL_MICROPHONE = /^(set-source-|set-default-source$|move-source-output$)/;

function _pactl(args, access) {
    // A volume may be a step down, which begins as an option does and is none.
    const step = /^-[0-9.]+(%|dB)?$/;
    const rest = _strict(args.map(arg => step.test(arg) ? arg.substring(1) : arg), [], {
        "-f": /^(json|text)$/,
        "--format": /^(json|text)$/
    });
    return !!rest && PACTL.indexOf(rest[0]) !== -1 && (access.microphone === true || !PACTL_MICROPHONE.test(rest[0])) && rest.slice(1).every(word => /^[+]?[0-9.]+(%|dB)?$/.test(word) || _words([word], NAME));
}

// Changing anything but the default output may be changing a microphone: a number names
// either.
function _wpctl(args, access) {
    const rest = _strict(args, ["-l", "-p"], {
        "--limit": /^[0-9.]+$/
    });
    if (!rest || ["status", "get-volume", "set-volume", "set-mute", "inspect", "set-default", "clear-default"].indexOf(rest[0]) === -1 || !_words(rest.slice(1), /^(@[A-Z_]+@|[0-9.]+%?[+-]?|toggle)$/))
        return false;
    const reads = ["status", "get-volume", "inspect"].indexOf(rest[0]) !== -1;
    return reads || access.microphone === true || rest[1] === "@DEFAULT_AUDIO_SINK@" || rest[1] === "@DEFAULT_SINK@";
}

function _pamixer(args, access) {
    const rest = _strict(args, ["--get-volume", "--get-volume-human", "--get-mute", "-m", "--mute", "-u", "--unmute", "-t", "--toggle-mute", "--default-source", "--list-sinks", "--list-sources", "--allow-boost"], {
        "-i": NUMBER,
        "--increase": NUMBER,
        "-d": NUMBER,
        "--decrease": NUMBER,
        "--set-volume": NUMBER,
        "--sink": NAME,
        "--source": NAME
    });
    if (!rest || rest.length !== 0)
        return false;
    const source = args.some(arg => arg === "--default-source" || arg === "--source" || arg.startsWith("--source="));
    const changes = args.some(arg => /^(-m|--mute|-u|--unmute|-t|--toggle-mute|-i|--increase|-d|--decrease|--set-volume)(=|$)/.test(arg));
    return access.microphone === true || !source || !changes;
}

// Object -> what may follow it. nmcli takes the beginning of a word for the word, so what is
// not here is not close enough: "device wifi show" is its "show-password".
const NMCLI = {
    "general": ["status", "hostname", "permissions"],
    "networking": ["connectivity"],
    "radio": ["all", "wifi", "wwan"],
    "connection": ["show"],
    "device": ["status", "show", "wifi"],
    "monitor": []
};
const NMCLI_SHORT = {
    "g": "general",
    "n": "networking",
    "r": "radio",
    "c": "connection",
    "con": "connection",
    "d": "device",
    "dev": "device",
    "m": "monitor"
};

function _nmcli(args) {
    const rest = _positional(args, ["-t", "--terse", "-p", "--pretty", "--active"], ["-m", "--mode", "-c", "--colors", "-f", "--fields", "-g", "--get-values", "-e", "--escape", "-w", "--wait", "--order", "--rescan", "ifname"]);
    if (!rest || rest.length === 0)
        return false;
    const object = NMCLI_SHORT[rest[0]] ?? rest[0];
    const words = rest.slice(1);
    if (!Object.prototype.hasOwnProperty.call(NMCLI, object) || (words.length > 0 && NMCLI[object].indexOf(words[0]) === -1))
        return false;
    switch (object) {
    case "connection":
        // What comes after "show" names connections, in any words.
        return true;
    case "device":
        if (words[0] === "wifi")
            return words.length === 1 || ["list", "rescan"].indexOf(words[1]) !== -1;
        return true;
    case "networking":
        return words.length < 2 || (words.length === 2 && words[1] === "check");
    }
    // A second word is what these set.
    return words.length < 2;
}

function _systemctl(args) {
    const rest = _positional(args, ["--user", "--no-pager", "-q", "--quiet", "--value", "--no-legend", "--plain", "--all", "-a", "--failed"], ["-p", "--property", "-t", "--type", "--state", "-o", "--output", "-n", "--lines"]);
    return !!rest && ["is-active", "is-enabled", "is-failed", "list-units", "list-unit-files", "list-timers", "get-default", "is-system-running"].indexOf(rest[0]) !== -1;
}

function _ip(args) {
    const rest = _positional(args, ["-j", "-json", "-4", "-6", "-br", "-brief", "-o", "-oneline", "-s", "-stats", "-d", "-details", "-c", "-p", "-pretty", "-h", "-human"], []);
    if (!rest || ["addr", "address", "a", "link", "l", "route", "r", "neigh", "n"].indexOf(rest[0]) === -1)
        return false;
    return rest.slice(1).every(word => ["add", "del", "delete", "set", "change", "replace", "flush", "append", "prepend", "save", "restore"].indexOf(word) === -1);
}

const NOTIFY_FLAGS = ["-e", "--transient", "-p", "--print-id", "-w", "--wait"];
// An icon by its name and a hint without a path: neither makes the notification show or
// play a file of the user's.
const NOTIFY_VALUED = {
    "-u": /^(low|normal|critical)$/,
    "--urgency": /^(low|normal|critical)$/,
    "-t": /^-?[0-9]+$/,
    "--expire-time": /^-?[0-9]+$/,
    "-a": ANY,
    "--app-name": ANY,
    "-i": NAME,
    "--icon": NAME,
    "-n": NAME,
    "--app-icon": NAME,
    "--category": WORD,
    "-h": /^(boolean|int|double|string|byte):[A-Za-z0-9_-]+:[^\/]*$/,
    "--hint": /^(boolean|int|double|string|byte):[A-Za-z0-9_-]+:[^\/]*$/,
    "-r": NUMBER,
    "--replace-id": NUMBER,
    "-A": ANY,
    "--action": ANY
};

// What a notification may draw as a link, which opens in the browser with whatever is in it:
// an address, a tag, Markdown, and a character written in one of the ways that are undone
// before it is shown (NotificationService._resolveHtmlBody, and notify-send's own).
const LINK = /:\/\/|<\s*a\b|\]\(|\\[0-7x]|%3a|&(?!amp;)[#a-z0-9]+;/i;

function _notify(args, valued, access) {
    const rest = _strict(args, NOTIFY_FLAGS, valued, true);
    return !!rest && rest.length >= 1 && rest.length <= 2 && (access.network === true || !rest.some(text => LINK.test(text)));
}

// If the command line shows a notification with a link in it.
function linksOut(command) {
    const name = _name(command[0]);
    return (name === "notify-send" || (name === "dms" && command[1] === "notify")) && command.some(text => LINK.test(text));
}

function _dms(args, access) {
    const rest = args.slice(1);
    switch (args[0]) {
    case "notify":
        return _notify(rest, NOTIFY_VALUED, access);
    case "ipc":
        // Nothing after the target that the program itself would take for an option.
        return _ipc(rest, access) && !rest.some(arg => arg.startsWith("-"));
    case "cl":
        if (rest[0] === "paste")
            return rest.length === 1 && access.clipboardRead === true;
        if (rest[0] !== "copy")
            return false;
        if (rest.length === 2)
            return !rest[1].startsWith("-");
        if (rest.length === 3 && rest[1] === "--")
            return true;
        // The shell fetches the address itself, so it is held to what the proxy is.
        return rest.length === 3 && (rest[1] === "--download" || rest[1] === "-d") && access.network === true && _isPublicHttps(rest[2]);
    }
    return false;
}

function _verb(verbs, flags, valued, words) {
    return args => {
        const rest = _strict(args, flags ?? [], valued ?? {});
        return !!rest && verbs.indexOf(rest[0]) !== -1 && _words(rest.slice(1), words ?? NAME);
    };
}

const PLAYER = {
    "-p": NAME,
    "--player": NAME,
    "-i": NAME,
    "--ignore-player": NAME,
    "-f": ANY,
    "--format": ANY
};
const DDC = {
    "--display": NUMBER,
    "-d": NUMBER,
    "--bus": NUMBER,
    "-b": NUMBER,
    "--sleep-multiplier": /^[0-9.]+$/,
    "--model": NAME,
    "--sn": NAME
};
const LISTING = {
    "--format": ANY,
    "--filter": ANY,
    "-f": ANY
};

// Program -> the test its arguments pass to be run by the shell: (args, access), where
// access is { network, localNetwork, clipboardRead, microphone, compositor }.
const HOST = {
    "notify-send": (args, access) => _notify(args, Object.assign({
            "-c": WORD
        }, NOTIFY_VALUED), access),
    "dms": _dms,
    "wl-copy": args => !!_strict(args, ["-n", "--trim-newline", "-p", "--primary", "-o", "--paste-once", "-c", "--clear", "-f", "--foreground"], {
            "-t": NAME,
            "--type": /^[A-Za-z0-9_.+\/-]+$/
        }, true),
    "wl-paste": (args, access) => access.clipboardRead === true && _strict(args, ["-n", "--no-newline", "-p", "--primary", "-l", "--list-types"], {
            "-t": /^[A-Za-z0-9_.+\/-]+$/,
            "--type": /^[A-Za-z0-9_.+\/-]+$/
        })?.length === 0,
    "xdg-open": (args, access) => args.length === 1 && (access.localNetwork === true ? /^https?:\/\/[^\s]+$/.test(args[0]) : access.network === true && _isPublicHttps(args[0])),
    "playerctl": _verb(["play", "pause", "play-pause", "stop", "next", "previous", "position", "volume", "status", "metadata", "shuffle", "loop"], ["-a", "--all-players", "-F", "--follow", "-l", "--list-all"], PLAYER, /^[A-Za-z0-9_.:+-]+$/),
    "hyprctl": _hyprctl,
    "niri": _niri,
    "swaymsg": _swaymsg,
    "pactl": _pactl,
    "wpctl": _wpctl,
    "pamixer": _pamixer,
    // Read only: how bright a screen is set goes through the shell, which keeps it lit.
    "brightnessctl": args => {
        const rest = _strict(args, ["-l", "--list", "-m", "--machine-readable", "-P", "--percentage", "-q", "--quiet"], {
            "-d": NAME,
            "--device": NAME,
            "-c": NAME,
            "--class": NAME
        });
        return !!rest && rest.length <= 1 && ["get", "g", "max", "m", "info", "i"].indexOf(rest[0] ?? "info") !== -1;
    },
    "ddcutil": _verb(["getvcp", "detect", "capabilities", "vcpinfo"], ["--brief", "--terse", "-t", "--verbose", "-v"], DDC, /^[A-Za-z0-9]+$/),
    "nmcli": _nmcli,
    "bluetoothctl": _verb(["show", "devices", "info", "list", "paired-devices"], [], {}, /^[A-Za-z0-9:]+$/),
    "systemctl": _systemctl,
    "loginctl": _verb(["show-session", "show-user", "list-sessions"], ["--no-pager", "--no-legend", "--value"], {
        "-p": NAME,
        "--property": NAME
    }),
    "upower": args => _all(args, /^(-e|--enumerate|-d|--dump|-i|--show-info|--monitor|--monitor-detail|--version|\/org\/freedesktop\/UPower\/[A-Za-z0-9_\/]+)$/),
    "hostname": args => args.length === 0,
    "whoami": args => args.length === 0,
    "id": args => _all(args, /^-(u|un|g|gn|nu|ng)$/),
    "pgrep": args => {
        const rest = _strict(args, ["-x", "-c", "-o", "-n"], {
            "-u": NAME,
            "-U": NAME
        });
        return !!rest && rest.length === 1;
    },
    "pidof": args => {
        const rest = _strict(args, ["-s", "-x"], {});
        return !!rest && rest.length >= 1;
    },
    // Of a path it says whether there is such a file: only where file systems are mounted.
    "df": args => _all(args, /^(-[hHkmTlPi]+|--output(=[a-z,]+)?|--total|\/[a-z]*\/?|\/(home|mnt|media|run\/media)\/[^\/\0]+\/?|\/(media|run\/media)\/[^\/\0]+\/[^\/\0]+\/?)$/),
    "lsblk": args => _all(args, /^(-[abdfiJlmnOpPrSt]+|-o|--output|--json|--bytes|--nodeps|--list|--noheadings|--paths|[A-Z,+_-]+|\/dev\/[A-Za-z0-9\/_-]+)$/),
    "ip": _ip,
    // What is listening and connected. Not -D and -F, which name files, or -K, which ends connections.
    "ss": args => _all(args, /^(-[tulnaHeimorsxw46O]+|--tcp|--udp|--listening|--numeric|--all|--no-header|--summary|--ipv4|--ipv6|--oneline)$/),
    "sensors": args => _all(args, /^(-j|-A|-u|-f|--fahrenheit|--no-adapter|-v|--version|[A-Za-z0-9][A-Za-z0-9_*-]*)$/),
    "nvidia-smi": args => _all(args, /^(--query-[a-z-]+=[A-Za-z0-9_.,]+|--format=[a-z,]+|-q|-x|-L|--list-gpus|--id=[0-9,]+|-i|[0-9,]+|--version)$/),
    "hyprpicker": args => _strict(args, ["-a", "--autocopy", "-n", "--no-fancy", "-r", "--render-inactive", "-z", "--no-zoom", "-q", "--quiet", "-l", "--lowercase-hex"], {
            "-f": /^(hex|rgb|hsl|hsv|cmyk)$/,
            "--format": /^(hex|rgb|hsl|hsv|cmyk)$/
        })?.length === 0,
    "gsettings": _verb(["get", "list-keys", "list-schemas", "range", "list-recursively"], [], {}, /^[A-Za-z0-9_.\/:-]+$/),
    "tailscale": _verb(["status", "ip", "version"], ["--json", "--peers", "--self", "-4", "-6"]),
    "docker": _verb(["ps", "images", "stats", "version"], ["-a", "--all", "-q", "--quiet", "--no-stream", "--no-trunc"], LISTING),
    "podman": _verb(["ps", "images", "stats", "version"], ["-a", "--all", "-q", "--quiet", "--no-stream", "--no-trunc"], LISTING),
    // These ask the distribution's servers what is new.
    "checkupdates": (args, access) => args.length === 0 && access.network === true,
    "pacman": args => args.length >= 1 && /^-Q[a-z]*$/.test(args[0]) && _all(args.slice(1), /^[A-Za-z0-9@._+-]+$/),
    "flatpak": (args, access) => {
        const rest = _strict(args, ["--updates", "--app", "--runtime", "--user", "--system", "--all", "-a"], {
            "--columns": /^[a-z,]+$/
        });
        return !!rest && rest.length === 1 && (["list", "remotes"].indexOf(rest[0]) !== -1 || (rest[0] === "remote-ls" && access.network === true));
    }
};

// Programs that do in a sandbox what they do outside of it: they work on files and text.
// `curl` and `wget` are among them and need the network.
const LOCAL = ["cat", "ls", "mkdir", "rm", "rmdir", "cp", "mv", "touch", "test", "[", "stat", "find", "head", "tail", "wc", "sort", "uniq", "cut", "tr", "sed", "awk", "grep", "date", "echo", "printf", "sleep", "true", "false", "basename", "dirname", "realpath", "readlink", "mktemp", "tee", "jq", "which", "free", "uptime", "nproc", "uname", "md5sum", "sha256sum", "base64", "curl", "wget", "ffmpeg", "ffprobe", "convert", "magick", "identify", "file", "du", "unzip", "tar", "gzip", "xxd", "bc", "seq", "cal"];
const NETWORKED = ["curl", "wget"];

function hostPrograms() {
    return Object.keys(HOST);
}

// If the shell runs this command line for a plugin that may not run commands on this
// computer. `access` is { network, localNetwork, clipboardRead, microphone, compositor }.
function allowed(command, access) {
    if (!Array.isArray(command) || command.length === 0 || command.length > 64 || command.some(arg => typeof arg !== "string" || arg.length > 4096 || arg.indexOf("\0") !== -1))
        return false;
    const rule = _rule(command[0]);
    return rule !== undefined && rule(command.slice(1), access ?? {}) === true;
}

// What would make the shell run a command line it does not: the permission a rule wants for
// it, "command" for one the user can only be asked about as it is, or "" for one that is not
// asked about. Only for programs with a rule: any other one runs in the sandbox.
const ACCESS = {
    "network": "network",
    "local_network": "localNetwork",
    "clipboard_read": "clipboardRead",
    "microphone": "microphone",
    "compositor": "compositor"
};
const MAX_ASKED = 600;

function missing(command, access) {
    if (!Array.isArray(command) || command.length === 0 || command.length > 64 || command.some(arg => typeof arg !== "string" || arg.indexOf("\0") !== -1) || _rule(command[0]) === undefined)
        return "";
    for (const permission in ACCESS) {
        if (allowed(command, Object.assign({}, access, {
            [ACCESS[permission]]: true
        }, permission === "local_network" ? {
            network: true
        } : {})))
            return permission;
    }
    // The user has to be able to read all of it.
    return commandText(command).length <= MAX_ASKED ? "command" : "";
}

// The command lines that can be allowed for good: the ones that do the same whenever they
// run. A line that starts a program or names a file does what that holds by then. A word is
// one of the ones between the bars, and "*" is a name, a number or an address of a device.
const LASTING = {
    "hyprctl": ["reload", "dispatch dpms on|off|toggle"],
    "niri": ["msg action power-off-monitors|power-on-monitors"],
    "swaymsg": ["reload", "output * dpms|power on|off|toggle"],
    "nmcli": ["radio|r wifi|wwan|all on|off", "networking|n on|off", "connection|con|c up|down *", "connection|con|c up|down id|uuid *", "device|dev|d connect|disconnect *"],
    "bluetoothctl": ["power|scan|discoverable|pairable on|off", "connect|disconnect|pair|trust|untrust|remove *"],
    "systemctl": ["poweroff|reboot|suspend|hibernate|hybrid-sleep|suspend-then-hibernate", "start|stop|restart *", "--user stop *"],
    "loginctl": ["lock-session|lock-sessions|unlock-session"],
    "tailscale": ["up|down"],
    "docker": ["stop|pause|unpause *"],
    "podman": ["stop|pause|unpause *"],
    "brightnessctl": ["set|s *", "-d|--device|-c|--class * set|s *"],
    "ddcutil": ["setvcp * *", "-d|--display|-b|--bus * setvcp * *"],
    "gsettings": ["set org.gnome.desktop.interface color-scheme|gtk-theme|icon-theme|cursor-theme|cursor-size|text-scaling-factor *"],
    "dms": ["ipc lock lock", "ipc call lock lock"]
};
const LASTING_NAME = /^[A-Za-z0-9+][A-Za-z0-9 _.:@%+-]*$/;

function isLasting(command) {
    const program = _name(String(command[0]));
    const words = command.slice(1);
    const lines = Object.prototype.hasOwnProperty.call(LASTING, program) ? LASTING[program] : [];
    return lines.some(line => {
        const parts = line.split(" ");
        return parts.length === words.length && parts.every((part, i) => part === "*" ? LASTING_NAME.test(words[i]) : part.split("|").indexOf(words[i]) !== -1);
    });
}

// What does not look like what it is: blanks that are none, and letters that change the order
// of the ones around them or look like others. Accented Latin letters are read as they are.
const UNREADABLE = /[\ud800-\udbff][\udc00-\udfff]|[^\x20-\x7e\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u024f]/g;

// A command line as one would type it, with what is unreadable written as its number.
function commandText(command) {
    return command.map(arg => {
        if (/^[A-Za-z0-9_@%+=:,.\/-]+$/.test(arg))
            return arg;
        if (arg.search(UNREADABLE) === -1)
            return "'" + arg.replace(/'/g, "'\\''") + "'";
        return "$'" + arg.replace(/[\\']/g, "\\$&").replace(UNREADABLE, char => {
            const code = char.codePointAt(0).toString(16);
            return code.length > 4 ? "\\U" + code.padStart(8, "0") : "\\u" + code.padStart(4, "0");
        }) + "'";
    }).join(" ");
}

// The rule for a program named as it is on the PATH or by where the system keeps it. The
// shell runs it by its name either way.
function _rule(program) {
    const name = _name(program);
    const dir = program.substring(0, program.length - name.length);
    return ["", "/usr/bin/", "/bin/", "/usr/local/bin/"].indexOf(dir) !== -1 && Object.prototype.hasOwnProperty.call(HOST, name) ? HOST[name] : undefined;
}

function programName(program) {
    return _name(program);
}

// { level, message } of a command line that shows a toast through the shell's IPC, or null.
function toast(command) {
    if (_name(String(command[0])) !== "dms" || command[1] !== "ipc" || !allowed(command, {}))
        return null;
    const call = command.slice(command[2] === "call" ? 3 : 2);
    return call[0] === "toast" ? {
        level: call[1] === "warn" ? "warning" : call[1],
        message: call[2]
    } : null;
}

// Programs a manifest's own list may name without it being full access, beside those with a
// rule above, and what their arguments may be. `date` reads a file given with -f or -r.
const NARROW = {
    "uptime": args => _strict(args, ["-p", "-s", "--pretty", "--since"], {})?.length === 0,
    "date": args => !!_strict(args, ["-u", "--utc", "-R", "--rfc-email", "-I", "-Id", "-Is", "-Iseconds"], {
            "-d": ANY,
            "--date": ANY
        }),
    "cal": args => args.every(arg => /^(-[A-Za-z0-9]+|[A-Za-z0-9]+)$/.test(arg)),
    "free": args => args.every(arg => /^-(-[a-z]+|[a-z]+)$/.test(arg)),
    "nproc": args => _strict(args, ["--all"], {})?.length === 0,
    "uname": args => args.every(arg => /^-(-[a-z-]+|[a-z]+)$/.test(arg)),
    "hostname": args => _strict(args, ["-s", "-f", "-d", "-i", "-I", "--short", "--fqdn", "--ip-address"], {})?.length === 0,
    "brightnessctl": args => {
        const rest = _strict(args, ["-l", "--list", "-m", "--machine-readable", "-P", "--percentage", "-q", "--quiet", "-e", "--exponent"], {
            "-d": NAME,
            "--device": NAME,
            "-c": NAME,
            "--class": NAME,
            "--min-value": NUMBER
        });
        return !!rest && rest.length <= 2 && ["get", "g", "max", "m", "info", "i", "set", "s"].indexOf(rest[0] ?? "info") !== -1;
    },
    "bluetoothctl": _verb(["show", "devices", "info", "list", "paired-devices", "connect", "disconnect", "power", "scan", "discoverable", "pairable"], [], {}, /^[A-Za-z0-9:]+$/)
};
const NARROW_RULED = ["notify-send", "wpctl", "pactl", "pamixer", "playerctl", "df", "whoami", "id", "sensors", "nvidia-smi", "upower", "lsblk", "pgrep", "pidof", "checkupdates"];

// If a command line can only show or set what its program is about. `args` hold an example
// where a manifest has a placeholder. That is enough: a value cannot become an option.
function isNarrow(name, args) {
    const rule = Object.prototype.hasOwnProperty.call(NARROW, name) ? NARROW[name] : NARROW_RULED.indexOf(name) !== -1 ? HOST[name] : undefined;
    return rule !== undefined && rule(args, {
        network: true,
        localNetwork: true,
        clipboardRead: true,
        microphone: true,
        compositor: false
    }) === true;
}

// If a "dms notify" says something and does nothing else, like showing a file.
function notifyIsNarrow(args) {
    return _notify(args, NOTIFY_VALUED, {
        network: true
    });
}

// What the commands a plugin's code names ask for: { process, network, clipboardRead,
// microphone }.
// `commands` are what PluginCompat found: [{ args: [text], open }], where `open` says the
// code goes on past the texts found, and no texts at all is a command made at run time.
// `process` is true for anything that is not known to do without it.
function needs(commands) {
    const out = {
        process: false,
        network: false,
        clipboardRead: false,
        microphone: false,
        compositor: false
    };
    for (const command of commands) {
        const program = command.args.length > 0 ? _name(command.args[0]) : "";
        if (LOCAL.indexOf(program) !== -1) {
            if (NETWORKED.indexOf(program) !== -1)
                out.network = true;
            continue;
        }
        const rule = command.args.length > 0 ? _rule(command.args[0]) : undefined;
        // What is asked of the rule is all it could be asked: a command that goes on with
        // arguments made at run time passes if it would with any access.
        const lenient = {
            network: true,
            localNetwork: true,
            clipboardRead: true,
            microphone: true,
            compositor: true
        };
        // `dms` is many programs. Which one is the next word.
        const known = !command.open || (program === "dms" && command.args.length > 1 && ["notify", "ipc", "cl"].indexOf(command.args[1]) === -1) ? rule?.(command.args.slice(1), lenient) === true : rule !== undefined;
        if (!known) {
            // One line of a program the shell knows is asked about when the plugin runs it.
            if (command.open || missing(command.args, {}) !== "command")
                out.process = true;
            continue;
        }
        if (program === "wl-paste" || (program === "dms" && command.args[1] === "cl" && command.args[2] === "paste"))
            out.clipboardRead = true;
        // A command that goes on is taken at its words.
        if (command.open ? ["pactl", "wpctl", "pamixer", "dms"].indexOf(program) !== -1 && command.args.some(arg => /source|mic/i.test(arg)) : rule(command.args.slice(1), Object.assign({}, lenient, {
            microphone: false
        })) !== true)
            out.microphone = true;
        if (command.open ? (program === "hyprctl" && command.args.indexOf("dispatch") !== -1) || (program === "niri" && command.args.indexOf("action") !== -1) || (program === "swaymsg" && (/(?:^| )(?:-t|--type)[ =]?([a-z_]*)/.exec(command.args.slice(1).join(" "))?.[1] ?? "command") === "command") : rule(command.args.slice(1), Object.assign({}, lenient, {
            compositor: false
        })) !== true)
            out.compositor = true;
        if (program === "checkupdates")
            out.network = true;
        if (program === "xdg-open")
            out.network = true;
    }
    return out;
}
