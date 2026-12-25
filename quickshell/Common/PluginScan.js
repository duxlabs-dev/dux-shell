.pragma library
.import "PluginCommands.js" as PluginCommands

// What a plugin's files say it runs, and which of the user's files it names: the commands in
// its QML, its JavaScript and its scripts, told from the lines that mention them. Nothing of
// the plugin is run. It is what the user is asked about when enabling a plugin, no more: what
// was missed here is asked about when the plugin does it, and what is only mentioned gives a
// plugin nothing.

const HOLE = PluginCommands.HOLE;

// Files that are not part of what the shell loads.
const _ASIDE = ["tests", "test", "docs", "doc", "examples", "example", "demo", "demos", "node_modules", ".git", ".github", "screenshots"];
const _SETUP = /(^|\/)(un)?(install|setup|bootstrap|build|release|deploy|package|lint|test|dev)[^\/]*\.(sh|py|bash)$/;

// Programs that say something of what a plugin wants. The ones any plugin may run don't.
const _TELLING = PluginCommands.hostPrograms().map(name => name.split(" ")[0]).concat(PluginCommands.NETWORKED, Object.keys(PluginCommands.NEEDS)).filter((name, i, all) => all.indexOf(name) === i && ["id", "whoami", "hostname", "df", "ip", "ss", "lsblk", "sensors", "upower", "pgrep", "pidof", "nvidia-smi", "notify-send", "playerctl", "pacman", "slurp"].indexOf(name) === -1);
const _WORDS = _TELLING.map(name => name.replace(/[.]/g, "\\.")).join("|");
const PATTERN = ["(^|[^A-Za-z0-9_.-])(" + _WORDS + ")([^A-Za-z0-9_.-]|$)", "dmsBin", "HOME|XDG_[A-Z]+_(HOME|DIR)|StandardPaths|expanduser|Path\\.home|homeDir|homePath", "[\"'`}/ =]~?/?\\.(config|local|cache|[a-z][a-z0-9_-]+)/|~/", "setText\\(|writeAdapter|mkdir|-l?i?c[\"'], *[A-Za-z_.]+ *[^A-Za-z_. ]|pluginData[?]?\\.[A-Za-z]*([Cc]ommand|[Cc]md|[Aa]ction)|(loadValue|settingKey|savePluginData|loadPluginData|saveValue).*([Cc]ommand|[Cc]md|[Aa]ction)|[vV]ariant[A-Za-z]*[?]?\\.[A-Za-z]*([Cc]ommand|[Cc]md|[Aa]ction)|function (getItems|executeItem)|\\.sh[\"']|[a-zA-Z0-9_.-]+\\.(sh|py|bash)", "[\"'][a-z][a-z][a-z]?[a-z]?\\.[A-Za-z0-9_]+\\.[A-Za-z0-9_.]+[\"']|DMSService\\.dbus|[\"'](system|session)[\"']|QMLTermSession"].join("|");

// The shell waits while it reads them. A plugin that has more than any real one is not read to
// the end, and is asked about what was not seen once it does it.
const MAX_LINE = 1000;
const MAX_TEXT = 600000;
const MAX_SCRIPTS = 300000;

// The command that lists those lines of a directory, "./file:line" each, and every line of its
// scripts: they say in many ways what they write.
function command(dir) {
    const aside = _ASIDE.map(name => "-name " + name).join(" -o ");
    const cut = max => " 2>/dev/null | cut -c1-" + (MAX_LINE + 256) + " | head -c " + max + "; echo; ";
    const find = names => "find . \\( " + aside + " \\) -prune -o -type f \\( " + names.map(name => name + " ").join("-o ") + "\\) -size -1024k -exec grep -IHE -m 1500 -e ";
    return ["sh", "-c", "export LC_ALL=C; cd -- \"$1\" || exit; " + find(["-name '*.qml'", "-name '*.js'", "-name '*.mjs'", "! -name '*.*'"]) + "\"$2\" -- {} +" + cut(MAX_TEXT) + find(["-name '*.sh'", "-name '*.bash'", "-name '*.py'"]) + ". -- {} +" + cut(MAX_SCRIPTS), "plugin-read", dir, PATTERN];
}

function _has(map, name) {
    return Object.prototype.hasOwnProperty.call(map, name);
}

// The same lines, of a file's text.
const _PATTERN_JS = new RegExp(PATTERN);
function linesOf(file, text) {
    const name = file.substring(file.lastIndexOf("/") + 1);
    const script = /\.(sh|bash|py)$/.test(name);
    return (script || /^([^.]*|.*\.(qml|js|mjs))$/.test(name)) && !file.split("/").slice(0, -1).some(part => _ASIDE.indexOf(part) !== -1) ? text.split("\n").filter(line => script ? line !== "" : _PATTERN_JS.test(line)).map(line => line.substring(0, MAX_LINE)) : [];
}

// The output of command() as { file relative to dir: [line] }.
function parse(output) {
    const found = {};
    for (const line of String(output ?? "").split("\n")) {
        const colon = line.indexOf(":");
        if (colon === -1 || !line.startsWith("./"))
            continue;
        const file = line.substring(2, colon);
        (found[file] = found[file] || []).push(line.substring(colon + 1, colon + 1 + MAX_LINE));
    }
    return found;
}

// Words of a shell that start no program, and the ones that start the program after them.
const _KEYWORDS = ["if", "then", "else", "elif", "fi", "do", "done", "while", "until", "!", "{", "}", "time", "exec", "command", "builtin", "eval", "case", "esac", "in"];
const _WRAPPERS = ["env", "timeout", "nice", "ionice", "nohup", "setsid", "stdbuf", "xargs", "flock", "unbuffer", "script"];
const _PROBES = ["command", "which", "type", "hash"];

// The value of a variable in a shell or an environment, where it is known beforehand.
const _VARIABLES = {
    "HOME": "~",
    "XDG_CONFIG_HOME": "~/.config",
    "XDG_DATA_HOME": "~/.local/share",
    "XDG_STATE_HOME": "~/.local/state",
    "XDG_CACHE_HOME": "~/.cache",
    "XDG_PICTURES_DIR": "~/Pictures",
    "XDG_VIDEOS_DIR": "~/Videos",
    "XDG_DOWNLOAD_DIR": "~/Downloads",
    "XDG_DOCUMENTS_DIR": "~/Documents",
    "XDG_MUSIC_DIR": "~/Music"
};
const _STANDARD = {
    "HomeLocation": "~",
    "ConfigLocation": "~/.config",
    "GenericConfigLocation": "~/.config",
    "GenericDataLocation": "~/.local/share",
    "GenericCacheLocation": "~/.cache",
    "PicturesLocation": "~/Pictures",
    "MoviesLocation": "~/Videos",
    "MusicLocation": "~/Music",
    "DocumentsLocation": "~/Documents",
    "DownloadLocation": "~/Downloads",
    "DesktopLocation": "~/Desktop"
};

function _variable(name, known) {
    if (Object.prototype.hasOwnProperty.call(_VARIABLES, name))
        return _VARIABLES[name];
    return Object.prototype.hasOwnProperty.call(known, name) ? known[name] : HOLE;
}

// Every match of a pattern with the "g" flag in a text.
function _all(text, pattern) {
    const out = [];
    for (let match = pattern.exec(text); match; match = pattern.exec(text))
        out.push(match);
    return out;
}

// The end of a bracket that opened at `start`, outside of quotes.
function _closing(text, start, open, close) {
    let depth = 0;
    let quote = "";
    for (let i = start; i < text.length; i++) {
        const char = text[i];
        if (char === "\\") {
            i++;
        } else if (quote) {
            if (char === quote)
                quote = "";
        } else if (char === "'" || char === "\"") {
            quote = char;
        } else if (char === open) {
            depth++;
        } else if (char === close && --depth === 0) {
            return i;
        }
    }
    return text.length;
}

// The simple commands of a piece of shell: [{ words, writes: [path], probe }]. `known` are the
// variables whose value is known. What cannot be told of a word is HOLE.
function commands(text, known) {
    const out = [];
    let words = [];
    let word = null;
    let target = false;
    let writes = [];
    const push = char => word = (word ?? "") + char;
    const endWord = () => {
        if (word === null)
            return;
        if (target)
            writes.push(word);
        else
            words.push(word);
        target = false;
        word = null;
    };
    const endCommand = () => {
        endWord();
        target = false;
        if (words.length > 0 || writes.length > 0)
            out.push({
                words: words,
                writes: writes
            });
        words = [];
        writes = [];
    };
    const expand = i => {
        // At a "$": what it stands for, and where it ends.
        const rest = text.substring(i + 1);
        if (rest.startsWith("((")) {
            push(HOLE);
            return _closing(text, i + 1, "(", ")");
        }
        if (rest.startsWith("(")) {
            const end = _closing(text, i + 1, "(", ")");
            out.push(...commands(text.substring(i + 2, end), known));
            push(HOLE);
            return end;
        }
        const braced = /^\{([A-Za-z_][A-Za-z0-9_]*)(?::?[-=]([^{}]*(?:\{[^{}]*\}[^{}]*)*))?\}/.exec(rest);
        if (braced) {
            const value = _variable(braced[1], known);
            push(value === HOLE && braced[2] ? _plain(braced[2], known) : value);
            return i + braced[0].length;
        }
        if (rest.startsWith("{")) {
            push(HOLE);
            return _closing(text, i + 1, "{", "}");
        }
        const name = /^([A-Za-z_][A-Za-z0-9_]*|[0-9@*#?$!-])/.exec(rest);
        if (!name) {
            push("$");
            return i;
        }
        push(_variable(name[1], known));
        return i + name[1].length;
    };
    for (let i = 0; i < text.length; i++) {
        const char = text[i];
        if (char === "\\") {
            if (text[i + 1] === "n")
                endCommand();
            else if (text[i + 1] !== undefined && text[i + 1] !== "\n")
                push(text[i + 1]);
            i++;
        } else if (char === "'") {
            const end = text.indexOf("'", i + 1);
            push(text.substring(i + 1, end === -1 ? text.length : end));
            i = end === -1 ? text.length : end;
        } else if (char === "\"") {
            push("");
            for (i++; i < text.length && text[i] !== "\""; i++) {
                if (text[i] === "\\" && i + 1 < text.length)
                    push(text[++i]);
                else if (text[i] === "$")
                    i = expand(i);
                else if (text[i] === "`")
                    push(HOLE);
                else
                    push(text[i]);
            }
        } else if (char === "$") {
            i = expand(i);
        } else if (char === "#" && word === null) {
            const end = text.indexOf("\n", i);
            i = end === -1 ? text.length : end - 1;
        } else if (";|&()`\n".indexOf(char) !== -1) {
            // "2>&1" and "&>" are no ends of a command.
            if (char === "&" && (text[i - 1] === ">" || text[i + 1] === ">")) {
                if (text[i - 1] === ">") {
                    // What it goes to, "1" or "-", is no word of the command.
                    target = false;
                    if (/[0-9-]/.test(text[i + 1] ?? ""))
                        i++;
                }
                continue;
            }
            endCommand();
        } else if (char === ">" || char === "<") {
            if (/^[0-9]$/.test(word ?? ""))
                word = null;
            endWord();
            target = false;
            if (text[i + 1] === char)
                i++;
            if (char === ">")
                target = true;
        } else if (char === " " || char === "\t") {
            endWord();
        } else {
            push(char);
        }
    }
    endCommand();
    return out;
}

function _plain(text, known) {
    const words = commands(text, known)[0]?.words ?? [];
    return words.length === 1 ? words[0] : HOLE;
}

// The command a line of a shell comes to once the words before it are gone: what sets a
// variable, what a shell itself does with it, and programs that only run another.
function unwrapped(words) {
    let list = words.slice();
    for (let round = 0; round < 8 && list.length > 0; round++) {
        const first = list[0].substring(list[0].lastIndexOf("/") + 1);
        if (/^[A-Za-z_][A-Za-z0-9_]*\+?=/.test(list[0])) {
            list = list.slice(1);
        } else if (_PROBES.indexOf(first) !== -1 && (first !== "command" || /^-[vV]$/.test(list[1] ?? ""))) {
            return [];
        } else if (_KEYWORDS.indexOf(first) !== -1) {
            list = list.slice(1);
        } else if (_WRAPPERS.indexOf(first) !== -1) {
            list = list.slice(1);
            while (list.length > 0 && (/^-/.test(list[0]) || /^[A-Za-z_][A-Za-z0-9_]*=/.test(list[0]) || /^[0-9.]+[smhd]?$/.test(list[0]) || (first === "timeout" && list[0] === HOLE) || (first === "flock" && list[0].indexOf("/") !== -1)))
                list = list.slice(/^-[a-zA-Z]$/.test(list[0]) && /^(nice|ionice|timeout|stdbuf)$/.test(first) && /^[0-9A-Z]+$/.test(list[1] ?? "") ? 2 : 1);
        } else {
            break;
        }
    }
    return list;
}

// The values an expression of QML, JavaScript or Python has in it, on one line: every text,
// with what is added to it, and every list. A value is a text, where what is not known is
// HOLE, or { list: [value] }. Calls that only turn a path into another form of it are that
// path. `known` are names whose value is known.
function values(line, known, python) {
    const out = [];
    let i = 0;
    const space = () => {
        while (i < line.length && /\s/.test(line[i]))
            i++;
    };
    const quoted = quote => {
        let text = "";
        for (i++; i < line.length && line[i] !== quote; i++) {
            if (line[i] === "\\" && i + 1 < line.length) {
                i++;
                text += line[i] === "n" ? "\n" : line[i] === "t" ? "\t" : line[i];
            } else if (quote === "`" && line[i] === "$" && line[i + 1] === "{") {
                const end = _closing(line, i + 1, "{", "}");
                text += _named(line.substring(i + 2, end), known);
                i = end;
            } else {
                text += line[i];
            }
        }
        i++;
        return text;
    };
    const list = close => {
        const items = [];
        i++;
        while (i < line.length) {
            space();
            if (line[i] === close) {
                i++;
                return {
                    items: items,
                    closed: true
                };
            }
            if (line[i] === ",") {
                i++;
                continue;
            }
            const before = i;
            if (line.startsWith("...", i)) {
                i += 3;
                expression();
                items.push({
                    spread: true
                });
                continue;
            }
            items.push(expression());
            if (i === before)
                i++;
        }
        return {
            items: items,
            closed: false
        };
    };
    const term = () => {
        space();
        const char = line[i];
        if (char === undefined)
            return HOLE;
        if (python && /^[frbu]+["']/i.test(line.substring(i))) {
            const formatted = /^[^"']*f/i.test(line.substring(i));
            while (line[i] !== "\"" && line[i] !== "'")
                i++;
            const text = quoted(line[i]);
            return formatted ? text.replace(/\{([^{}]*)\}/g, (whole, name) => _named(name, known)) : text;
        }
        if (char === "\"" || char === "'" || char === "`")
            return quoted(char);
        if (char === "[") {
            const found = list("]");
            const value = {
                list: found.items,
                open: !found.closed
            };
            out.push(value);
            return after(value);
        }
        if (char === "(") {
            const found = list(")");
            return after(found.items.length === 1 ? found.items[0] : HOLE);
        }
        if (char === "{") {
            list("}");
            return HOLE;
        }
        const name = /^[A-Za-z_$][A-Za-z0-9_$]*(?:\??\.[A-Za-z_$][A-Za-z0-9_$]*)*/.exec(line.substring(i));
        if (name) {
            i += name[0].length;
            return after(null, name[0].replace(/\?/g, ""));
        }
        const number = /^[0-9.]+/.exec(line.substring(i));
        if (number) {
            i += number[0].length;
            return number[0];
        }
        if (char === "!" || char === "-") {
            i++;
            term();
        }
        return HOLE;
    };
    // What follows a value or a name: calls, members and indexes.
    function after(value, name) {
        let current = value ?? _named(name, known);
        for (; ; ) {
            const char = line[i];
            if (char === "(") {
                const items = list(")").items;
                const looksUp = /(^|\.)env$|getenv$|environ\.get$|standardLocations$|writableLocation$/.test(name ?? "");
                for (const item of looksUp ? items.slice(1) : items)
                    note(item);
                const called = (name ?? "").split(".").pop();
                if (/^(strip|expandTilde|toLocalFile|toFileUrl|expanduser|String|str|Path|abspath|realpath|resolve|trim|toString|urlToPath|localPath|expandHome|expandPath)$/.test(called) && typeof items[0] === "string")
                    current = items[0];
                else if (called === "join" && /path\.join$/.test(name) && items.every(item => typeof item === "string"))
                    current = items.join("/");
                else if (/(^|\.)env$|getenv$|environ\.get$/.test(name ?? "") && typeof items[0] === "string")
                    current = _variable(items[0], {});
                else if (/standardLocations$|writableLocation$/.test(name ?? ""))
                    current = typeof items[0] === "string" ? items[0] : HOLE;
                else if (/Path\.home$/.test(name ?? ""))
                    current = "~";
                else if (!(value !== null && value !== undefined && /^$/.test(called)))
                    current = HOLE;
                name = "";
            } else if (char === "[") {
                const items = list("]").items;
                current = /environ$/.test(name ?? "") && typeof items[0] === "string" ? _variable(items[0], {}) : typeof current === "string" && /^~/.test(current) ? current : HOLE;
                name = "";
            } else if (char === "." || (char === "?" && line[i + 1] === ".")) {
                const member = /^\??\.([A-Za-z_$][A-Za-z0-9_$]*)/.exec(line.substring(i));
                if (!member)
                    return current;
                i += member[0].length;
                // "a".replace(...) is still about that path.
                if (typeof current === "string" && /^(toString|replace|trim|toLocalFile|slice)$/.test(member[1]) && line[i] === "(") {
                    list(")");
                    continue;
                }
                current = HOLE;
                name = member[1];
            } else {
                return current;
            }
        }
    }
    function note(value) {
        if (value === "~" || typeof value === "string" && value.replace(new RegExp(HOLE, "g"), "").length > 1)
            out.push(value);
    }
    const sum = () => {
        let value = term();
        for (; ; ) {
            space();
            if (line[i] === "+" && line[i + 1] !== "+" && line[i + 1] !== "=") {
                i++;
                const next = term();
                value = (typeof value === "string" ? value : HOLE) + (typeof next === "string" ? next : HOLE);
            } else if (python && line[i] === "/" && line[i + 1] !== "/") {
                i++;
                const next = term();
                value = (typeof value === "string" ? value : HOLE) + "/" + (typeof next === "string" ? next : HOLE);
            } else {
                return value;
            }
        }
    };
    function expression() {
        let value = sum();
        for (; ; ) {
            space();
            const or = /^(\|\||\?\?|&&|or\b|and\b|[<>=!]=+|[<>]|\?(?!\.)|:(?!:)|if\b|else\b)/.exec(line.substring(i));
            if (!or)
                break;
            note(value);
            i += or[0].length;
            const next = sum();
            // `a || b` is a where that is known. What a condition picks is any of the two.
            if (/^(\|\||or)$/.test(or[0]) ? value === HOLE || value === "" : or[0] === "??" ? value === HOLE : true)
                value = next;
        }
        note(value);
        return value;
    }
    while (i < line.length) {
        const before = i;
        if (line.startsWith("//", i) && !python)
            break;
        if (line[i] === "#" && python)
            break;
        expression();
        if (i === before)
            i++;
    }
    return out;
}

function _named(name, known) {
    const path = name.trim();
    const last = path.substring(path.lastIndexOf(".") + 1);
    if (/^StandardPaths\./.test(path) && Object.prototype.hasOwnProperty.call(_STANDARD, last))
        return _STANDARD[last];
    if (/(^|\.)Paths\.home$/.test(path))
        return "~";
    if (/(^|\.)Paths\.pictures$/.test(path))
        return "~/Pictures";
    if (/(^|\.)Paths\.xdgCache$/.test(path))
        return "~/.cache";
    if (/(^|\.)Proc\.dmsBin$/.test(path))
        return "dms";
    return /^[A-Za-z_$][A-Za-z0-9_$.]*$/.test(path) && Object.prototype.hasOwnProperty.call(known, last) ? known[last] : HOLE;
}

const _NAMED_QML = /(?:property\s+(?:string|var|url)\s+|(?:const|let|var)\s+|^\s*)([A-Za-z_$][A-Za-z0-9_$]*)\s*[:=](?!=)\s*(.+)$/;
const _NAMED_SHELL = /^\s*(?:export\s+|local\s+|readonly\s+|declare\s+(?:-\w+\s+)?)?([A-Za-z_][A-Za-z0-9_]*)=(.+)$/;

// What a text of the user's reads: no command, whatever it mentions.
const _TALK = /I18n\.|qsTr|console\.|\blog\.|print\(|\b(?:text|title|description|label|placeholder\w*|tooltip\w*|message|details|subtitle|hint|note|help|usage)\s*[:=]|show(?:Error|Info|Warning|Toast)|Error\(|echo\s+["']/;
const _RUNS = /command|\bcmd|exec|\brun|\bsh\b|bash|popen|system\(|spawn|Process|argv/i;
// A shell that is given what something with this name holds.
const _GIVEN = /["']-l?i?c["'],\s*(?:\w+\.)*(\w*)\s*[\],)+]/;
const _COMMANDLIKE = /([Cc]ommand|[Cc]md|[Aa]ction|^on[A-Z]\w*)$/;

// If a plugin runs what the user writes, by one of its lines: a value of its settings, what
// is typed into the launcher, or a script the settings ask for.
function _runsTheUsers(line, everything) {
    if (/placeholder\w*\s*:\s*["'](\/path\/to|~)\/[^"']*\.sh["']/.test(line))
        return true;
    const name = _GIVEN.exec(line)?.[1] ?? "";
    if (!_COMMANDLIKE.test(name))
        return false;
    return new RegExp("pluginData\\??\\." + name + "\\b|(loadValue|settingKey|savePluginData|loadPluginData|saveValue)\\b.*[\"']" + name + "[\"']|[vV]ariant\\w*\\??\\." + name + "\\b").test(everything) || (name === "command" && /function (getItems|executeItem)\b/.test(everything));
}

function _kind(file) {
    return /\.(qml|js|mjs)$/.test(file) ? "qml" : /\.py$/.test(file) ? "python" : "shell";
}

// What the lines of a plugin's files name:
//  runs: [{ args, open }]   command lines, as PluginCommands.wants() takes them
//  paths: { path: writes }  files of the user's, and if something is written there
//  addresses: [text]        what its scripts and its commands connect to
//  asks                     whether the user writes commands the plugin runs
function read(files) {
    const runs = [];
    const paths = {};
    const all = Object.keys(files);
    const everything = [].concat(...all.map(file => files[file])).join("\n");
    const used = all.filter(file => !_SETUP.test(file) && (_kind(file) === "qml" || file.indexOf(".") === -1 || everything.indexOf(file.substring(file.lastIndexOf("/") + 1)) !== -1));
    const services = {};
    const addresses = [];
    let asks = false;

    for (const file of used) {
        const kind = _kind(file);
        const known = {};
        const names = {};
        const written = {};
        const noted = [];
        const lines = files[file];
        // What a script that goes to the network itself names as an address is one it goes to.
        if (kind === "python" && lines.some(line => /^\s*(import|from)\s+(requests|urllib|http\.client|aiohttp|httpx|websockets?)\b/.test(line)))
            addresses.push("https://", ...[].concat(...lines.filter(line => !/^\s*#/.test(line)).map(line => line.match(/(https?|wss?):\/\/[^\s"'`<>)]*/g) ?? [])));
        // What is among the user's documents is there to be opened, or was put there.
        const saves = lines.some(line => /save|download|record|export|mkdir|writeAdapter|setText/i.test(line));
        const writesFile = lines.some(line => /setText\(|writeAdapter/.test(line));

        const path = (text, writes, name) => {
            const at = _path(text);
            if (!at)
                return;
            noted.push({
                path: at,
                writes: writes,
                name: name ?? ""
            });
        };
        const run = (words, writes) => {
            for (const target of writes ?? [])
                path(target, true);
            const list = unwrapped(words);
            if (list.length === 0)
                return;
            const program = list[0].substring(list[0].lastIndexOf("/") + 1);
            if (PluginCommands.NETWORKED.indexOf(program) !== -1)
                addresses.push(...list.filter(word => /^(https?|wss?):\/\//.test(word)));
            const changes = /^(rm|mv|cp|mkdir|touch|tee|ln|install|rmdir|truncate|chmod|rsync|dd|sqlite3|unzip|tar)$/.test(program) || (program === "sed" && list.some(word => /^-[a-z]*i/.test(word)));
            list.slice(1).forEach((word, i) => path(word.replace(/^--?[a-z-]+=/, ""), changes && !(program === "cp" && i < list.length - 2)));
            if (/^(ba|z|da|k)?sh$/.test(program)) {
                const at = list.findIndex(word => /^-[a-z]*c$/.test(word));
                if (at !== -1 && list[at + 1])
                    shell(list[at + 1]);
                return;
            }
            runs.push({
                args: list,
                open: false
            });
        };
        function shell(text) {
            // A variable of its own, which what comes after it has.
            for (const match of _all(text, /(?:^|[;&|\n]\s*)([A-Za-z_][A-Za-z0-9_]*)=("[^"]*"|[^\s;&|"']+)/g)) {
                const value = _plain(match[2], known);
                if (_path(value) && !_has(known, match[1]))
                    known[match[1]] = value;
            }
            for (const command of commands(text, known))
                run(command.words, command.writes);
        }
        const list = (value, talks) => {
            const args = [];
            let open = value.open === true;
            for (const item of value.list) {
                if (item?.spread || (item && item.list)) {
                    open = true;
                    break;
                }
                args.push(typeof item === "string" ? item : HOLE);
            }
            const words = unwrapped(args);
            const program = (words[0] ?? "").substring((words[0] ?? "").lastIndexOf("/") + 1);
            // A list of names is no command of the first: ["kitty", "foot", "alacritty"].
            if (!_RUNS.test(talks) && !/^-|^\u0001/.test(words[1] ?? "") || (words.length > 1 && words.every(word => PluginCommands.isOutside(word))))
                return;
            if (/^(ba|z|da|k)?sh$/.test(program)) {
                run(words);
                return;
            }
            if (words.length > 0)
                runs.push({
                    args: words,
                    open: open
                });
        };

        for (const line of lines) {
            if (/^\s*(\/\/|\*|\/\*)/.test(line) && kind === "qml" || /^\s*#/.test(line) && kind !== "qml")
                continue;
            // A terminal is there to run what one likes in it.
            asks = asks || (kind === "qml" && (/\bQMLTermSession\s*\{/.test(line) || _runsTheUsers(line, everything)));
            if (kind === "shell") {
                const set = _NAMED_SHELL.exec(line);
                if (set) {
                    const value = _plain(set[2], known);
                    known[set[1]] = value.substring(0, MAX_LINE);
                    if (_path(value)) {
                        names[set[1]] = _path(value);
                        path(value, false, set[1]);
                    }
                }
                const changing = line.search(/\b(rm|mv|cp|mkdir|touch|tee|ln|install|truncate|sqlite3|sed -i)\b/);
                for (const use of _all(line, /(>\s*"?)?\$\{?(\w+)/g)) {
                    if (_has(names, use[2]) && (use[1] || (changing !== -1 && use.index > changing)))
                        written[use[2]] = true;
                }
                // What is said to the user is in quotes, and is one word of an `echo`.
                shell(line);
                continue;
            }
            const set = _NAMED_QML.exec(line);
            const found = values(line, known, kind === "python");
            if (set) {
                const given = values(set[2], known, kind === "python").filter(value => typeof value === "string");
                const value = given.length > 0 ? given[given.length - 1] : _named(set[2].replace(/[;,]\s*$/, ""), known);
                if (value !== HOLE && value.length < MAX_LINE && !(set[1] in known) && /^[~\/.]|^[A-Za-z][\w.-]*$/.test(value))
                    known[set[1]] = value;
                if (_path(value) && set[1] !== "path")
                    names[set[1]] = _path(value);
            }
            const writes = /setText|writeAdapter|writeFile|open\([^)]*["'][wax]b?["']|write_text|write_bytes|mkdir|makedirs|json\.dump\(|unlink|rename|replace\(|sqlite3\.connect|shutil\./.test(line);
            if (writes || (writesFile && /\bpath\s*:/.test(line)) || /["'`\s](>|>>|tee|rm|mv|cp|mkdir|touch|ln)\s/.test(line)) {
                for (const word of line.match(/\w+/g) ?? []) {
                    if (_has(names, word))
                        written[word] = true;
                }
            }
            for (const value of found) {
                if (typeof value !== "string") {
                    list(value, line);
                    for (const item of value.list) {
                        if (typeof item === "string" && !_TALK.test(line))
                            path(item, writes);
                    }
                    continue;
                }
                if (!_TALK.test(line))
                    path(value, writes || (writesFile && /\bpath\s*:/.test(line)), set?.[1]);
                // A piece of shell: with what only a shell reads in it, or on a line that runs something.
                const pieces = /[|;&<>]|\$\(|\$\{?[A-Z0-9@"]/.test(value);
                if (value.indexOf(" ") !== -1 && !_TALK.test(line) && (pieces || _RUNS.test(line)))
                    shell(value);
            }
        }
        if (kind === "qml" && lines.some(line => /DMSService\.dbus/.test(line)))
            _services(lines, services);
        for (const entry of noted)
            paths[entry.path] = paths[entry.path] === true || entry.writes || written[entry.name] === true || (saves && /^~\/[^.]/.test(entry.path));
    }
    return {
        runs: runs,
        paths: paths,
        services: services,
        addresses: addresses,
        asks: asks
    };
}

// What every service has, and the bus itself.
const _OF_THE_BUS = /^org\.(freedesktop\.DBus|gtk\.(Actions|Menus|Application))(\.|$)/;

// The D-Bus services a file names that makes calls, added to `services`: { name: bus }. An
// interface and an error have names like a service's, which most begin with.
function _services(lines, services) {
    const names = [];
    // The constants that are a name, and the bus they are used with.
    const constants = {};
    const buses = {};
    let system = false;
    let session = false;
    for (const line of lines) {
        if (/^\s*(\/\/|\*|\/\*)/.test(line))
            continue;
        system = system || /["']system["']/.test(line);
        session = session || /["']session["']/.test(line);
        const called = /\bdbus\w*\(\s*["'](system|session)["']\s*,\s*["']([A-Za-z0-9_.]+)["']/.exec(line);
        if (called && !_OF_THE_BUS.test(called[2]))
            services[called[2]] = called[1];
        const kept = /\b(\w+)\s*[:=]\s*["']([a-z]{2,4}(?:\.[A-Za-z0-9_]+){2,})["']/.exec(line);
        if (kept)
            constants[kept[1]] = kept[2];
        const used = /\bdbus\w*\(\s*["'](system|session)["']\s*,\s*(?:\w+\.)*(\w+)\s*[,)]/.exec(line);
        if (used)
            buses[used[2]] = used[1];
        if (/interface|iface/i.test(line) && !called)
            continue;
        for (const match of line.match(/["'][a-z]{2,4}(\.[A-Za-z0-9_]+){2,}["']/g) ?? [])
            names.push(match.slice(1, -1));
    }
    for (const constant in buses) {
        if (_has(constants, constant) && !_OF_THE_BUS.test(constants[constant]))
            services[constants[constant]] = buses[constant];
    }
    for (const name of names.slice(0, 100)) {
        if (_has(services, name) || _OF_THE_BUS.test(name) || names.some(other => name.startsWith(other + ".")))
            continue;
        services[name] = system && !session ? "system" : "session";
    }
}

// The user's file or folder a text names, as "~/...", as far as it is known, or "".
function _path(text) {
    if (typeof text !== "string" || text.length > MAX_LINE)
        return "";
    let path = text.replace(/^file:\/\//, "");
    if (/^\/home\/[^\/]+\//.test(path))
        path = "~" + path.substring(path.indexOf("/", 6));
    // Something of the home directory's, whatever it was put together with.
    if (path[0] === HOLE && /^.\/\.(config|local|cache|[a-z][a-z0-9_-]+)\//.test(path))
        path = "~" + path.substring(1);
    if (!path.startsWith("~/") || /[\n<>|*?"'`$(){}]/.test(path.split(HOLE)[0]))
        return "";
    const known = path.split(HOLE)[0].replace(/[,:].*$/, "");
    // The name that goes on with something unknown is not known itself.
    const whole = path.indexOf(HOLE) === -1 || known.length < path.indexOf(HOLE) ? known : known.substring(0, known.lastIndexOf("/"));
    const clean = whole.replace(/[\/.,;:)]+$/, "").replace(/\/{2,}/g, "/");
    return clean === "~" || clean.split("/").some(part => part === ".." || part === ".") ? "" : clean;
}
