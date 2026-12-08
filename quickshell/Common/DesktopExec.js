.pragma library

// Rewrites a desktop entry Exec line into a sh -c script that reads its URL or file from the
// positional parameters. positions maps a field code letter to the parameter it reads, e.g.
// { u: 1, f: 1 }. The argument never becomes part of the script, so a field code the Exec line
// wraps in quotes cannot turn it into shell syntax. Without a field code "$1" is appended.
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
            if (quote === "'")
                out += "'\"$" + position + "\"'";
            else if (quote === "\"")
                out += "$" + position;
            else
                out += "\"$" + position + "\"";
            continue;
        }
        if (quote === "" && (c === "'" || c === "\""))
            quote = c;
        else if (c === quote)
            quote = "";
        out += c;
    }
    return hasField ? out : out + " \"$1\"";
}
