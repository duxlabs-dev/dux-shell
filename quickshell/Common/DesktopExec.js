.pragma library

// Rewrites a desktop entry Exec line into a sh -c script whose field codes read the URL or file from shell
// variables, so it never becomes script text. positions maps a code to its argument, e.g. { u: 1, f: 1 }.
function shellScript(exec, positions) {
    const source = exec || "";
    let out = "";
    let quote = "";
    let hasField = false;
    for (let i = 0; i < source.length; i++) {
        const c = source[i];
        if (c === "\\" && quote !== "'" && i + 1 < source.length) {
            out += c + source[++i];
            continue;
        }
        if (c === "%" && i + 1 < source.length) {
            const code = source[++i];
            if (code === "%") {
                out += "%";
                continue;
            }
            const position = positions[code];
            if (!position)
                continue;
            hasField = true;
            const arg = "${dms_arg" + position + "}";
            if (quote === "'")
                out += "'\"" + arg + "\"'";
            else if (quote === "\"")
                out += arg;
            else
                out += "\"" + arg + "\"";
            continue;
        }
        if (quote === "" && (c === "'" || c === "\""))
            quote = c;
        else if (c === quote)
            quote = "";
        out += c;
    }
    const command = hasField ? out : out + " \"${dms_arg1}\"";
    // Positionals are cleared so a $@ or $1 the Exec line leaves to this shell cannot expand to the argument.
    return "dms_arg1=$1 dms_arg2=$2; set --; " + command;
}
