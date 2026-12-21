.pragma library

// Wrappers whose next argument is the program itself.
const PASS_THROUGH = new Set(["env", "nohup", "setsid", "prime-run", "gamemoderun", "mangohud"]);
// env options that take the following argument as their value.
const VALUE_FLAGS = new Set(["-u", "--unset", "-C", "--chdir"]);
const LAUNCHER = new RegExp("^(?:" +
    "(?:ba|da|z|k|c|tc|fi|a)?sh|busybox|" +
    "python|pypy|perl|ruby|node|nodejs|deno|bun|java|javaw|gjs|cjs|lua|luajit|php|tclsh|wish|mono|dotnet|electron|wine|wine64|proton|" +
    "flatpak|flatpak-spawn|snap|appimage-run|appimagelauncherd?|steam|lutris|" +
    "sudo|pkexec|doas|gksu|gksudo|kdesu|kdesudo|run0|distrobox|distrobox-enter|toolbox|podman|docker|" +
    "gtk-launch|gtk4-launch|kioclient[56]?|kde-open[56]?|xdg-open|gio|exo-open|dex|uwsm|uwsm-app|app2unit|systemd-run|" +
    "x-terminal-emulator|xdg-terminal-exec)(?:[0-9][0-9.]*)?(?:-[0-9][0-9.]*)?$", "i");
const SCRIPT_EXT = /\.(?:sh|bash|py|pl|rb|js|jar|exe|bat|appimage)$/i;
const FIELD_CODE = /^%[fFuUdDnNickvm]$/;
const GENERIC_ID_TAIL = new Set(["app", "application", "browser", "client", "desktop", "gui", "launcher", "main", "player", "studio"]);

function basename(path) {
    const s = String(path || "");
    return s.slice(s.lastIndexOf("/") + 1);
}

// The program a desktop entry's command runs, past env and its VAR=value arguments.
function programName(command) {
    const args = Array.from(command || [], String).filter(arg => !FIELD_CODE.test(arg));
    let i = 0;
    while (i < args.length) {
        const wrapper = basename(args[i]);
        if (!PASS_THROUGH.has(wrapper))
            break;
        i++;
        while (i < args.length) {
            const arg = args[i];
            if (wrapper === "env" && (arg.startsWith("-S") || arg.startsWith("--split-string")))
                return "";
            if (wrapper === "env" && VALUE_FLAGS.has(arg))
                i += 2;
            else if (arg.startsWith("-") || (wrapper === "env" && arg.includes("=")))
                i++;
            else
                break;
        }
    }
    const name = basename(args[i]);
    if (!name || name === "." || args[i].includes("://") || LAUNCHER.test(name) || SCRIPT_EXT.test(name))
        return "";
    for (const arg of args.slice(i + 1)) {
        if ((arg && !arg.startsWith("-")) || arg.includes("://") || arg.startsWith("--app-id=") || arg.startsWith("--app="))
            return "";
    }
    return name;
}

// The names a window of the entry may report as its app ID, lowercased.
function entryKeys(entry) {
    const id = String(entry?.id || "");
    const tail = id.split(".").pop().toLowerCase();
    const shortId = GENERIC_ID_TAIL.has(tail) ? "" : tail;
    return [id, shortId, entry?.startupClass, programName(entry?.command)].filter(k => k).map(k => String(k).toLowerCase());
}

// Exact claims take priority over the -bin fallback. An iconless entry still claims its keys.
function entryIcon(appId, entries) {
    const id = String(appId || "").toLowerCase();
    if (!id)
        return "";
    const fallback = id.replace(/-bin$/, "");
    let exactIcon, fallbackIcon;
    for (const entry of Array.from(entries || [])) {
        const keys = entryKeys(entry);
        const icon = entry?.icon || "";
        if (keys.includes(id))
            exactIcon = exactIcon === undefined || exactIcon === icon ? icon : "";
        if (fallback !== id && keys.includes(fallback))
            fallbackIcon = fallbackIcon === undefined || fallbackIcon === icon ? icon : "";
    }
    return exactIcon ?? fallbackIcon ?? "";
}
