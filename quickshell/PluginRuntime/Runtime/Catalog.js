.pragma library

// A translation catalog, {context: {term: translation}}, kept as the text it came in and read an
// entry at a time: as objects the whole of it takes many times the room, in every worker.

// Finds each name once.
function _lookup(find) {
    const found = new Map();
    return new Proxy({}, {
        get(target, name) {
            if (typeof name !== "string")
                return undefined;
            if (!found.has(name))
                found.set(name, find(JSON.stringify(name)));
            return found.get(name);
        }
    });
}

// The terms of each context.
function contexts(text) {
    return _lookup(name => {
        const key = `\n  ${name}: `;
        const at = text.indexOf(key);
        return at < 0 ? undefined : JSON.parse(text.slice(at + key.length, text.indexOf("\n  }", at) + 4));
    });
}

// The first translation of each term, whatever its context.
function terms(text) {
    return _lookup(name => {
        const key = `\n    ${name}: `;
        for (let at = text.indexOf(key); at >= 0; at = text.indexOf(key, at + 1)) {
            const start = at + key.length;
            const value = JSON.parse(text.slice(start, text.indexOf("\n", start)).replace(/,$/, ""));
            if (value)
                return value;
        }
        return undefined;
    });
}
