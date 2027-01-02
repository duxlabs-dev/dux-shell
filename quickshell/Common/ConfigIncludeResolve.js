function shQuote(value) {
    return "'" + String(value ?? "").replace(/'/g, "'\\''") + "'";
}

function dirname(path) {
    const idx = String(path ?? "").lastIndexOf("/");
    return idx > 0 ? path.substring(0, idx) : ".";
}

function sectionHeaderFor(includeLine) {
    const line = String(includeLine ?? "").trim();
    if (line.startsWith("require"))
        return "-- DMS Include Configs";
    if (line.startsWith("source") || line.startsWith("[global]"))
        return "# DMS Include Configs";
    return "// DMS Include Configs";
}

function managedIncludePatternFor(includeLine) {
    const line = String(includeLine ?? "").trim();
    if (line.startsWith("require"))
        return "require.*dms[.]";
    if (line.startsWith("source"))
        return "source.*dms/";
    return "include.*dms/";
}

function commentTokenFor(includeLine) {
    return sectionHeaderFor(includeLine).split(" ")[0];
}

const commentPattern = "^[[:space:]]*(//|#|--)";

// ok is 0 inside a TOML table other than the allowed ones, so lines elsewhere are left alone.
function tablePrefixFor(toml, tables) {
    if (!toml)
        return "FNR == 1 { ok = 1 } ";
    const names = (tables || ["global", "rule"])
        .map(name => name.split(".").map(part => `["']?${part}["']?`).join("[[:space:]]*[.][[:space:]]*"))
        .join("|");
    return `FNR == 1 { ok = 1 } toml && /^[[:space:]]*[[]/ { ok = ($0 ~ /^[[:space:]]*[[][[:space:]]*(${names})[[:space:]]*[]]/) } `;
}

function awkVars(token, pattern, toml) {
    return `-v c=${shQuote(token)} -v cm=${shQuote(commentPattern)} -v re=${shQuote(pattern)} -v toml=${toml ? 1 : 0}`;
}

// Writes through cat so a dotfiles symlink stays a link, and keeps a missing final newline missing;
// the group fails when no line changed. For Umbriel, validate the candidate when the original
// config was valid (or missing) so a malformed rewrite never replaces a working config.
function rewriteCommand(file, awkArgs, program, inputs, toml, tables, verifyToml) {
    const verify = verifyToml
        ? ` && { if command -v umbriel >/dev/null 2>&1; then if [ "\${DMS_CREATED_CONFIG:-0}" = 1 ] || [ ! -e ${file} ] || umbriel config validate -c ${file} >/dev/null 2>&1; then if ! umbriel config validate -c "$t" >/dev/null 2>&1; then rm -f "$t"; if [ "\${DMS_CREATED_CONFIG:-0}" = 1 ]; then rm -f ${file}; fi; exit 1; fi; fi; fi; }`
        : "";
    // Relative includes resolve against the file's directory, so a candidate that must
    // validate against the config has to live beside it.
    const tmpArg = verifyToml ? `"$(dirname -- ${file})/.dms-rewrite.XXXXXX"` : "";
    return `{ t=$(mktemp ${tmpArg}) && awk ${awkArgs} ${shQuote(tablePrefixFor(toml, tables) + program)} ${inputs} > "$t"${verify} && if [ -n "$(tail -c 1 ${file})" ]; then printf '%s' "$(cat "$t")" > ${file}; else cat "$t" > ${file}; fi; s=$?; rm -f "$t"; [ "$s" -eq 0 ]; }`;
}

function disableCommand(file, token, pattern, toml, tables, verifyToml) {
    const program = "ok && $0 !~ cm && $0 ~ re { $0 = c \" \" $0; n++ } { print } END { exit (n == 0) }";
    return rewriteCommand(file, awkVars(token, pattern, toml), program, file, toml, tables, verifyToml);
}

// Only the last commented copy comes back, so an older note of the same line stays a comment.
function enableCommand(file, token, pattern, toml, tables, verifyToml) {
    const program = "NR == FNR { r = substr($0, length(c) + 2); if (ok && index($0, c \" \") == 1 && r !~ cm && r ~ re) last = FNR; next } FNR == last { $0 = substr($0, length(c) + 2); n++ } { print } END { exit (n == 0) }";
    return rewriteCommand(file, awkVars(token, pattern, toml), program, file + " " + file, toml, tables, verifyToml);
}

// Mango cannot comment out one element of a one-line array, so arrays holding one are split a line per element first.
// An element with a comma in it would split wrong, so that array stays as it is.
function splitArrayCommand(file, pattern, tables, key, verifyToml) {
    const escapedKey = String(key || "source").replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    const keyPattern = key === "files"
        ? `((include[[:space:]]*[.][[:space:]]*)?(optional[[:space:]]*[.][[:space:]]*)?)?${escapedKey}`
        : escapedKey;
    const program = String.raw`function scan_close(s, from,    i, ch, q, esc) {
    q = ""; esc = 0
    for (i = from; i <= length(s); i++) {
        ch = substr(s, i, 1)
        if (q != "") {
            if (q == "\"" && ch == "\\" && !esc) { esc = 1; continue }
            if (ch == q && !esc) q = ""
            esc = 0
            continue
        }
        if (ch == "\"" || ch == "'") { q = ch; continue }
        if (ch == "#") return 0
        if (ch == "]") return i
    }
    return 0
}
ok && $0 !~ cm && $0 ~ re && match($0, /^[[:space:]]*${keyPattern}[[:space:]]*=[[:space:]]*\[/) {
    openPos = index($0, "[")
    closePos = scan_close($0, openPos + 1)
    if (closePos > 0) {
        body = substr($0, openPos + 1, closePos - openPos - 1)
        if (body ~ /^[[:space:]]*((("[^",]*"|'[^',]*')[[:space:]]*,[[:space:]]*)*("[^",]*"|'[^',]*')[[:space:]]*,?)?[[:space:]]*$/) {
            head = substr($0, 1, openPos)
            ind = head
            sub(/[^[:space:]].*/, "", ind)
            print head
            k = split(body, parts, ",")
            for (i = 1; i <= k; i++) {
                e = parts[i]
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", e)
                if (e != "") print ind "    " e ","
            }
            print ind "]" substr($0, closePos + 1)
            n++
            next
        }
    }
}
{ print }
END { exit (n == 0) }`;
    return rewriteCommand(file, awkVars("#", pattern, true), program, file, true, tables, verifyToml);
}

function activeLinesCommand(file) {
    return `grep -v '^[[:space:]]*\\(//\\|#\\|--\\)' ${file} 2>/dev/null`;
}

// Only core reads TOML the way Mango does, vars and nested sources included.
function tomlIncludedCommand(fragment, dmsBin) {
    return `${shQuote(dmsBin || "dms")} config resolve-include mangowc ${shQuote(fragment)} 2>/dev/null | grep -Fq '"included":true'`;
}

// Exit code of a repair that found no main config file and left it uncreated.
const missingConfigExit = 4;

function isMissingConfigExit(exitCode) {
    return exitCode === missingConfigExit;
}

function buildRepairScript(options) {
    const configFile = options.configFile;
    const backupFile = options.backupFile;
    const fragments = options.fragmentFiles || (options.fragmentFile ? [options.fragmentFile] : []);
    const includes = options.includes || [
        {
            grepPattern: options.grepPattern,
            includeLine: options.includeLine
        }
    ];

    const commands = [];
    if (options.requireConfig)
        commands.push(`[ -e ${shQuote(configFile)} ] || exit ${missingConfigExit}`);
    if (backupFile)
        commands.push(`cp ${shQuote(configFile)} ${shQuote(backupFile)} 2>/dev/null || true`);

    const dirs = {};
    for (const fragment of fragments)
        dirs[dirname(fragment)] = true;
    for (const dir in dirs)
        commands.push(`mkdir -p ${shQuote(dir)}`);
    if (fragments.length > 0)
        commands.push("touch " + fragments.map(shQuote).join(" "));
    if (includes.some(include => include.resolveCompositor)) {
        const file = shQuote(configFile);
        commands.push(`mkdir -p ${shQuote(dirname(configFile))}`);
        commands.push(`DMS_CREATED_CONFIG=0; if [ ! -e ${file} ]; then : > ${file}; DMS_CREATED_CONFIG=1; fi`);
    }

    for (const include of includes) {
        if (include.resolveCompositor) {
            const resolved = `${shQuote(options.dmsBin || "dms")} config resolve-include ${shQuote(include.resolveCompositor)} ${shQuote(include.resolveFragment)} 2>/dev/null | grep -Fq '"included":true'`;
            const file = shQuote(configFile);
            const enable = enableCommand(file, include.commentToken || "#", include.linePattern, true, include.tables, true);
            const add = umbrielAddIncludeCommand(file, include.fragmentPath);
            commands.push(`if ! { ${resolved}; }; then if ${enable}; then :; else ${add}; fi; fi`);
            continue;
        }
        if (!(include.grepPattern || include.tomlFragment) || !include.includeLine)
            continue;
        const sectionHeader = options.sectionHeader || sectionHeaderFor(include.includeLine);
        const file = shQuote(configFile);
        const active = activeLinesCommand(file);
        const included = include.tomlFragment ? tomlIncludedCommand(include.tomlFragment, options.dmsBin) : `${active} | grep -q ${shQuote(include.grepPattern)}`;
        const enable = include.linePattern ? `if ${enableCommand(file, commentTokenFor(include.includeLine), include.linePattern, include.tomlFragment)}; then :; el` : "";
        const managed = include.tomlFragment ? `grep -Fq 'dms/' ${file} 2>/dev/null` : `${active} | grep -q ${shQuote(managedIncludePatternFor(include.includeLine))}`;
        // The append must start on its own line, or a TOML [global] fuses with the last statement.
        commands.push(`if ! { ${included}; }; then ${enable}if grep -Fqx ${shQuote(sectionHeader)} ${file} 2>/dev/null || ${managed}; then { [ -z "$(tail -c 1 ${file})" ] || printf '\\n'; printf '%s\\n' ${shQuote(include.includeLine)}; } >> ${file}; elif [ -s ${file} ]; then printf '\\n%s\\n%s\\n' ${shQuote(sectionHeader)} ${shQuote(include.includeLine)} >> ${file}; else printf '%s\\n%s\\n' ${shQuote(sectionHeader)} ${shQuote(include.includeLine)} >> ${file}; fi; fi`);
    }

    return commands.join("; ");
}

const compositorDirs = {
    niri: "niri",
    hyprland: "hypr",
    mango: "mango",
    umbriel: "umbriel"
};

const configNames = {
    niri: "config.kdl",
    hyprland: "hyprland.lua",
    mango: "config.conf",
    umbriel: "config.toml"
};

const fragmentExtensions = {
    niri: "kdl",
    hyprland: "lua",
    mango: "conf",
    umbriel: "toml"
};

// linePattern is the awk regex for a line that holds only the include, used to comment it out and back in;
// a line with another statement on it is left alone, since commenting it would drop that statement too.
const kdlInclude = name => ({
            grepPattern: `include.*"dms/${name}.kdl"`,
            includeLine: `include "dms/${name}.kdl"`,
            linePattern: `^[[:space:]]*include[[:space:]][^"]*"([^"]*/)?dms/${name}[.]kdl"[^;"{]*$`
        });

const luaInclude = name => ({
            grepPattern: `dms.${name}`,
            includeLine: `require("dms.${name}")`,
            linePattern: `^[[:space:]]*require[[:space:]]*[(]?[[:space:]]*["']dms[.]${name}["'][[:space:]]*[)]?[[:space:]]*;?[[:space:]]*(--.*)?$`
        });

const confInclude = (name, grepPattern, includeLine) => ({
            grepPattern: grepPattern ?? `source.*dms/${name}.conf`,
            includeLine: includeLine ?? `source=./dms/${name}.conf`,
            linePattern: `^[[:space:]]*source[[:space:]]*=[^#]*dms/${name}[.]conf([[:space:]]+#.*)?[[:space:]]*$`
        });

// Each include brings its own [global], so tables appended after it cannot capture it.
// The pattern also takes one element of a multi-line source array, as the shipped config.toml has.
const tomlInclude = fragment => ({
            tomlFragment: fragment,
            includeLine: `[global]\nsource = "./dms/${fragment}"`,
            elementPattern: `["']([^"']*/)?dms/${fragment.replace(".", "[.]")}["']`,
            linePattern: `^[[:space:]]*(source[[:space:]]*=[[:space:]]*)?["']([^"']*/)?dms/${fragment.replace(".", "[.]")}["'][[:space:]]*,?[[:space:]]*(#.*)?$`
        });

// Umbriel arrays live in [include.optional], so the main config keeps precedence and a missing fragment is harmless.
const umbrielFileKey = "((include[[:space:]]*[.][[:space:]]*)?(optional[[:space:]]*[.][[:space:]]*)?)?";
const umbrielInclude = name => {
            const escaped = name.replace(/[.]/g, "[.]");
            return {
                resolveCompositor: "umbriel",
                resolveFragment: name + ".toml",
                fragmentPath: `dms/${name}.toml`,
                commentToken: "#",
                elementPattern: `["']([^"']*/)?dms/${escaped}[.]toml["']`,
                linePattern: `^[[:space:]]*(["']([^"']*/)?dms/${escaped}[.]toml["'][[:space:]]*,?|${umbrielFileKey}files[[:space:]]*=[[:space:]]*[[][[:space:]]*["']([^"']*/)?dms/${escaped}[.]toml["'][[:space:]]*,?[[:space:]]*[]])[[:space:]]*(#.*)?$`,
                tables: ["include", "include.optional"],
                tomlArrayKey: "files"
            };
        };

function umbrielAddIncludeCommand(file, fragmentPath) {
    const element = `"${fragmentPath}"`;
    const program = String.raw`function trim(s) {
    sub(/^[[:space:]]+/, "", s)
    sub(/[[:space:]]+$/, "", s)
    return s
}
function norm_ident(s) {
    gsub(/[[:space:]]+/, "", s)
    gsub(/["']/, "", s)
    return s
}
function is_header(s) {
    return s ~ /^[[:space:]]*\[\[[^]]+\]\][[:space:]]*(#.*)?$/ || s ~ /^[[:space:]]*\[[^]]+\][[:space:]]*(#.*)?$/
}
function header_name(s,    h) {
    h = s
    sub(/^[[:space:]]*\[+/, "", h)
    sub(/\].*$/, "", h)
    return norm_ident(h)
}
function add_comma(s,    i, ch, q, esc, hash, p) {
    q = ""; esc = 0; hash = 0
    for (i = 1; i <= length(s); i++) {
        ch = substr(s, i, 1)
        if (q != "") {
            if (q == "\"" && ch == "\\" && !esc) { esc = 1; continue }
            if (ch == q && !esc) q = ""
            esc = 0
            continue
        }
        if (ch == "\"" || ch == "'") { q = ch; continue }
        if (ch == "#") { hash = i; break }
    }
    p = hash ? hash - 1 : length(s)
    while (p > 0 && substr(s, p, 1) ~ /[[:space:]]/) p--
    if (p == 0) return s
    if (substr(s, p, 1) == ",") return s
    return substr(s, 1, p) "," substr(s, p + 1)
}
function scan_close(s, from,    i, ch, q, esc) {
    q = ""; esc = 0
    for (i = from; i <= length(s); i++) {
        ch = substr(s, i, 1)
        if (q != "") {
            if (q == "\"" && ch == "\\" && !esc) { esc = 1; continue }
            if (ch == q && !esc) q = ""
            esc = 0
            continue
        }
        if (ch == "\"" || ch == "'") { q = ch; continue }
        if (ch == "#") return 0
        if (ch == "]") return i
    }
    return 0
}
{ lines[++n] = $0 }
END {
    target = "include.optional"
    start = 0
    fstart = 0
    ambiguous = 0
    cur = ""
    for (i = 1; i <= n; i++) {
        line = lines[i]
        if (is_header(line)) {
            if (line ~ /^[[:space:]]*\[\[/)
                cur = "#other"
            else {
                cur = header_name(line)
                if (cur == target && start == 0)
                    start = i
            }
            continue
        }
        if (cur == "" || cur == "include.optional" || cur == "include") {
            eq = index(line, "=")
            if (eq > 0) {
                key = norm_ident(substr(line, 1, eq - 1))
                val = substr(line, eq + 1)
                if (cur == "" && (key == "include" || key == "include.optional")) {
                    ambiguous = 1
                } else if (cur == "" && key == "include.files") {
                    continue
                } else if ((cur == "include.optional" && key == "files") || (cur == "include" && key == "optional.files") || (cur == "" && key == "include.optional.files")) {
                    if (val ~ /^[[:space:]]*\[/) {
                        if (fstart > 0 && fstart != i)
                            ambiguous = 1
                        else
                            fstart = i
                    } else {
                        ambiguous = 1
                    }
                } else if (cur == "include" && (key == "optional" || key ~ /^optional[.]/)) {
                    ambiguous = 1
                }
            }
        }
    }
    m = 0
    if (ambiguous) {
        exit 2
    }
    if (start == 0 && fstart == 0) {
        for (i = 1; i <= n; i++)
            out[++m] = lines[i]
        if (n > 0 && lines[n] != "")
            out[++m] = ""
        out[++m] = "# DMS Include Configs"
        out[++m] = "[include.optional]"
        out[++m] = "files = [" elem "]"
    } else if (fstart == 0) {
        for (i = 1; i <= n; i++) {
            out[++m] = lines[i]
            if (i == start)
                out[++m] = "files = [" elem "]"
        }
    } else {
        limit = n + 1
        for (i = fstart + 1; i <= n; i++) {
            if (is_header(lines[i])) {
                limit = i
                break
            }
        }
        fline = lines[fstart]
        openPos = index(fline, "[")
        closePos = scan_close(fline, openPos + 1)
        single = closePos > 0
        closeLine = 0
        multiClosePos = 0
        if (!single) {
            for (i = fstart + 1; i < limit; i++) {
                p = scan_close(lines[i], 1)
                if (p > 0) {
                    closeLine = i
                    multiClosePos = p
                    break
                }
            }
            if (closeLine == 0)
                exit 2
        }
        for (i = 1; i <= n; i++) {
            if (i == fstart) {
                if (single) {
                    inner = substr(fline, openPos + 1, closePos - openPos - 1)
                    inner = trim(inner)
                    if (inner == "") {
                        out[++m] = substr(fline, 1, openPos) elem substr(fline, closePos)
                    } else {
                        prefix = substr(fline, 1, closePos - 1)
                        sub(/[[:space:]]+$/, "", prefix)
                        if (substr(prefix, length(prefix), 1) == ",")
                            out[++m] = prefix " " elem substr(fline, closePos)
                        else
                            out[++m] = prefix ", " elem substr(fline, closePos)
                    }
                } else {
                    out[++m] = fline
                }
                continue
            }
            if (closeLine && i == closeLine) {
                cl = lines[i]
                before = substr(cl, 1, multiClosePos - 1)
                after = substr(cl, multiClosePos)
                if (before ~ /[^[:space:]]/) {
                    for (k = m; k >= 1; k--) {
                        last = out[k]
                        if (last ~ /^[[:space:]]*(#.*)?$/)
                            continue
                        if (last ~ /^[[:space:]]*((include[[:space:]]*[.][[:space:]]*)?(optional[[:space:]]*[.][[:space:]]*)?)?files[[:space:]]*=[[:space:]]*[[]/)
                            break
                        out[k] = add_comma(last)
                        break
                    }
                    btrim = before
                    sub(/[[:space:]]+$/, "", btrim)
                    btrim = add_comma(btrim)
                    ind = before
                    match(ind, /^[[:space:]]*/)
                    ind = substr(ind, RSTART, RLENGTH)
                    if (ind == "") {
                        match(fline, /^[[:space:]]*/)
                        ind = substr(fline, RSTART, RLENGTH) "    "
                    }
                    base = fline
                    match(base, /^[[:space:]]*/)
                    base = substr(base, RSTART, RLENGTH)
                    out[++m] = btrim
                    out[++m] = ind elem ","
                    out[++m] = base after
                } else {
                    for (k = m; k >= 1; k--) {
                        last = out[k]
                        if (last ~ /^[[:space:]]*(#.*)?$/)
                            continue
                        if (last ~ /^[[:space:]]*((include[[:space:]]*[.][[:space:]]*)?(optional[[:space:]]*[.][[:space:]]*)?)?files[[:space:]]*=[[:space:]]*[[]/)
                            break
                        ind = last
                        match(ind, /^[[:space:]]*/)
                        ind = substr(ind, RSTART, RLENGTH)
                        out[k] = add_comma(last)
                        break
                    }
                    if (ind == "") {
                        ind = fline
                        match(ind, /^[[:space:]]*/)
                        ind = substr(ind, RSTART, RLENGTH) "    "
                    }
                    out[++m] = ind elem ","
                    out[++m] = cl
                }
                continue
            }
            out[++m] = lines[i]
        }
    }
    for (i = 1; i <= m; i++)
        print out[i]
}`;
    const awkArgs = `-v elem=${shQuote(element)}`;
    return rewriteCommand(file, awkArgs, program, file, false, null, true);
}

const includeTable = {
    outputs: {
        niri: [kdlInclude("outputs")],
        hyprland: [luaInclude("outputs")],
        mango: [confInclude("outputs")]
    },
    layout: {
        niri: [kdlInclude("layout")],
        hyprland: [luaInclude("layout")],
        mango: [confInclude("layout")],
        umbriel: [umbrielInclude("layout")]
    },
    input: {
        niri: [kdlInclude("input")],
        hyprland: [luaInclude("input")],
        mango: [confInclude("input")]
    },
    windowrules: {
        niri: [kdlInclude("windowrules")],
        hyprland: [luaInclude("windowrules")],
        mango: [confInclude("windowrules", "dms/windowrules.conf")],
        umbriel: [umbrielInclude("windowrules")]
    },
    cursor: {
        niri: [kdlInclude("cursor")],
        hyprland: [luaInclude("cursor")],
        mango: [confInclude("cursor")],
        umbriel: [umbrielInclude("cursor")]
    },
    colors: {
        niri: [kdlInclude("colors")],
        hyprland: [luaInclude("colors")],
        mango: [confInclude("colors")],
        umbriel: [umbrielInclude("colors")]
    },
    animations: {
        niri: [kdlInclude("animations")],
        hyprland: [luaInclude("animations")],
        mango: [confInclude("animations")],
        umbriel: [umbrielInclude("animations")]
    },
    environment: {
        niri: [kdlInclude("environment")],
        hyprland: [luaInclude("environment")],
        mango: [confInclude("environment")]
    },
    binds: {
        niri: [kdlInclude("binds")],
        hyprland: [luaInclude("binds"), luaInclude("binds-user")],
        mango: [confInclude("binds", undefined, "source = ./dms/binds.conf")]
    }
};

const fragmentNameTable = {
    binds: {
        hyprland: ["binds", "binds-user"]
    }
};

function includeSpec(kind, compositor, configName) {
    const includes = includeTable[kind]?.[compositor];
    if (!includes)
        return null;
    const extension = fragmentExtensions[compositor];
    const fragmentNames = (fragmentNameTable[kind]?.[compositor] ?? [kind]).map(name => `${name}.${extension}`);
    const name = configName || configNames[compositor];
    return {
        configName: name,
        fragmentNames: fragmentNames,
        includes: compositor === "mango" && name.endsWith(".toml") ? fragmentNames.map(tomlInclude) : includes
    };
}

function includePaths(kind, compositor, configDir, configName) {
    const spec = includeSpec(kind, compositor, configName);
    if (!spec)
        return null;
    const dir = configDir + "/" + compositorDirs[compositor];
    return {
        configFile: dir + "/" + spec.configName,
        fragmentFiles: spec.fragmentNames.map(name => dir + "/dms/" + name),
        includes: spec.includes
    };
}

function repairScriptFor(kind, compositor, configDir, backupFile, configName, dmsBin) {
    const paths = includePaths(kind, compositor, configDir, configName);
    if (!paths)
        return "";
    return buildRepairScript({
        configFile: paths.configFile,
        backupFile: backupFile,
        fragmentFiles: paths.fragmentFiles,
        includes: paths.includes,
        dmsBin: dmsBin,
        // Creating the main config would shadow a system-wide one (/etc/niri, /etc/mango) and drop its binds.
        requireConfig: kind === "environment"
    });
}

function disableScriptFor(kind, compositor, configDir, backupFile, configName) {
    const paths = includePaths(kind, compositor, configDir, configName);
    if (!paths)
        return "";
    const file = shQuote(paths.configFile);
    const pattern = paths.includes.map(include => "(" + include.linePattern + ")").join("|");
    const elements = paths.includes.filter(include => include.elementPattern).map(include => "(" + include.elementPattern + ")").join("|");
    const tables = paths.includes[0].tables;
    const key = paths.includes[0].tomlArrayKey || "source";
    const verifyToml = paths.includes.some(include => include.resolveCompositor);
    const split = elements ? splitArrayCommand(file, elements, tables, key, verifyToml) + "; " : "";
    const token = paths.includes[0].commentToken || commentTokenFor(paths.includes[0].includeLine);
    const disable = split + disableCommand(file, token, pattern, elements !== "", tables, verifyToml);
    if (!backupFile)
        return disable;
    return `cp ${file} ${shQuote(backupFile)} 2>/dev/null || true; ${disable}`;
}

// Exits 0 when the config still holds an include Stop managing commented out.
function optedOutScriptFor(kind, compositor, configDir, configName) {
    const paths = includePaths(kind, compositor, configDir, configName);
    if (!paths)
        return "false";
    const pattern = paths.includes.map(include => "(" + include.linePattern + ")").join("|");
    const tables = paths.includes[0].tables;
    const toml = paths.includes.some(include => include.tomlFragment || include.resolveCompositor);
    const token = paths.includes[0].commentToken || commentTokenFor(paths.includes[0].includeLine);
    const program = tablePrefixFor(toml, tables) + "{ r = substr($0, length(c) + 2) } ok && index($0, c \" \") == 1 && r !~ cm && r ~ re { found = 1 } END { exit !found }";
    return `awk ${awkVars(token, pattern, toml)} ${shQuote(program)} ${shQuote(paths.configFile)}`;
}

function resolveIncludeArgs(kind, compositor) {
    const spec = includeSpec(kind, compositor);
    if (!spec)
        return null;
    return [compositor === "mango" ? "mangowc" : compositor, spec.fragmentNames[0]];
}
