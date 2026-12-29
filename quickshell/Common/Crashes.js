.pragma library

function baseName(path) {
    return path.slice(path.lastIndexOf("/") + 1);
}

// Nix wraps binaries as .<name>-wrapped, and /proc appends " (deleted)" once an update replaced a running one.
function programName(crash) {
    if (crash.script)
        return crash.script;
    const name = crash.exe ? baseName(crash.exe.replace(/ \(deleted\)$/, "")) : crash.comm;
    return name.replace(/^\.(.+)-wrapped$/, "$1");
}

function canMute(crash) {
    return !crash.interpreter || !!crash.script;
}

// A desktop entry only belongs to the crash when it starts the same binary; a looser match could reopen another app.
function startsProgram(command, program) {
    return !!command?.length && baseName(command[0]).toLowerCase() === program.toLowerCase();
}

// Finds apps whose desktop file is not named after their binary. Entries with positional arguments are skipped:
// they start a script through an interpreter, which says nothing about other crashes of that interpreter.
function entryStarting(entries, program) {
    const matches = entries.filter(entry => startsProgram(entry.command, program) && entry.command.slice(1).every(arg => arg.startsWith("-")));
    return matches.length === 1 ? matches[0] : null;
}

// coredumpctl lists the crashed thread first. Addresses only matter in the full report.
function shortTrace(report, frames) {
    const lines = report.split("\n");
    const start = lines.findIndex(line => line.includes("Stack trace of thread"));
    if (start < 0)
        return "";
    const trace = [];
    for (const line of lines.slice(start + 1)) {
        const frame = line.match(/^\s*(#\d+)\s+0x[0-9a-f]+ (.*)$/);
        if (!frame || trace.length === frames)
            break;
        trace.push(frame[1] + " " + frame[2]);
    }
    return trace.join("\n");
}

// Fills in what debuginfod knows and keeps the module offsets, which maintainers need for the frames it does not.
function addSymbols(report, frames) {
    return report.replace(/^(\s*#\d+\s+)(0x[0-9a-f]+) (.*?)( \([^()]*(?: \(deleted\))? \+ 0x[0-9a-f]+\))$/gm, (line, number, address, name, module) => {
        const frame = frames[address];
        if (!frame)
            return line;
        return number + address + " " + (frame.name || name) + module + (frame.source ? " " + frame.source : "");
    });
}
