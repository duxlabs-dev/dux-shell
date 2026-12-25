.pragma library

// What the commands of a plugin come to. They run inside its sandbox, where they reach what
// the plugin reaches. Some programs mean nothing there, because they talk to the session or
// the system: those come to the shell, also from a script of the plugin's, and are
//  - run, if they are one of the command lines of HOST: what cannot be turned into running
//    a program, reading or writing a file, or changing the system's configuration, and does
//    not take the session away from the user,
//  - run with a permission for what that program does: the command lines of CONTROL,
//  - run with "run:<program>", which lets a plugin run it with any arguments and is full
//    access, or
//  - asked about, one command line at a time.

// What stands for something unknown in a command line that is read from a plugin's code.
const HOLE = "\u0001";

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
// A file or folder by its whole path, as the plugin sees it: filesOf() says where in a command
// line one is, and the runtime opens it in the plugin's place.
const FILE = /^\/(?!proc\/|dev\/|sys\/)[^\0]*$/;
const FILE_NAME = /^[^.\/\0-][^\/\0]*$/;
const ADDRESS = /^(https?|rtsps?):\/\/[^\s]+$/;
const PLAIN = /^[^\x00-\x1f\x7f-\x9f]+$/;
// What a copied text or picture can be marked as. Not a list of files, whose contents the
// clipboard history would take in from the user's own.
const MIME = /^(STRING|TEXT|UTF8_STRING|(text\/(plain|html|markdown|csv|css|xml|rtf|javascript)|image\/[A-Za-z0-9.+-]+|application\/(json|xml|rtf))(;charset=[A-Za-z0-9-]+)?)$/i;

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
// Mango's, as it is now and as it was, when "-g" and "-w" read and "-s" set.
const MMSG_DISPATCH = /^(setlayout|view|tag|toggletag|toggleview|focusmon|focusdir|focusstack|tagmon|togglefloating|togglefullscreen|togglemaximizescreen|toggleoverview|killclient|minimized|restore_minimized|zoom|exchange_client|movewin|resizewin)(,[A-Za-z0-9_+-]*)*$/;
function _mmsg(args, access) {
    if (args[0] === "get" || args[0] === "watch")
        return args.length > 1 && _words(args.slice(1), WORD);
    if (args[0] === "dispatch")
        return access.compositor === true && args.length === 2 && MMSG_DISPATCH.test(args[1]);
    return /^-[gwOTLotlcvmfkbxeA]+$/.test(args[0] ?? "") && /[gw]/.test(args[0]) && _all(args.slice(1), /^(-[OTLotlcvmfkbxeA]+|[A-Za-z0-9_][A-Za-z0-9_-]*)$/);
}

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
    "--timeout": /^-?[0-9]+$/,
    "-a": ANY,
    "--app-name": ANY,
    "--app": ANY,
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

// A notification without the picture it names, which would be a file of the user's.
function _withoutPicture(command) {
    if (["notify-send", "dms"].indexOf(_name(command[0])) === -1)
        return command;
    const at = command.findIndex((arg, i) => (arg === "-i" || arg === "--icon") && /^(\/|file:)/.test(command[i + 1] ?? ""));
    if (at !== -1)
        return command.slice(0, at).concat(command.slice(at + 2));
    return command.some(arg => /^--icon=(\/|file:)/.test(arg)) ? command.filter(arg => !/^--icon=/.test(arg)) : command;
}

function _dms(args, access) {
    const rest = args.slice(1);
    switch (args[0]) {
    case "notify":
        return _notify(rest, NOTIFY_VALUED, access);
    case "ipc":
        // Nothing after the target that the program itself would take for an option.
        return _ipc(rest, access) && !rest.some(arg => arg.startsWith("-"));
    case "randr":
        return _is(rest, ["--json"]) || rest.length === 0;
    case "keybinds":
        return (rest[0] === "list" && _strict(rest.slice(1), ["-j", "--json"], {})?.length === 0) || (rest[0] === "show" && _strict(rest.slice(1), [], {})?.length === 1);
    case "cl":
    case "clipboard":
        if (rest[0] !== "copy")
            return access.clipboardRead === true && _clipboardHistory(rest);
        // The shell fetches the address itself, so it is held to what the proxy is.
        if (rest.length === 3 && (rest[1] === "--download" || rest[1] === "-d"))
            return access.network === true && _isPublicHttps(rest[2]);
        return (_copied(rest)?.length ?? 2) < 2;
    }
    return false;
}

// The text "dms cl copy" is given as an argument, in a list. Empty if it takes its input, and
// null if it is told anything else.
function _copied(args) {
    return _strict(args.slice(1), ["-o", "--paste-once", "-f", "--foreground"], {
        "-t": MIME,
        "--type": MIME
    }, true);
}

// Reading what was copied before, and tidying it up.
function _clipboardHistory(args) {
    const rest = args.slice(1);
    switch (args[0]) {
    case "paste":
        return rest.length === 0;
    case "history":
        return _strict(rest, ["--json"], {})?.length === 0;
    case "get":
        return _is(_strict(rest, ["--json", "-C", "--copy"], {}), NUMBER);
    case "delete":
        return _is(rest, NUMBER);
    case "clear":
        return rest.length === 0;
    case "search":
        return (_strict(rest, ["--json", "--images", "--text"], {
                "-l": NUMBER,
                "--limit": NUMBER,
                "-o": NUMBER,
                "--offset": NUMBER,
                "-m": MIME,
                "--mime": MIME
            })?.length ?? 2) < 2;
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
    "wl-copy": args => !!_strict(args, ["-n", "--trim-newline", "-p", "--primary", "-o", "--paste-once", "-c", "--clear", "-f", "--foreground", "-s", "--sensitive"], {
            "-t": MIME,
            "--type": MIME
        }, true),
    "wl-paste": (args, access) => access.clipboardRead === true && _strict(args, ["-n", "--no-newline", "-p", "--primary", "-l", "--list-types"], {
            "-t": /^[A-Za-z0-9_.+\/-]+$/,
            "--type": /^[A-Za-z0-9_.+\/-]+$/
        })?.length === 0,
    "xdg-open": (args, access) => args.length === 1 && (access.localNetwork === true ? /^https?:\/\/[^\s]+$/.test(args[0]) : access.network === true && _isPublicHttps(args[0])),
    "gio": (args, access) => args.length === 2 && args[0] === "open" && HOST["xdg-open"]([args[1]], access),
    "playerctl": _verb(["play", "pause", "play-pause", "stop", "next", "previous", "position", "volume", "status", "metadata", "shuffle", "loop"], ["-a", "--all-players", "-F", "--follow", "-l", "--list-all"], PLAYER, /^[A-Za-z0-9_.:+-]+$/),
    "hyprctl": _hyprctl,
    "niri": _niri,
    "swaymsg": _swaymsg,
    "mmsg": _mmsg,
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
    "id": args => _all(args, /^-[ugGn]{1,2}$/),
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
    "df": args => _all(args, /^(-[hHkmTlPi]+|-B[0-9]*[KMG]?|-x|[a-z0-9]+|--output(=[a-z,]+)?|--total|\/[a-z]*\/?|\/(home|mnt|media|run\/media)\/[^\/\0]+\/?|\/(media|run\/media)\/[^\/\0]+\/[^\/\0]+\/?)$/),
    "lsblk": args => _all(args, /^(-[abdfiJlmnOpPrSt]+|-o|--output|--json|--tree|--bytes|--nodeps|--list|--noheadings|--paths|[A-Z,+_-]+|\/dev\/[A-Za-z0-9\/_-]+)$/),
    "ip": _ip,
    // What was copied before, as an entry's number or the line of the list it is on, which it
    // reads from its input.
    "cliphist": (args, access) => {
        const rest = _strict(args, [], {
            "-preview-width": NUMBER,
            "-max-items": NUMBER
        });
        return access.clipboardRead === true && (_is(rest, ["list", "wipe", "decode", "delete"]) || _is(rest, ["decode", "delete"], NUMBER));
    },
    "fprintd-list": args => _is(args, NAME),
    "fprintd-verify": args => args.length === 0 || _is(args, NAME) || _is(args, ["-f"], NAME) || _is(args, ["-f"], NAME, NAME),
    "udevadm": args => (args[0] === "monitor" && _strict(args.slice(1), ["-u", "--udev", "-k", "--kernel", "-p", "--property"], {
                "-s": WORD,
                "--subsystem-match": WORD
            })?.length === 0) || (args[0] === "info" && !!_strict(args.slice(1), ["-a", "--attribute-walk"], {
                "-q": NAME,
                "--query": NAME,
                "-n": WORD,
                "--name": WORD,
                "-p": WORD,
                "--path": WORD
            })),
    "pw-dump": args => _strict(args, ["-N", "--no-colors", "-m", "--monitor"], {})?.every(word => NAME.test(word)) === true,
    "pw-mon": args => _strict(args, ["-N", "--no-colors", "-a", "--hide-props", "-o", "--hide-params", "-p", "--print-separator"], {})?.length === 0,
    "pw-top": args => _strict(args, ["-b", "--batch-mode"], {
            "-n": NUMBER,
            "--iterations": NUMBER
        })?.length === 0 && args.length > 0,
    "pw-cli": args => _is(args, ["info", "i", "ls", "list-objects"]) || _is(args, ["info", "i", "ls", "list-objects"], NAME),
    // The clipboard of X11, which is the same one.
    "xclip": (args, access) => {
        const rest = _strict(args, ["-i", "-in", "-o", "-out", "-r", "-rmlastnl"], {
            "-selection": /^(c|clip|clipboard|p|primary)$/,
            "-sel": /^(c|clip|clipboard|p|primary)$/,
            "-t": MIME,
            "-target": MIME
        });
        return rest?.length === 0 && (access.clipboardRead === true || (args.indexOf("-o") === -1 && args.indexOf("-out") === -1));
    },
    "xsel": (args, access) => {
        const rest = _strict(args, ["-b", "--clipboard", "-p", "--primary", "-i", "--input", "-o", "--output", "-c", "--clear", "-ib", "-bi", "-ob", "-bo"], {});
        return rest?.length === 0 && (access.clipboardRead === true || args.some(arg => /^(-i|--input|-ib|-bi|-c|--clear)$/.test(arg)));
    },
    // Where sound goes to and comes from, which may be the microphone.
    "pw-metadata": (args, access) => {
        const rest = _strict(args, ["-m", "--monitor", "-l", "--list"], {
            "-n": NAME,
            "--name": NAME
        });
        return !!rest && _words(rest, WORD) && (rest.length < 3 || access.microphone === true);
    },
    // What is listening and connected. Not -D and -F, which name files, or -K, which ends connections.
    "ss": (args, access) => _all(args.filter(arg => access.processes !== true || arg !== "--processes").map(arg => access.processes === true && /^-[a-zA-Z0-9]+$/.test(arg) ? arg.replace("p", "n") : arg), /^(-[tulnaHeimorsxw46O]+|--tcp|--udp|--listening|--numeric|--all|--no-header|--summary|--ipv4|--ipv6|--oneline)$/),
    "udisksctl": args => _is(args, ["status", "monitor", "dump"]),
    "sensors": args => _all(args, /^(-j|-A|-u|-f|--fahrenheit|--no-adapter|-v|--version|[A-Za-z0-9][A-Za-z0-9_*-]*)$/),
    "nvidia-smi": args => _all(args, /^(--query-[a-z-]+=[A-Za-z0-9_.,]+|--format=[a-z,]+|-q|-x|-L|--list-gpus|--id=[0-9,]+|-i|[0-9,]+|--version)$/),
    "hyprpicker": args => _strict(args, ["-a", "--autocopy", "-n", "--no-fancy", "-r", "--render-inactive", "-z", "--no-zoom", "-q", "--quiet", "-l", "--lowercase-hex"], {
            "-f": /^(hex|rgb|hsl|hsv|cmyk)$/,
            "--format": /^(hex|rgb|hsl|hsv|cmyk)$/
        })?.length === 0,
    "gsettings": _verb(["get", "list-keys", "list-schemas", "range", "list-recursively"], [], {}, /^[A-Za-z0-9_.\/:-]+$/),
    "tailscale": _verb(["status", "ip", "version", "netcheck"], ["--json", "--peers", "--self", "-4", "-6"]),
    "powerprofilesctl": args => args.length === 0 || (args.length === 1 && ["get", "list", "version"].indexOf(args[0]) !== -1),
    "tuned-adm": _verb(["active", "list", "recommend"]),
    "rfkill": args => args.length === 0 || (["list", "-J", "-n", "--json"].indexOf(args[0]) !== -1 && _words(args.slice(1), NAME)),
    "slurp": args => !!_strict(args, ["-p", "-o", "-r", "-d"], {
            "-f": /^[%A-Za-z0-9 ,x:_"{}\\n-]*$/,
            "-b": /^#[0-9a-fA-F]{6,8}$/,
            "-c": /^#[0-9a-fA-F]{6,8}$/,
            "-s": /^#[0-9a-fA-F]{6,8}$/,
            "-B": /^#[0-9a-fA-F]{6,8}$/,
            "-w": NUMBER,
            "-a": /^[0-9]+:[0-9]+$/
        }),
    "docker": _verb(["ps", "images", "stats", "version"], ["-a", "--all", "-q", "--quiet", "-aq", "-qa", "--no-stream", "--no-trunc"], LISTING),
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

// Programs that need the network and nothing else of what is outside of a sandbox.
const NETWORKED = ["curl", "wget", "yt-dlp"];

// Programs that work in a sandbox with what they keep in the user's home and whom they talk to.
const NEEDS = {
    "gh": ["fs:~/.config/gh:read", "network"],
    "glab": ["fs:~/.config/glab-cli:read", "network"],
    "kubectl": ["fs:~/.kube:read", "local_network", "network"],
    "openhue": ["fs:~/.openhue:read", "local_network", "network"],
    "ollama": ["local_network", "network"],
    "rclone": ["fs:~/.config/rclone:read", "network"],
    "task": ["fs:~/.task:write", "fs:~/.taskrc:read"],
    "todo.sh": ["fs:~/.todo:write"],
    "ping": ["local_network", "network"],
    "speedtest": ["local_network", "network"],
    "speedtest-cli": ["local_network", "network"]
};

// Permission -> { program: the test its arguments pass }: command lines that do what their
// program is about, and nothing that could become more than that. The user allows them all
// at once, by the permission. Like in HOST, what is not named is not passed.
const UNIT = /^[A-Za-z0-9@_.:\\-]+$/;
const LEVEL = /^[+-]?[0-9.]+%?[+-]?$/;
const IMAGE = /^[A-Za-z0-9][A-Za-z0-9_.:@\/-]*$/;
const MAC = /^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$/;
const _ON_OFF = ["on", "off"];

function _is(words) {
    const patterns = Array.prototype.slice.call(arguments, 1);
    return !!words && words.length === patterns.length && patterns.every((pattern, i) => Array.isArray(pattern) ? pattern.indexOf(words[i]) !== -1 : !words[i].startsWith("-") && pattern.test(words[i]));
}

// Every word a verb, a name or a number, and none a path or more than one thing.
const _simple = args => args.length > 0 && _all(args, /^(--?[a-z][a-z-]*(=[A-Za-z0-9_.:%#,+-]+)?|[A-Za-z0-9_.:%#,+-]+)$/);

function _systemctlControl(args) {
    const rest = _strict(args, ["--user", "--no-pager", "-q", "--quiet", "--no-block", "--system", "--now"], {});
    return !!rest && ["start", "stop", "restart", "try-restart", "reload", "reset-failed"].indexOf(rest[0]) !== -1 && rest.length > 1 && _words(rest.slice(1), UNIT) || (!!rest && ["status", "show", "cat", "is-active", "is-enabled"].indexOf(rest[0]) !== -1 && _words(rest.slice(1), UNIT));
}

function _nmcliControl(args) {
    const rest = _strict(args, ["-t", "--terse", "-a", "--ask"], {
        "-w": NUMBER,
        "--wait": NUMBER
    });
    const name = /^[^-\0][^\0]*$/;
    // Whom a network asks for names, and if it is used by itself.
    if (rest && ["connection", "con", "c"].indexOf(rest[0]) !== -1 && ["modify", "mod"].indexOf(rest[1]) !== -1) {
        const pairs = rest.slice(["id", "uuid"].indexOf(rest[2]) !== -1 ? 4 : 3);
        return pairs.length > 0 && pairs.length % 2 === 0 && pairs.every((word, i) => i % 2 === 0 ? /^(ipv[46]\.(dns|ignore-auto-dns|dns-search)|connection\.autoconnect)$/.test(word) : /^[A-Za-z0-9.:, -]*$/.test(word));
    }
    return _is(rest, ["radio", "r"], ["wifi", "wwan", "all"], _ON_OFF) || _is(rest, ["networking", "n"], _ON_OFF) || _is(rest, ["connection", "con", "c"], ["up", "down"], name) || _is(rest, ["connection", "con", "c"], ["up", "down"], ["id", "uuid"], name) || _is(rest, ["device", "dev", "d"], ["connect", "disconnect"], name) || _is(rest, ["device", "dev", "d"], ["wifi"], ["connect"], name);
}

function _docker(args) {
    const verbs = ["start", "stop", "restart", "pause", "unpause", "kill", "top", "port"];
    if (args[0] === "info" || args[0] === "events")
        return _strict(args.slice(1), [], LISTING)?.length === 0;
    if (args[0] === "container")
        return args[1] === "inspect" ? args.length > 2 && _words(args.slice(2), NAME) : args[1] === "ls" ? HOST.docker(["ps"].concat(args.slice(2))) : _docker(args.slice(1));
    if (args[0] === "logs")
        return _is(_strict(args.slice(1), ["-f", "--follow", "-t", "--timestamps"], {
            "-n": NUMBER,
            "--tail": /^([0-9]+|all)$/,
            "--since": WORD
        }), NAME);
    return verbs.indexOf(args[0]) !== -1 && args.length > 1 && _words(args.slice(1), NAME);
}

// Deleting what is there, by its name or all that nothing uses.
function _dockerCleanup(args) {
    const flags = ["-f", "--force", "-a", "--all", "-af", "-fa", "-v", "--volumes"];
    const rest = _strict(args, flags, {});
    if (!rest)
        return false;
    const things = ["container", "image", "volume", "network", "builder", "system"];
    return _is(rest, things, ["prune"]) || _is(rest, ["system"], ["df"]) || (rest[0] === "rm" || rest[0] === "rmi" ? rest.length > 1 && _words(rest.slice(1), IMAGE) : things.indexOf(rest[0]) !== -1 && rest[1] === "rm" && rest.length > 2 && _words(rest.slice(2), IMAGE));
}

function _screenshot(args) {
    const given = names => args.filter(arg => names.test(arg)).length;
    const dirs = given(/^(-d|--dir)(=|$)/);
    // The shell itself saves one that is drawn on, in the user's own folder.
    if (dirs > 1 || given(/^--filename(=|$)/) > dirs || (dirs > 0 && (args.indexOf("--annotate") !== -1 || args.indexOf("draw") !== -1)))
        return false;
    return args[0] === "screenshot" && !!_strict(args.slice(1), ["--no-clipboard", "--no-file", "--no-notify", "--no-confirm", "--annotate", "--reset", "--stdout", "--json", "-g", "--geometry", "--allow-multiple"], {
        "-o": NAME,
        "--output": NAME,
        "--cursor": /^(on|off)$/,
        "-f": /^(png|jpg|ppm)$/,
        "--format": /^(png|jpg|ppm)$/,
        "-q": NUMBER,
        "--quality": NUMBER,
        "--hud": WORD,
        "-d": FILE,
        "--dir": FILE,
        "--filename": FILE_NAME,
        "--interval": NUMBER
    })?.every(word => ["region", "full", "all", "output", "last", "window", "scroll", "draw", "list"].indexOf(word) !== -1);
}

// How large a part of the screen, and where: "10,20 300x200".
const GEOMETRY = /^-?[0-9]+,-?[0-9]+ [0-9]+x[0-9]+$/;
const DECIMAL = /^[0-9.]+$/;

// A file, or an address where one of those is said to do too, and nothing more.
function _one(rest, address) {
    return rest?.length === 1 && (rest[0] === "-" || FILE.test(rest[0]) || (address === true && ADDRESS.test(rest[0])));
}

const _plays = args => _one(_strict(args, ["-q"], {
        "--volume": DECIMAL,
        "--target": NAME,
        "--media-role": NAME,
        "-d": NAME,
        "-D": NAME,
        "--device": NAME,
        "--client-name": ANY,
        "--stream-name": ANY
    }));
const _records = args => {
    const rest = _strict(args, ["-v", "-q", "--raw", "-a"], {
        "--target": NAME,
        "--rate": NUMBER,
        "-r": NUMBER,
        "--channels": NUMBER,
        "-c": NUMBER,
        "--format": NAME,
        "-f": NAME,
        "-t": NAME,
        "-d": /^@?[A-Za-z0-9_.:-]+@?$/,
        "-D": NAME,
        "--device": /^@?[A-Za-z0-9_.:-]+@?$/,
        "--file-format": NAME,
        "--latency": WORD,
        "--latency-msec": NUMBER
    });
    return rest?.length === 0 || _one(rest);
};

const CONTROL = {
    "use:brightness": {
        "brightnessctl": args => _is(_strict(args, ["-q", "--quiet", "-m", "--machine-readable", "-e", "--exponent", "-n"], {
                "-d": NAME,
                "--device": NAME,
                "-c": NAME,
                "--class": NAME,
                "--min-value": NUMBER
            }), ["set", "s"], LEVEL),
        "ddcutil": args => _is(_strict(args, ["--noverify", "--brief", "-t", "--terse", "--async"], DDC), ["setvcp"], /^(0x)?[0-9A-Fa-f]{1,2}$/, LEVEL) || _is(_strict(args, ["--noverify"], DDC), ["setvcp"], /^(0x)?[0-9A-Fa-f]{1,2}$/, ["+", "-"], NUMBER),
        "dms": args => args[0] === "brightness" && _simple(args),
        "light": _simple,
        "wlsunset": _simple,
        "hyprsunset": _simple,
        "gammastep": _simple
    },
    "use:power-profile": {
        "powerprofilesctl": args => _is(args, ["set"], NAME),
        "tuned-adm": args => _is(args, ["profile"], NAME),
        "asusctl": args => args[0] !== "anime" && _simple(args),
        "supergfxctl": _simple
    },
    "use:power": {
        "systemctl": args => _is(_strict(args, ["-i", "--no-pager"], {}), ["poweroff", "reboot", "suspend", "hibernate", "hybrid-sleep", "suspend-then-hibernate"]),
        "loginctl": args => _is(args, ["lock-session", "lock-sessions", "suspend", "poweroff", "reboot", "hibernate"])
    },
    "use:networks": {
        "nmcli": _nmcliControl,
        "rfkill": args => _is(args, ["block", "unblock", "toggle"], NAME),
        "tailscale": args => _is(args, ["up", "down"]) || _is(args, ["switch", "ping"], NAME) || (args[0] === "set" && args.length > 1 && _all(args.slice(1), /^--(exit-node|exit-node-allow-lan-access|accept-routes|accept-dns|shields-up)=[A-Za-z0-9_.:-]*$/)),
        "mullvad": args => ["status", "connect", "disconnect", "reconnect", "relay"].indexOf(args[0]) !== -1 && _simple(args),
        "nordvpn": args => ["status", "connect", "disconnect", "countries", "cities", "groups", "settings", "account"].indexOf(args[0]) !== -1 && _simple(args),
        "protonvpn": args => ["status", "connect", "disconnect", "countries", "cities"].indexOf(args[0]) !== -1 && _simple(args),
        "warp-cli": args => ["status", "connect", "disconnect"].indexOf(args[0]) !== -1 && _simple(args),
        "netbird": args => ["status", "up", "down"].indexOf(args[0]) !== -1 && _simple(args)
    },
    "use:bluetooth": {
        "bluetoothctl": args => {
            const rest = _strict(args, [], {
                "--timeout": NUMBER
            });
            return _is(rest, ["power", "scan", "discoverable", "pairable"], _ON_OFF) || _is(rest, ["connect", "disconnect", "pair", "trust", "untrust", "remove", "info"], MAC);
        }
    },
    "use:services": {
        "systemctl": _systemctlControl,
        "journalctl": args => !!_strict(args, ["--user", "--system", "-b", "-k", "--dmesg", "-f", "--follow", "-r", "--reverse", "-q", "--quiet", "--no-pager", "-e", "-x", "--utc", "--no-hostname", "-a", "--disk-usage", "--list-boots"], {
                "-u": UNIT,
                "--unit": UNIT,
                "--user-unit": UNIT,
                "-n": /^([0-9]+|all)$/,
                "--lines": /^([0-9]+|all)$/,
                "-o": NAME,
                "--output": NAME,
                "-p": NAME,
                "--priority": NAME,
                "-S": ANY,
                "--since": ANY,
                "-U": ANY,
                "--until": ANY,
                "-g": ANY,
                "--grep": ANY,
                "-t": NAME,
                "--identifier": NAME
            })?.every(word => /^[A-Z_]+=[A-Za-z0-9_.:@-]+$/.test(word))
    },
    "use:containers": {
        "docker": _docker,
        "podman": _docker
    },
    "use:container-cleanup": {
        "docker": _dockerCleanup,
        "podman": _dockerCleanup
    },
    "use:terminal-sessions": {
        // Not a format with a command in it, which tmux runs.
        "tmux": args => !args.some(arg => arg.indexOf("#(") !== -1) && ["list-sessions", "ls", "list-panes", "list-windows", "list-clients", "has-session", "kill-session", "switch-client", "new-session", "rename-session"].indexOf(args[0]) !== -1 && _strict(args.slice(1), ["-a", "-d"], {
                "-F": ANY,
                "-t": ANY,
                "-s": NAME,
                "-n": NAME,
                "-c": /^[\/~][^\0]*$/
            })?.length === (args[0] === "rename-session" ? 1 : 0),
        "zellij": args => _is(_strict(args, ["-n", "--no-formatting", "-s", "--short"], {}), ["list-sessions", "ls"]) || _is(args, ["kill-session"], NAME)
    },
    "use:drives": {
        "udisksctl": args => {
            const rest = _strict(args, ["--no-user-interaction", "-f", "--force"], {
                "-b": /^\/dev\/[A-Za-z0-9\/_-]+$/,
                "--block-device": /^\/dev\/[A-Za-z0-9\/_-]+$/,
                "-d": NAME,
                "--drive": NAME
            });
            return _is(rest, ["mount", "unmount", "power-off", "lock", "info", "status", "dump"]);
        }
    },
    "use:phone": {
        "kdeconnect-cli": args => _strict(args, ["-l", "--list-devices", "-a", "--list-available", "--id-only", "--name-only", "--id-name-only", "--refresh", "--ring", "--ping", "--pair", "--unpair", "--encryption-info", "--list-notifications", "--list-commands", "--lock", "--unlock", "--send-clipboard"], {
                "-d": NAME,
                "--device": NAME,
                "-n": ANY,
                "--name": ANY,
                "--ping-msg": ANY,
                "--share-text": ANY,
                "--share": /^https?:\/\/[^\s]+$/
            })?.length === 0
    },
    "use:screenshot": {
        "dms": _screenshot,
        "grim": args => {
            const rest = _strict(args, ["-c", "-h"], {
                "-g": GEOMETRY,
                "-s": DECIMAL,
                "-t": NAME,
                "-q": NUMBER,
                "-l": NUMBER,
                "-o": NAME
            });
            return rest?.length === 0 || _one(rest);
        }
    },
    "use:record-screen": {
        "gpu-screen-recorder": args => _is(args, ["--info", "--version", "--list-audio-devices", "--list-application-audio", "--list-capture-options", "--list-monitors"]) || _strict(args, [], {
                "-w": WORD,
                "-region": WORD,
                "-s": WORD,
                "-c": NAME,
                "-f": NUMBER,
                "-fm": NAME,
                "-a": /^[A-Za-z0-9_.:| -]+$/,
                "-ac": NAME,
                "-ab": NUMBER,
                "-k": NAME,
                "-q": NAME,
                "-bm": NAME,
                "-cr": NAME,
                "-tune": NAME,
                "-encoder": NAME,
                "-keyint": DECIMAL,
                "-cursor": NAME,
                "-v": NAME,
                "-fallback-cpu-encoding": NAME,
                "-restore-portal-session": NAME,
                "-o": FILE
            })?.length === 0,
        "wf-recorder": args => _strict(args, ["-y", "--overwrite", "-a", "--audio", "-D", "--no-damage", "--no-dmabuf"], {
                "--audio": NAME,
                "-g": GEOMETRY,
                "--geometry": GEOMETRY,
                "-o": NAME,
                "--output": NAME,
                "-c": NAME,
                "--codec": NAME,
                "-C": NAME,
                "-m": NAME,
                "-r": NUMBER,
                "-x": NAME,
                "-p": /^(preset|crf|qp|tune|profile|level|b)=[A-Za-z0-9.]+$/,
                "-f": FILE,
                "--file": FILE
            })?.length === 0,
        "wl-screenrec": args => _strict(args, ["--audio", "--no-hw"], {
                "-g": GEOMETRY,
                "-o": NAME,
                "--codec": NAME,
                "--audio-device": NAME,
                "-b": /^[0-9.]+ ?[KMGkmg]?i?B$/,
                "-f": FILE
            })?.length === 0
    },
    "use:record-sound": {
        "pw-record": _records,
        "parec": _records,
        "parecord": _records,
        "arecord": _records,
        "cava": args => _is(args, ["-p"], FILE) || _is(args, ["-p"], ["/dev/stdin"])
    },
    "use:play": {
        "pw-play": _plays,
        "paplay": _plays,
        "aplay": _plays,
        "canberra-gtk-play": args => args.length > 0 && _strict(args, [], {
                "-i": NAME,
                "--id": NAME,
                "-d": ANY,
                "--description": ANY,
                "-V": /^-?[0-9.]+$/,
                "--volume": /^-?[0-9.]+$/,
                "-f": FILE,
                "--file": FILE
            })?.length === 0,
        "mpv": args => _one(_strict(args, ["--no-video", "--no-terminal", "--really-quiet", "--no-config", "--mute=yes", "--loop", "--no-osc", "--keep-open=no", "--force-window=no", "--profile=low-latency"], {
                "--volume": DECIMAL,
                "--loop-file": NAME,
                "--loop": NAME,
                "--title": ANY,
                "--start": DECIMAL,
                "--speed": DECIMAL
            }, true), true),
        "ffplay": args => _one(_strict(args, ["-nodisp", "-autoexit", "-an", "-hide_banner"], {
                "-loglevel": NAME,
                "-volume": NUMBER,
                "-loop": NUMBER,
                "-rtsp_transport": NAME,
                "-window_title": ANY
            }, true), true),
        // No file: it can be a list of others, which it follows.
        "vlc": args => _is(_strict(args, ["--qt-start-minimized", "--play-and-exit", "--no-video-title-show"], {
                "--meta-title": ANY
            }), ADDRESS)
    },
    "use:devices": {
        "openrgb": args => _strict(args, ["-l", "--list-devices", "--noautoconnect"], {
                "-d": NAME,
                "--device": NAME,
                "-z": NAME,
                "--zone": NAME,
                "-m": NAME,
                "--mode": NAME,
                "-c": /^[0-9A-Fa-f,]+$/,
                "--color": /^[0-9A-Fa-f,]+$/,
                "-b": NUMBER,
                "--brightness": NUMBER,
                "-s": NUMBER,
                "--speed": NUMBER,
                "-p": NAME,
                "--profile": NAME
            })?.length === 0,
        "liquidctl": args => _is(_strict(args, ["--json"], {
                "-m": ANY,
                "--match": ANY,
                "-n": NUMBER,
                "--pick": NUMBER
            }), ["status", "list", "initialize"]) || (args.indexOf("set") !== -1 && _simple(args)),
        "librepods-ctl": _simple,
        "headsetcontrol": _simple,
        "rivalcfg": _simple,
        "cardwire": args => _is(args, ["get", "status", "list"]) || _is(args, ["set"], NAME),
        "awcc": _simple
    },
    "use:modem": {
        "mmcli": args => args.length > 0 && _all(args, /^(-[A-Za-z]|--(?!create-file)[a-z0-9-]+(=[^\/\0]*)?|[0-9]+|any|\/org\/freedesktop\/ModemManager1\/[A-Za-z0-9\/]+|--[a-z]+=\/org\/freedesktop\/ModemManager1\/[A-Za-z0-9\/]+)$/)
    },
    "use:virtual-machines": {
        "virsh": args => {
            const rest = _strict(args, ["-q", "--quiet", "--all", "--name", "--title", "--inactive", "--state-running"], {
                "-c": /^qemu:\/\/\/(system|session)$/,
                "--connect": /^qemu:\/\/\/(system|session)$/
            });
            return _is(rest, ["list", "net-list", "pool-list"]) || _is(rest, ["start", "shutdown", "reboot", "suspend", "resume", "destroy", "dominfo", "domstate", "domifaddr", "domstats", "vncdisplay", "domdisplay"], NAME);
        }
    },
    // A text, or the keys that paste one, and no others: what is there stays there until the
    // user does something with it. Not one with a control character, which could be Enter.
    "use:paste": {
        "wtype": args => _is(_strict(args, [], {
                "-d": NUMBER,
                "-s": NUMBER
            }, true), PLAIN) || /^(-[sd] [0-9]+ )*(-M ctrl (-M shift )?(-P v -p v|-k v|v)|-M shift (-P Insert -p Insert|-k Insert))( -m (ctrl|shift)){0,2}$/i.test(args.join(" ")),
        "ydotool": args => ["key 29:1 47:1 47:0 29:0", "key 29:1 42:1 47:1 47:0 42:0 29:0", "key 42:1 110:1 110:0 42:0"].indexOf(args.join(" ")) !== -1,
        "dms": args => ["cl", "clipboard"].indexOf(args[0]) !== -1 && args[1] === "send-paste" && _strict(args.slice(2), ["-s", "--shift"], {})?.length === 0
    },
    "use:calendar": {
        "khal": args => ["list", "calendar", "at", "search", "printcalendars", "new"].indexOf(args[0]) !== -1 && !!_strict(args.slice(1), ["-o", "--once", "--notstarted"], {
                "-a": ANY,
                "--include-calendar": ANY,
                "--calendar": ANY,
                "-d": ANY,
                "--exclude-calendar": ANY,
                "-f": ANY,
                "--format": ANY,
                "-df": ANY,
                "--day-format": ANY,
                "--json": NAME,
                "-l": ANY,
                "--location": ANY,
                "-g": ANY,
                "--categories": ANY,
                "-r": NAME,
                "--repeat": NAME,
                "-u": ANY,
                "--until": ANY,
                "-m": ANY,
                "--alarms": ANY,
                "--url": ANY
            }),
        "dcal": args => args[0] === "ipc" && /^[a-z]+\.[A-Za-z]+$/.test(args[1] ?? "") && _all(args.slice(2), /^[A-Za-z]+=[^\0]*$/)
    },
    "use:audio-effects": {
        "easyeffects": args => _is(args, ["-s", "-p", "--active-presets", "--presets"]) || _is(args, ["-b", "--bypass"], /^[123]$/) || _is(args, ["-l", "--load-preset"], /^[^\/\0]*$/) || _is(args, ["-a", "--active-preset"], ["input", "output"])
    }
};

// Applications: starting one is what `apps` lets a plugin do. With an address at most, as
// what else they are told may be a file to open or a program to run.
const APPS = ["firefox", "firefox-developer-edition", "librewolf", "zen-browser", "chromium", "google-chrome-stable", "google-chrome", "brave", "brave-browser", "vivaldi", "vivaldi-stable", "microsoft-edge-stable", "steam", "lutris", "heroic", "discord", "vesktop", "spotify", "spotify-launcher", "thunderbird", "obsidian", "telegram-desktop", "signal-desktop", "element-desktop", "slack", "pavucontrol", "pwvucontrol", "blueman-manager", "nm-connection-editor", "easyeffects", "qpwgraph", "helvum", "btop", "virt-manager", "gnome-calendar", "gnome-control-center", "gnome-system-monitor", "plasma-systemmonitor", "systemsettings", "kdeconnect-app", "kdeconnect-sms", "kdeconnect-settings", "localsend", "bitwarden-desktop", "keepassxc", "1password", "jellyfinmediaplayer", "feishin"];
const FOLDERS = ["nautilus", "dolphin", "thunar", "nemo", "pcmanfm", "pcmanfm-qt", "caja"];

// Browsers, which open a page as xdg-open does: with whatever the address carries.
const BROWSERS = APPS.slice(0, APPS.indexOf("steam"));

function _page(program, args, access) {
    const rest = ["--new-window", "--new-tab", "--private-window", "--incognito"].indexOf(args[0]) !== -1 ? args.slice(1) : args;
    return BROWSERS.indexOf(program) !== -1 && HOST["xdg-open"](rest, access);
}

function _application(program, args) {
    if (program === "gtk-launch")
        return args.length === 1 && /^[A-Za-z0-9_.-]+$/.test(args[0]);
    if (program === "flatpak")
        return args.length === 2 && args[0] === "run" && /^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)+$/.test(args[1]);
    if (APPS.indexOf(program) === -1 && FOLDERS.indexOf(program) === -1)
        return false;
    return args.length === 0 || (args.length === 1 && ((FOLDERS.indexOf(program) !== -1 && /^\/[^\0]*$/.test(args[0])) || (program === "lutris" && /^lutris:rungame(id)?\/[A-Za-z0-9_-]+$/.test(args[0])) || (program === "steam" && /^steam:\/\/[a-z]+(\/[A-Za-z0-9_.-]+)*\/?$/.test(args[0]))));
}

// What opens a window for a plugin that may have windows: a question to the user, and a view of
// one of the screens. Not one for a password.
const _TEXT_ANSWERS = ["--entry", "--question", "--info", "--warning", "--error", "--color-selection", "--calendar", "--no-wrap", "--show-palette"];
const EDITED = /^(-|\/(?!proc\/|dev\/|sys\/)[^\0]*)$/;
// Programs that let the user draw on a picture they are given.
const EDITORS = {
    "swappy": true,
    "satty": true
};
const WINDOWED = {
    "zenity": args => _strict(args, _TEXT_ANSWERS.concat(["--file-selection", "--directory", "--multiple", "--save", "--confirm-overwrite", "--modal"]), {
            "--title": ANY,
            "--text": ANY,
            "--entry-text": ANY,
            "--ok-label": ANY,
            "--cancel-label": ANY,
            "--file-filter": ANY,
            "--filename": ANY,
            "--separator": ANY,
            "--color": WORD,
            "--width": NUMBER,
            "--height": NUMBER
        })?.length === 0,
    "kdialog": args => {
        const rest = _strict(args, ["--getopenfilename", "--getsavefilename", "--getexistingdirectory", "--multiple", "--separate-output", "--getcolor", "--geticon", "--yesno", "--msgbox", "--inputbox"], {
            "--title": ANY
        });
        return !!rest && rest.length < 3 && rest.length < args.length;
    },
    "swappy": args => _strict(args, [], {
            "-f": EDITED,
            "--file": EDITED,
            "-o": EDITED,
            "--output-file": EDITED
        })?.length === 0,
    "satty": args => _strict(args, ["--fullscreen", "--early-exit", "--disable-notifications"], {
            "-f": EDITED,
            "--filename": EDITED,
            "-o": EDITED,
            "--output-filename": EDITED,
            "--initial-tool": NAME
        })?.length === 0,
    "wl-mirror": args => _strict(args, ["-c", "--show-cursor", "--no-show-cursor", "-F", "--fullscreen", "--no-fullscreen", "-v", "--verbose", "-i", "--invert-colors", "-f", "--freeze"], {
            "-s": WORD,
            "--scaling": WORD,
            "--scaling-filter": WORD,
            "--fullscreen-output": NAME,
            "-t": NAME,
            "--transform": NAME,
            "-b": NAME,
            "--backend": NAME,
            "--title": ANY
        })?.length === 1 && NAME.test(args[args.length - 1])
};

// The programs that go by one name, as allowing one of them is allowing what the others do.
const FAMILIES = {
    "administrator": ["sudo", "pkexec", "doas", "run0", "su"],
    "terminal": ["kitty", "foot", "footclient", "alacritty", "ghostty", "wezterm", "konsole", "gnome-terminal", "kgx", "ptyxis", "xfce4-terminal", "tilix", "terminator", "xterm", "urxvt", "st", "rio", "xdg-terminal-exec", "x-terminal-emulator"],
    "typing": ["wtype", "ydotool", "dotool", "xdotool"]
};

// Programs without a rule that mean nothing in a sandbox: what works on the whole system,
// draws on the screen, plays or records sound, or reaches a session's own daemon.
const OUTSIDE = ["tmux", "zellij", "distrobox", "toolbox", "machinectl", "systemd-run", "ssh", "scp", "sftp", "mosh", "secret-tool", "busctl", "gdbus", "dbus-send", "qdbus", "qdbus6", "yad", "rofi", "fuzzel", "wofi", "wmenu", "walker", "grim", "grimblast", "hyprshot", "wf-recorder", "wl-screenrec", "gpu-screen-recorder", "wl-mirror", "mpv", "vlc", "ffplay", "cava", "pw-play", "pw-cat", "pw-record", "pw-dump", "pw-mon", "pw-cli", "pw-top", "pw-link", "pw-metadata", "paplay", "parec", "parecord", "aplay", "arecord", "canberra-gtk-play", "spd-say", "mpvpaper", "swaybg", "swww", "awww", "hyprpaper", "hyprlock", "swaylock", "swayidle", "hypridle", "wlr-randr", "kanshictl", "driftwm", "mmsg", "mangoctl", "wlrctl", "wayvnc", "libinput", "evtest", "udevadm", "fprintd-list", "cliphist", "makoctl", "dunstctl", "swaync-client", "rbw", "systemd-creds", "cardwire", "awcc", "dbus-monitor", "bottles-cli", "openrgb", "solaar", "headsetcontrol", "rivalcfg", "liquidctl", "librepods-ctl", "localectl", "timedatectl", "hostnamectl", "mmcli", "iwctl", "wpa_cli", "dconf", "kwriteconfig6", "kreadconfig6", "virsh", "lpstat", "lpq", "obs-cmd", "gamemoded", "nix", "nix-shell", "nix-env", "nixos-rebuild", "gapplication", "linux-wallpaperengine"];

// What `dms` does for the session. Its other subcommands work on what they are given, and
// run inside the sandbox.
const DMS_OUTSIDE = ["ipc", "cl", "clipboard", "notify", "keybinds", "screenshot", "brightness", "run", "restart", "kill", "open", "plugins", "dpms", "randr", "setup", "update", "greeter", "auth", "backup", "autostart", "trash", "windowrules", "profile", "session", "system", "sync", "picked", "saved"];

function _has(map, name) {
    return Object.prototype.hasOwnProperty.call(map, name);
}

// Every program that comes to the shell. "dms ipc" is only that subcommand of it.
const _HOST_PROGRAMS = Object.keys(Object.assign({}, HOST, ...Object.values(CONTROL), ...OUTSIDE.concat(APPS, FOLDERS, Object.keys(WINDOWED), ["gtk-launch"], ...Object.values(FAMILIES)).map(name => ({
            [name]: true
        })))).filter(name => name !== "dms").concat(DMS_OUTSIDE.map(name => "dms " + name));

// The programs a worker leaves to the shell, with the ones its plugins were given by `names`.
function hostPrograms(names) {
    return _HOST_PROGRAMS.concat((names ?? []).filter(name => !_has(FAMILIES, name) && name !== "dms" && _HOST_PROGRAMS.indexOf(name) === -1));
}

// What a plugin may be allowed to run without limits, by the name the permission has.
function familyOf(program) {
    const name = _name(program);
    return Object.keys(FAMILIES).find(family => FAMILIES[family].indexOf(name) !== -1) ?? name;
}

function runPermission(program) {
    return "run:" + familyOf(program);
}

// Calls that make a service run what the caller gives it, which is more than using it.
const DBUS_LOADS = {
    "org.clight.clight": ["Load", "Unload"]
};

// A command line that talks to one service of a bus, as { bus, name, risky }, or null.
function _busLine(program, args) {
    const service = /^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z_][A-Za-z0-9_-]*)+$/;
    let bus = "";
    let name = "";
    let method = "";
    let rest = null;
    switch (program) {
    case "busctl":
        bus = args.indexOf("--user") !== -1 ? "session" : "system";
        rest = _strict(args, ["--user", "--system", "-j", "--no-pager", "-q", "--quiet", "--no-legend", "--list", "--verbose", "-l", "--full", "--xml-interface"], {
            "--json": /^(short|pretty|off)$/,
            "--timeout": WORD,
            "--expect-reply": WORD,
            "--auto-start": WORD
        });
        // An argument of a call may look like an option after the "--" only.
        if (!rest || ["call", "get-property", "set-property", "introspect", "tree", "status", "monitor", "wait"].indexOf(rest[0]) === -1 || (["tree", "monitor"].indexOf(rest[0]) !== -1 && rest.length !== 2))
            return null;
        name = rest[1];
        method = rest[0] === "call" ? rest[4] : "";
        break;
    case "gdbus":
        rest = _strict(args.slice(1), ["--session", "-e", "--system", "-y", "-r", "--recurse", "-x", "--xml", "-p", "--only-properties"], {
            "--dest": service,
            "-d": service,
            "--object-path": WORD,
            "-o": WORD,
            "--method": WORD,
            "-m": WORD,
            "--timeout": NUMBER,
            "-t": NUMBER
        }, true);
        if (!rest || ["call", "introspect", "monitor"].indexOf(args[0]) === -1)
            return null;
        bus = args.indexOf("--system") !== -1 || args.indexOf("-y") !== -1 ? "system" : args.indexOf("--session") !== -1 || args.indexOf("-e") !== -1 ? "session" : "";
        name = _valueOf(args, ["--dest", "-d"]);
        method = args[0] === "call" ? _valueOf(args, ["--method", "-m"]) : "";
        break;
    case "dbus-send":
        rest = _strict(args, ["--session", "--system", "--print-reply", "--print-reply=literal", "--type=method_call"], {
            "--dest": service,
            "--reply-timeout": NUMBER
        });
        if (!rest)
            return null;
        bus = args.indexOf("--system") !== -1 ? "system" : "session";
        name = _valueOf(args, ["--dest"]);
        method = rest[1];
        break;
    case "gapplication":
        rest = args;
        bus = "session";
        name = ["action", "launch", "list-actions"].indexOf(args[0]) !== -1 ? args[1] : "";
        break;
    case "qdbus":
    case "qdbus6":
        rest = _strict(args, ["--system", "--literal"], {});
        if (!rest || rest.length === 0)
            return null;
        bus = args.indexOf("--system") !== -1 ? "system" : "session";
        name = rest[0];
        method = rest[2];
        break;
    default:
        return null;
    }
    const member = (method ?? "").substring((method ?? "").lastIndexOf(".") + 1);
    if ((DBUS_LOADS[name] ?? []).indexOf(member) !== -1)
        return null;
    return bus !== "" && typeof name === "string" && service.test(name) ? {
        bus: bus,
        name: name,
        method: member,
        words: rest.concat(args.map(arg => arg.substring(arg.lastIndexOf(".") + 1)))
    } : null;
}

// The value of an option that is given once. "" if it is not there, or there twice.
function _valueOf(args, names) {
    const found = [];
    args.forEach((arg, i) => {
        if (names.indexOf(arg) !== -1)
            found.push(args[i + 1] ?? "");
        else if (names.some(name => name.startsWith("--") && arg.startsWith(name + "=")))
            found.push(arg.substring(arg.indexOf("=") + 1));
    });
    return found.length === 1 ? found[0] : "";
}

// The saved password a secret-tool line is about, by the first thing it is looked up by:
// "service=todoist". "" if it is about none in particular.
function _secretLine(args) {
    const rest = _strict(args.slice(1), [], args[0] === "store" ? {
        "-l": ANY,
        "--label": ANY
    } : {});
    if (!rest || ["store", "lookup", "clear"].indexOf(args[0]) === -1 || rest.length < 2 || rest.length % 2 !== 0)
        return "";
    // Twice the same attribute is only one of them to the program.
    const names = rest.filter((word, i) => i % 2 === 0);
    // The schema is what kind of password it is, which many share.
    const at = 2 * names.findIndex(name => name !== "xdg:schema");
    return at >= 0 && names.every((name, i) => names.indexOf(name) === i) && /^[A-Za-z0-9_.:-]+$/.test(rest[at]) && /^[A-Za-z0-9 _.:@\/-]+$/.test(rest[at + 1]) ? rest[at] + "=" + rest[at + 1] : "";
}

// The permission that is for exactly this command line and others like it, "" if there is
// none: it can still be allowed as it is, or its program with any arguments.
function permissionFor(command) {
    const program = _known(command[0]);
    const args = command.slice(1);
    if (!program)
        return "";
    const control = Object.keys(CONTROL).find(name => _has(CONTROL[name], program) && CONTROL[name][program](args) === true);
    if (control)
        return control;
    if (_application(program, args))
        return "apps";
    if (_has(WINDOWED, program) && WINDOWED[program](args) === true)
        return "windows";
    if (program === "secret-tool") {
        const secret = _secretLine(args);
        return secret ? "secret:" + secret : "";
    }
    const service = _busLine(program, args);
    return service ? "dbus:" + service.bus + ":" + service.name : "";
}

// Where the arguments of a program are files it opens: by their option, or "" for the one
// that has none. "write" is what it makes.
const FILES = {
    "pw-play": {
        "": "read"
    },
    "paplay": {
        "": "read"
    },
    "aplay": {
        "": "read"
    },
    "mpv": {
        "": "read"
    },
    "ffplay": {
        "": "read"
    },
    "canberra-gtk-play": {
        "-f": "read",
        "--file": "read"
    },
    "pw-record": {
        "": "write"
    },
    "parecord": {
        "": "write"
    },
    "parec": {
        "": "write"
    },
    "arecord": {
        "": "write"
    },
    "grim": {
        "": "write"
    },
    "gpu-screen-recorder": {
        "-o": "write"
    },
    "wf-recorder": {
        "-f": "write",
        "--file": "write"
    },
    "wl-screenrec": {
        "-f": "write"
    },
    "cava": {
        "-p": "read"
    },
    "swappy": {
        "-f": "read",
        "--file": "read",
        "-o": "write",
        "--output-file": "write"
    },
    "satty": {
        "-f": "read",
        "--filename": "read",
        "-o": "write",
        "--output-filename": "write"
    }
};

// Programs that take data as their input. No other is given any: it could be commands.
function takesInput(command) {
    const program = _name(command[0]);
    return program === "wl-copy" || (program === "xclip" && command.indexOf("-o") === -1 && command.indexOf("-out") === -1) || (program === "xsel" && command.some(arg => /^(-i|--input|-ib|-bi)$/.test(arg))) || (_has(FILES, program) && command[command.length - 1] === "-" && (FILES[program][""] === "read" || _has(EDITORS, program))) || (program === "cava" && command[2] === "/dev/stdin") || (program === "dms" && ["cl", "clipboard"].indexOf(command[1]) !== -1 && command[2] === "copy" && _copied(command.slice(2))?.length === 0) || (program === "cliphist" && ["decode", "delete"].indexOf(command[1]) !== -1) || (program === "secret-tool" && command[1] === "store");
}

// Options of those that take a text, which can look like a file.
const _NAMING = ["--title", "--client-name", "--stream-name", "-window_title"];

// The files of a command line that a rule passed, as the runtime takes them: [{ arg, from, mode }],
// the argument, where in it the path begins, and what is done with it.
function filesOf(command) {
    const takes = FILES[_name(command[0])];
    if (!takes)
        return [];
    const out = [];
    command.forEach((arg, i) => {
        const equals = arg.startsWith("--") ? arg.indexOf("=") : -1;
        if (i === 0)
            return;
        if (equals !== -1 && _has(takes, arg.substring(0, equals)) && FILE.test(arg.substring(equals + 1)))
            out.push({
                arg: i,
                from: equals + 1,
                mode: takes[arg.substring(0, equals)]
            });
        else if (FILE.test(arg) && _has(takes, command[i - 1]))
            out.push({
                arg: i,
                from: 0,
                mode: takes[command[i - 1]]
            });
        else if (FILE.test(arg) && _has(takes, "") && _NAMING.indexOf(command[i - 1]) === -1)
            out.push({
                arg: i,
                from: 0,
                mode: takes[""]
            });
    });
    return out;
}

// What a cava configuration may say here: how it listens and what it prints, no file.
const _CAVA = "^[[:space:]]*(\\[[a-z]+\\]|[a-z0-9_]+[[:space:]]*=[[:space:]]*[a-z0-9_.:-]*)[[:space:]]*([;#].*)?$";

// A command line as the shell runs it, where that is not as the plugin wrote it: { command,
// files }. `now` is a name for a picture that has none, without what its type is called.
function prepared(command, now) {
    const program = _name(command[0]);
    if (program === "cava") {
        const file = command[2] !== "/dev/stdin";
        return {
            command: ["sh", "-c", "grep -iE -e \"$1\" " + (file ? "-- \"$2\" " : "") + "| grep -ivE -e \"$3\" | exec cava -p /dev/stdin", "cava", _CAVA, command[2], "raw_target|theme|live_config"],
            files: file ? [
                {
                    arg: 5,
                    from: 0,
                    mode: "read"
                }
            ] : []
        };
    }
    if (program === "dms" && command[1] === "screenshot") {
        const dir = _valueOf(command, ["-d", "--dir"]);
        if (!dir || ["--no-file", "--stdout", "-g", "--geometry"].some(flag => command.indexOf(flag) !== -1))
            return {
                command: command.filter((arg, i) => !/^(-d|--dir|--filename)(=|$)/.test(arg) && !/^(-d|--dir|--filename)$/.test(command[i - 1])),
                files: []
            };
        const type = _valueOf(command, ["-f", "--format"]) || "png";
        const rest = [];
        for (let i = 0; i < command.length; i++) {
            if (["-d", "--dir", "--filename"].indexOf(command[i]) !== -1)
                i++;
            else if (!/^--(dir|filename)=/.test(command[i]))
                rest.push(command[i]);
        }
        const file = dir.replace(/\/+$/, "") + "/" + (_valueOf(command, ["--filename"]) || now + "." + type);
        return {
            command: rest.concat(["--shown-path", file, "--write-to", file]),
            files: [
                {
                    arg: rest.length + 3,
                    from: 0,
                    mode: "write"
                }
            ]
        };
    }
    // A file can be a list of others and of addresses, which it would follow.
    if (program === "mpv" && !command.some(arg => ADDRESS.test(arg))) {
        const alone = [command[0], "--access-references=no", "--ytdl=no"].concat(command.slice(1));
        return {
            command: alone,
            files: filesOf(alone)
        };
    }
    if (program === "ffplay" && !command.some(arg => ADDRESS.test(arg))) {
        const alone = [command[0], "-protocol_whitelist", "file,crypto,data"].concat(command.slice(1));
        return {
            command: alone,
            files: filesOf(alone)
        };
    }
    // The file is there by then, which it asks about.
    const all = program === "wf-recorder" && command.indexOf("-y") === -1 ? command.concat(["-y"]) : command;
    return {
        command: all,
        files: filesOf(all)
    };
}

// The program a line of systemd-run starts for the user, which is all that it does then.
function _inner(command) {
    if (_known(command[0]) !== "systemd-run")
        return command;
    let i = 1;
    while (["--user", "--scope", "-q", "--quiet", "--collect"].indexOf(command[i]) !== -1)
        i++;
    if (command[i] === "--")
        i++;
    return i < command.length && command[i] !== HOLE && !command[i].startsWith("-") && command.indexOf("--user") !== -1 && command.indexOf("--user") < i ? command.slice(i) : command;
}

// If a dialog of a command line says which files the user chose.
function choosesFiles(command) {
    const program = _known(command[0]);
    return (program === "zenity" && command.indexOf("--file-selection") !== -1) || (program === "kdialog" && command.some(arg => /^--get(open|save|existing)/.test(arg)));
}

// A dialog to choose files as the shell shows it: { command, saving, separator, paths(output) }. It
// opens in a folder and not with a file chosen already, and asks before one is replaced.
function fileDialog(command) {
    const out = [command[0]];
    const zenity = _known(command[0]) === "zenity";
    const saving = command.indexOf("--save") !== -1 || command.indexOf("--getsavefilename") !== -1;
    const multiple = command.indexOf("--multiple") !== -1;
    const lines = zenity || !multiple || command.indexOf("--separate-output") !== -1;
    const place = path => saving && /^(\/|[^\/]+$)/.test(path) ? path : path.startsWith("/") ? path.replace(/\/*$/, "/") : "";
    // Zenity takes "\n" for what it stands for.
    const separator = zenity ? (command.some(arg => /^--separator(=|$)/.test(arg)) ? _valueOf(command, ["--separator"]) : "|").replace(/\\n/g, "\n").replace(/\\t/g, "\t") : "\n";
    let placed = zenity;
    for (let i = 1; i < command.length; i++) {
        const arg = command[i];
        if (zenity && /^--filename(=|$)/.test(arg)) {
            const path = place(arg === "--filename" ? command[++i] : arg.substring(11));
            if (path)
                out.push("--filename=" + path);
        } else if (zenity && /^--separator(=|$)/.test(arg)) {
            i += arg === "--separator" ? 1 : 0;
        } else if (arg === "--title") {
            out.push(arg, command[++i]);
        } else if (!placed && !arg.startsWith("--")) {
            placed = true;
            out.push(place(arg) || ".");
        } else {
            out.push(arg);
        }
    }
    if (zenity && saving && out.indexOf("--confirm-overwrite") === -1)
        out.push("--confirm-overwrite");
    // By lines, which no name of a file has: the shell puts in what the plugin wants between them.
    if (zenity && multiple)
        out.push("--separator=\n");
    if (!lines)
        out.push("--separate-output");
    return {
        command: out,
        saving: saving,
        separator: lines ? separator : " ",
        paths: output => {
            const text = output.replace(/\n$/, "");
            return (multiple ? text.split("\n") : [text]).filter(path => path.startsWith("/"));
        }
    };
}

// If a command line puts what it is given as input on the clipboard, and that is a text.
function copiesInput(command) {
    const type = _valueOf(command, ["-t", "--type"]);
    return takesInput(command) && ["wl-copy", "dms", "xclip", "xsel"].indexOf(_name(command[0])) !== -1 && !/^image\//.test(type);
}

function _isLine(command) {
    return Array.isArray(command) && command.length > 0 && command.length <= 64 && command.every(arg => typeof arg === "string" && arg.length <= 4096 && arg.indexOf("\0") === -1);
}

// If a command line only asks a bus which services there are, which is no one's in particular.
const _BUS_QUESTIONS = ["ListNames", "ListActivatableNames", "NameHasOwner", "GetNameOwner", "GetConnectionUnixProcessID", "GetConnectionUnixUser"];

function _asksTheBus(program, args) {
    const line = _busLine(program, args);
    return line?.name === "org.freedesktop.DBus" && line.method !== "" && _BUS_QUESTIONS.indexOf(line.method) !== -1;
}

// If the shell runs this command line for any plugin. `access` is what the plugin has:
// { network, localNetwork, clipboardRead, microphone, compositor }.
function allowed(command, access) {
    if (!_isLine(command))
        return false;
    const rule = _rule(command[0]);
    // What it says of itself.
    if (command.length === 2 && (command[1] === "--version" || command[1] === "--help") && _HOST_PROGRAMS.indexOf(_known(command[0])) !== -1)
        return true;
    return (rule !== undefined && rule(command.slice(1), access ?? {}) === true) || _asksTheBus(_known(command[0]), command.slice(1)) || _page(_known(command[0]), command.slice(1), access ?? {});
}

const ACCESS = {
    "network": "network",
    "local_network": "localNetwork",
    "clipboard_read": "clipboardRead",
    "microphone": "microphone",
    "compositor": "compositor",
    "processes": "processes"
};
const MAX_ASKED = 600;

// The permission that is missing for a rule of HOST to let the command line pass, "" for none.
function missing(command, access) {
    if (!_isLine(command))
        return "";
    return Object.keys(ACCESS).find(permission => allowed(command, Object.assign({}, access, {
            [ACCESS[permission]]: true
        }, permission === "local_network" ? {
            network: true
        } : {}))) ?? "";
}

// If a plugin that has `access` may reach an address, which a program is to play.
function _reaches(address, access) {
    return access.localNetwork === true || (access.network === true && _isPublicHttps(address));
}

// What is to happen with a command line of a plugin that has `permissions` and `access`:
//  { run: true, command, files, input, opens, free, pastes }  the shell runs `command` with the
//                              `files` of prepared(). With `input` it gets what the plugin
//                              writes to it, with `free` it may outlast the plugin, with
//                              `opens` it shows something of its own, and with `pastes` it
//                              puts what was copied into a window. `folder` has to be one:
//                              its program opens a file too.
//  { ask: { permission } }     it takes this permission
//  { ask: { command, program } }  it can only be allowed as it is, or `program` for all of
//                              what the program does
//  {}                          neither
// With { any: true } its program is one the plugin may run with any arguments.
function judge(asked, access, permissions, now) {
    if (!_isLine(asked) || !_known(asked[0]))
        return {};
    const has = name => permissions.indexOf(name) !== -1;
    if (has(runPermission(_known(asked[0]))))
        return {
            run: true,
            any: true,
            command: asked,
            files: [],
            input: true,
            free: true
        };
    const command = _withoutPicture(_inner(asked));
    const program = _known(command[0]);
    if (!program)
        return {};
    const opens = program === "xdg-open" || program === "gio" || BROWSERS.indexOf(program) !== -1;
    if (allowed(command, access))
        return {
            run: true,
            command: command,
            files: [],
            input: takesInput(command),
            opens: opens,
            free: opens
        };
    if (command !== asked && has(runPermission(program)))
        return judge(command, access, permissions, now);
    const permission = permissionFor(command);
    if (permission && has(permission)) {
        const far = permission === "use:play" ? command.find(arg => ADDRESS.test(arg) && !_reaches(arg, access)) : undefined;
        if (far !== undefined)
            return {
                ask: {
                    permission: _isPublicHttps(far) ? "network" : "local_network"
                }
            };
        return Object.assign(prepared(command, now ?? "screenshot"), {
            run: true,
            input: takesInput(command),
            opens: permission === "apps",
            folder: FOLDERS.indexOf(program) !== -1 ? command[1] : undefined,
            free: permission === "apps",
            // All but wtype typing a text, which was looked at.
            pastes: permission === "use:paste" && !(program === "wtype" && _strict(command.slice(1), [], {
                    "-d": NUMBER,
                    "-s": NUMBER
                }, true))
        });
    }
    const wants = missing(command, access) || permission;
    if (wants)
        return {
            ask: {
                permission: wants
            }
        };
    // The user has to be able to read all of it.
    return commandText(command).length <= MAX_ASKED ? {
        ask: {
            command: command,
            program: runPermission(program)
        }
    } : {
        ask: {
            permission: runPermission(program)
        }
    };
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
    "dms": ["ipc lock lock", "ipc call lock lock"],
    "grim": ["-"],
    "udevadm": ["monitor"]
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

// The name of a program given as it is on the PATH or by where the system keeps it, "" for
// a file anywhere else. The shell runs it by its name either way.
function _known(program) {
    const name = _name(program);
    return ["", "/usr/bin/", "/bin/", "/usr/local/bin/"].indexOf(program.substring(0, program.length - name.length)) !== -1 ? name : "";
}

function _rule(program) {
    const name = _known(program);
    return name && _has(HOST, name) ? HOST[name] : undefined;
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

// The picture a command line has the shell show as the wallpaper, "" for any other.
function wallpaper(command) {
    if (!_isLine(command) || _known(command[0]) !== "dms" || command[1] !== "ipc")
        return "";
    const call = command.slice(command[2] === "call" ? 3 : 2);
    return call.length === 3 && call[0] === "wallpaper" && call[1] === "set" ? call[2] : "";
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

const EVERYTHING = {
    network: true,
    localNetwork: true,
    clipboardRead: true,
    microphone: true,
    compositor: true
};

// The permissions a command line found in a plugin's code takes, as far as can be told
// from there: `args` are its words, where an unknown one is HOLE or has that in it, and
// `open` says that it goes on. What cannot be told is asked about once it runs.
function wants(args, open) {
    const program = args.length > 0 ? _known(args[0]) : "";
    if (!program || program.indexOf(HOLE) !== -1)
        return [];
    if (NETWORKED.indexOf(program) !== -1)
        return ["network"];
    if (_has(NEEDS, program))
        return NEEDS[program];
    // What it opens is not said: a page, or a file.
    if ((program === "xdg-open" || program === "gio") && args[args.length - 1] === HOLE)
        return [];
    const outside = _outside(program, args[1]);
    if (!outside)
        return [];
    const inner = _inner(args);
    if (inner !== args)
        return wants(inner, open);
    // It goes on with the command, which is asked about for what it is.
    if (program === "systemd-run" && open && args.indexOf("--user") !== -1)
        return [];
    // With something in the place of what is not known: a name, a number, an address, or nothing.
    const fill = value => args.map((arg, i) => i === 0 ? program : arg.split(HOLE).join(arg === HOLE ? value : value.replace(/[^A-Za-z0-9]/g, "")));
    const lines = args.some(arg => arg.indexOf(HOLE) !== -1) ? ["x", "1", "https://x.org/", "00:00:00:00:00:00", "on", "/x", "1,1 1x1", ""].map(fill) : [fill("")];
    const also = open ? lines.concat(...["x", "1", "https://x.org/", "on"].map(value => lines.map(line => line.concat([value])))) : lines;
    for (const line of also) {
        if (allowed(line, {}))
            return [];
    }
    for (const line of also) {
        const name = missing(line, {}) || permissionFor(line);
        // Not one whose own name is not known.
        if (name && !(/^(secret|dbus):/.test(name) && args.some(arg => arg.indexOf(HOLE) !== -1) && name !== permissionFor(fill("y"))))
            return name === "local_network" ? ["local_network", "network"] : [name];
    }
    if (allowed(also[0], EVERYTHING))
        return Object.keys(ACCESS).filter(name => !allowed(also[0], Object.assign({}, EVERYTHING, {
                [ACCESS[name]]: false
            })));
    // What else is done with a container runs programs in it, or makes one of anything.
    if ((program === "docker" || program === "podman") && args.length > 1 && !args[1].startsWith("-") && args[1].indexOf(HOLE) === -1)
        return [runPermission(program)];
    // A line of a program with rules is asked about by itself. Any other takes the program.
    return _has(HOST, program) || Object.values(CONTROL).some(rules => _has(rules, program)) || ["secret-tool", "gapplication", "busctl", "gdbus", "dbus-send", "qdbus", "qdbus6"].indexOf(program) !== -1 ? [] : [runPermission(program)];
}

function isOutside(word) {
    return word !== "dms" && _HOST_PROGRAMS.indexOf(word) !== -1;
}

function _outside(program, first) {
    return program === "dms" ? first === undefined || first.indexOf(HOLE) !== -1 || DMS_OUTSIDE.indexOf(first) !== -1 : _HOST_PROGRAMS.indexOf(program) !== -1;
}
