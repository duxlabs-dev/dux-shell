.pragma library

// Whether a plugin's code can run outside of the shell, told from what it mentions. A plugin
// reaches the shell's own singletons, modules and window types by name, and a worker has
// stand-ins for some of them and not for others. Nothing of the plugin is run to find out.

// What `grep -oE` picks out of a line, and tokens() below picks the same way: an import, a
// Name.member, a service that is assigned as a whole, a Name {, a quoted file name, a request
// or an address on the network, a command line with the texts it starts with, a variable of the environment that is read,
// a quoted path of the user's or the system's, and a member of a service a plugin is handed.
const _ARRAY = "\\[[[:space:]]*((\"[^\"]*\"|'[^']*')[[:space:]]*,?[[:space:]]*)*\\]?";
const PATTERNS = ["^[[:space:]]*import[[:space:]]+(\"[^\"]+\"|[A-Za-z][A-Za-z0-9_.]*)", "(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[?]?\\.[A-Za-z_][A-Za-z0-9_]*", "[:=?][[:space:]]*[A-Z][A-Za-z0-9_]*(Service|Controller)([?]?\\.[A-Za-z_][A-Za-z0-9_]*)?", "(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[[:space:]]*\\{", "[\"'][^\"'[:space:]]+\\.(qml|js)[\"']", "XMLHttpRequest|[\"'](https?|wss?)://[A-Za-z0-9.:_-]*", "((^|[^A-Za-z0-9_.])([A-Za-z_][A-Za-z0-9_]*\\.)?(execDetached|runCommand)[[:space:]]*\\(([^,()[]*,)?[[:space:]]*(\\{[[:space:]]*command[[:space:]]*:[[:space:]]*)?|(^|[^A-Za-z0-9_])command[[:space:]]*[:=][[:space:]]*)(" + _ARRAY + ")?", "\\.exec[[:space:]]*\\([[:space:]]*(" + _ARRAY + "|\\{[[:space:]]*(command[[:space:]]*:[[:space:]]*(" + _ARRAY + ")?)?)", "(^|[^A-Za-z0-9_.])Quickshell\\.env\\([[:space:]]*[\"'][A-Z_]+[\"']", "(^|[^A-Za-z0-9_])(pluginService|popoutService)[?]?\\.[A-Za-z_][A-Za-z0-9_]*", "[\"'](~/[^\"']*|[^\"'[:space:]]*/?\\.(config|local|cache)(/[^\"']*)?|/(home|run|etc|var|mnt|media|opt|root)/[^\"']*)[\"']", "(^|[^A-Za-z0-9_.])imageUrl[[:space:]]*:"];

const _ARRAY_JS = "\\[\\s*(?:(?:\"[^\"]*\"|'[^']*')\\s*,?\\s*)*\\]?";
const MATCHERS = [/^[ \t]*import[ \t]+("[^"]+"|[A-Za-z][A-Za-z0-9_.]*)/g, /(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[?]?\.[A-Za-z_][A-Za-z0-9_]*/g, /[:=?]\s*[A-Z][A-Za-z0-9_]*(?:Service|Controller)(?:[?]?\.[A-Za-z_][A-Za-z0-9_]*)?/g, /(^|[^A-Za-z0-9_.])[A-Z][A-Za-z0-9_]*[ \t]*\{/g, /["'][^"'\s]+\.(qml|js)["']/g, /XMLHttpRequest|["'](?:https?|wss?):\/\/[A-Za-z0-9.:_-]*/g, new RegExp("(?:(?:^|[^A-Za-z0-9_.])(?:[A-Za-z_][A-Za-z0-9_]*\\.)?(?:execDetached|runCommand)\\s*\\((?:[^,()[]*,)?\\s*(?:\\{\\s*command\\s*:\\s*)?|(?:^|[^A-Za-z0-9_])command\\s*[:=]\\s*)(?:" + _ARRAY_JS + ")?", "g"), new RegExp("\\.exec\\s*\\(\\s*(?:" + _ARRAY_JS + "|\\{\\s*(?:command\\s*:\\s*(?:" + _ARRAY_JS + ")?)?)", "g"), /(?:^|[^A-Za-z0-9_.])Quickshell\.env\(\s*["'][A-Z_]+["']/g, /(?:^|[^A-Za-z0-9_])(?:pluginService|popoutService)[?]?\.[A-Za-z_][A-Za-z0-9_]*/g, /["'](?:~\/[^"']*|[^"'\s]*\/?\.(?:config|local|cache)(?:\/[^"']*)?|\/(?:home|run|etc|var|mnt|media|opt|root)\/[^"']*)["']/g, /(?:^|[^A-Za-z0-9_.])imageUrl\s*:/g];

const _COMMAND = /(?:(execDetached|runCommand|\.exec)\s*\(|(?:^|[^A-Za-z0-9_])command\s*[:=])/;

// Modules of the runtime that work without the session's services or the real compositor.
const QUICKSHELL_MODULES = ["Quickshell", "Quickshell.Io", "Quickshell.Widgets", "Quickshell.Sandbox", "Quickshell.Wayland"];
// Windows a worker cannot have. A panel or a floating window of its own it can: the shell
// shows it in a window of the shell's. The lock screen it cannot.
const WINDOW_TYPES = ["WlSessionLock", "WlSessionLockSurface"];
// What Quickshell.Wayland has that asks the user's compositor directly, which a worker is
// not connected to: the other windows, what is on the screen, whether the user is idle.
const WAYLAND_ONLY = ["ToplevelManager", "ScreencopyView", "IdleMonitor", "IdleInhibitor", "ShortcutInhibitor"];

// The command that lists what the files of a plugin mention, a line per find: "file:token".
function command(dir) {
    return ["sh", "-c", "grep -arHoE --include='*.qml' --include='*.js' -e \"$2\" -- \"$1\" | sort -u", "plugin-scan", dir, PATTERNS.join("|")];
}

function _token(raw) {
    const text = raw.trim();
    if (text.startsWith("import"))
        return "import " + text.substring(6).trim();
    if (text === "XMLHttpRequest" || /^["'](https?|wss?):\/\//.test(text))
        return "net " + text.replace(/["']/g, "");
    // A launcher item's picture at an address, which the shell fetches for the plugin.
    if (/(^|[^A-Za-z0-9_.])imageUrl\s*:$/.test(text))
        return "net imageUrl";
    // The two services a plugin component is handed, by the names it is handed them under.
    const handed = /(pluginService|popoutService)[?]?\.([A-Za-z_][A-Za-z0-9_]*)$/.exec(text);
    if (handed)
        return "member " + (handed[1] === "pluginService" ? "PluginService." : "PopoutService.") + handed[2];
    const variable = /Quickshell\.env\(\s*["']([A-Z_]+)["']$/.exec(text);
    if (variable)
        return "env " + variable[1];
    if (/^["'](~\/|[^"'\s]*\/?\.(config|local|cache)(\/|["'])|\/(home|run|etc|var|mnt|media|opt|root)\/)/.test(text) && !/\.(qml|js)["']$/.test(text))
        return "path " + text.slice(1, -1);
    const head = _COMMAND.exec(text);
    if (head) {
        // { args: the texts the command line starts with, open: if it goes on past them,
        // call: if it is a call, which runs a command whatever else the plugin has }
        const start = text.indexOf("[", head.index + head[0].length);
        const args = [];
        if (start !== -1) {
            const quoted = /"([^"]*)"|'([^']*)'/g;
            const list = text.substring(start);
            for (let match = quoted.exec(list); match; match = quoted.exec(list))
                args.push(match[1] ?? match[2]);
        }
        return "cmd " + JSON.stringify({
            args: args,
            open: start === -1 || !text.endsWith("]"),
            call: head[1] !== undefined
        });
    }
    if (text.startsWith("\"") || text.startsWith("'"))
        return "file " + text.slice(1, -1);
    const name = text.replace(/^[^A-Z]+/, "");
    if (name.endsWith("{"))
        return "type " + name.slice(0, -1).trim();
    return name.indexOf(".") === -1 ? "name " + name : "member " + name.replace("?.", ".");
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
            out.push(_token(best[0]));
            position = best.index + best[0].length;
        }
    }
    return out;
}

// The command's output as { file relative to dir: [token] }.
function parse(output, dir) {
    const found = {};
    const prefix = dir.endsWith("/") ? dir : dir + "/";
    for (const line of String(output || "").split("\n")) {
        const match = /^(.*?\.(?:qml|js)):(.*)$/.exec(line);
        if (!match || !match[1].startsWith(prefix))
            continue;
        const file = match[1].substring(prefix.length);
        (found[file] = found[file] || []).push(_token(match[2]));
    }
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

// What one file mentions that a worker does not have, added to `blockers`, and the shell
// singletons it uses, added to `uses`.
function _check(list, api, blockers, uses) {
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
            if (_has(WINDOW_TYPES, text) || _has(WAYLAND_ONLY, text) || _has(api.TYPES, text))
                blockers[text] = true;
        } else if (kind === "name") {
            // Handed on or listened to as a whole, which says nothing of what is used of it.
            if (_has(api.SHELL, text))
                (api.SANDBOX[text] === undefined ? blockers : uses)[text] = true;
        } else if (kind === "member") {
            const dot = text.indexOf(".");
            const name = text.substring(0, dot);
            const member = text.substring(dot + 1);
            if (_has(WAYLAND_ONLY, name))
                blockers[name] = true;
            if (!_has(api.SHELL, name))
                continue;
            const lacking = api.SANDBOX[name];
            if (lacking === undefined) {
                blockers[name] = true;
                continue;
            }
            uses[name] = true;
            if (_has(lacking, member) || (member.endsWith("Changed") && _has(lacking, member.slice(0, -7))))
                blockers[name + "." + member] = true;
        }
    }
}

// What the plugin's surfaces reach: the files they name, and every QML file of their own
// directories and of the ones they import. A type or a singleton of a directory is there
// for all of it by its bare name, which is not something the scan picks out.
function _reachable(found, entries) {
    const reached = {};
    const seen = {};
    const queue = entries.slice();
    while (queue.length > 0) {
        const file = queue.pop();
        if (reached[file] || !found[file])
            continue;
        reached[file] = true;
        const here = _dirname(file);
        const dirs = [here];
        for (const token of found[file]) {
            const space = token.indexOf(" ");
            const kind = token.substring(0, space);
            const text = token.substring(space + 1);
            if (kind === "import" && text.startsWith("\"")) {
                const path = _join(here, text.slice(1, -1));
                if (path.endsWith(".js"))
                    queue.push(path);
                else
                    dirs.push(path);
            } else if (kind === "file") {
                queue.push(_join(here, text));
            }
        }
        for (const dir of dirs) {
            if (seen[dir])
                continue;
            seen[dir] = true;
            for (const other in found) {
                if (other.endsWith(".qml") && _dirname(other) === dir)
                    queue.push(other);
            }
        }
    }
    return Object.keys(reached);
}

// { blockers: [what a worker does not have], uses: [shell singletons the plugin reads] } for
// the plugin whose surfaces are the files in `entries`, relative to its directory.
function analyze(found, entries, api) {
    const blockers = {};
    const uses = {};
    for (const file of _reachable(found, entries))
        _check(found[file], api, blockers, uses);
    return {
        blockers: Object.keys(blockers).sort(),
        uses: Object.keys(uses).sort()
    };
}
