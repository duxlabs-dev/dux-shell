.pragma library

const allowedTags = {
    "a": true,
    "b": true,
    "blockquote": true,
    "br": true,
    "code": true,
    "div": true,
    "em": true,
    "h1": true,
    "h2": true,
    "h3": true,
    "h4": true,
    "h5": true,
    "h6": true,
    "i": true,
    "li": true,
    "ol": true,
    "p": true,
    "pre": true,
    "s": true,
    "span": true,
    "strong": true,
    "u": true,
    "ul": true
};

const voidTags = {
    "br": true
};

const tagPattern = /<(\/?)([a-zA-Z][a-zA-Z0-9]*)((?:\s+[^\s"'>\/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'=<>`]+))?)*)\s*\/?>/y;
const attrPattern = /([^\s"'>\/=]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g;

function codePoint(value) {
    return value > 0 && value <= 0x10FFFF ? String.fromCodePoint(value) : "\uFFFD";
}

function decodeEntities(text) {
    return text.replace(/&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos|colon|tab|newline);?/gi, (match, entity) => {
        const lower = entity.toLowerCase();
        if (lower.startsWith("#x"))
            return codePoint(parseInt(lower.slice(2), 16));
        if (lower.startsWith("#"))
            return codePoint(parseInt(lower.slice(1), 10));
        switch (lower) {
        case "amp":
            return "&";
        case "lt":
            return "<";
        case "gt":
            return ">";
        case "quot":
            return "\"";
        case "apos":
            return "'";
        case "colon":
            return ":";
        case "tab":
            return "\t";
        case "newline":
            return "\n";
        }
        return match;
    });
}

function escapeAttribute(text) {
    return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function safeLink(url) {
    if (typeof url !== "string")
        return "";
    const cleaned = url.replace(/[\u0000-\u0020\u007f-\u009f]/g, "");
    if (/^https?:\/\/[^\/\\]/i.test(cleaned) || /^mailto:[^\/\\]/i.test(cleaned))
        return url.trim();
    return "";
}

function isSafeLink(url) {
    return safeLink(url) !== "";
}

function rebuildTag(closing, name, attrs) {
    if (closing)
        return voidTags[name] ? "" : "</" + name + ">";
    if (voidTags[name])
        return "<" + name + "/>";
    if (name !== "a")
        return "<" + name + ">";
    let href = "";
    attrPattern.lastIndex = 0;
    let match;
    while ((match = attrPattern.exec(attrs)) !== null) {
        if (match[1].toLowerCase() !== "href")
            continue;
        href = safeLink(decodeEntities(match[2] ?? match[3] ?? match[4] ?? ""));
        break;
    }
    return href ? "<a href=\"" + escapeAttribute(href) + "\">" : "<a>";
}

function sanitize(html) {
    if (!html)
        return "";
    const source = String(html).replace(/<!--[\s\S]*?(?:-->|$)/g, "").replace(/<(script|style)\b[\s\S]*?(?:<\/\1\s*>|$)/gi, "");
    let out = "";
    let i = 0;
    while (i < source.length) {
        const lt = source.indexOf("<", i);
        if (lt < 0) {
            out += source.slice(i);
            break;
        }
        out += source.slice(i, lt);
        tagPattern.lastIndex = lt;
        const match = tagPattern.exec(source);
        if (!match) {
            out += "&lt;";
            i = lt + 1;
            continue;
        }
        const name = match[2].toLowerCase();
        if (allowedTags[name])
            out += rebuildTag(match[1] === "/", name, match[3]);
        i = lt + match[0].length;
    }
    return out;
}
