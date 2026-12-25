.pragma library

// Plugin settings declared as a list in plugin.json and drawn by the shell.
// Same field names as dash.options: key, type, text, description, def, choices, min, max, step, unit.

const TYPES = ["toggle", "string", "choice", "number", "color", "file", "folder"];
const KEY = /^[a-zA-Z][a-zA-Z0-9_]{0,63}$/;
// Keys the shell keeps in the same store: its own, and what the user decided about the plugin
// (PluginService.reservedSettings), which a row drawn for the plugin must not be a switch for.
const RESERVED = ["enabled", "variants", "runInShell", "grantedPermissions", "grantedTo", "askedAccess", "ownWorker", "accessVersion"];
const COLOR = /^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$/;

function _list(value) {
    if (!value || typeof value !== "object" || typeof value.length !== "number")
        return [];
    const out = [];
    for (let i = 0; i < value.length; i++)
        out.push(value[i]);
    return out;
}

function _text(value) {
    return typeof value === "string" ? value : "";
}

function _spec(raw) {
    if (!raw || typeof raw !== "object" || typeof raw.key !== "string" || !KEY.test(raw.key))
        return null;
    if (RESERVED.indexOf(raw.key) !== -1 || TYPES.indexOf(raw.type) === -1)
        return null;
    const spec = {
        key: raw.key,
        type: raw.type,
        text: _text(raw.text) || raw.key,
        description: _text(raw.description),
        showWhen: null
    };
    if (raw.showWhen && typeof raw.showWhen === "object" && typeof raw.showWhen.key === "string")
        spec.showWhen = {
            key: raw.showWhen.key,
            equals: raw.showWhen.equals
        };
    switch (raw.type) {
    case "toggle":
        spec.def = raw.def === true;
        break;
    case "choice":
        spec.choices = _list(raw.choices).filter(c => c && typeof c.value === "string").map(c => ({
                    value: c.value,
                    text: _text(c.text) || c.value
                }));
        if (spec.choices.length === 0)
            return null;
        spec.def = spec.choices.some(c => c.value === raw.def) ? raw.def : spec.choices[0].value;
        break;
    case "number":
        spec.min = Number.isFinite(raw.min) ? raw.min : 0;
        spec.max = Math.max(spec.min, Number.isFinite(raw.max) ? raw.max : 100);
        spec.step = Number.isFinite(raw.step) && raw.step > 0 ? raw.step : 1;
        spec.unit = _text(raw.unit);
        spec.def = Number.isFinite(raw.def) ? Math.max(spec.min, Math.min(spec.max, raw.def)) : spec.min;
        break;
    case "color":
        spec.def = typeof raw.def === "string" && COLOR.test(raw.def) ? raw.def : "";
        break;
    default:
        spec.def = _text(raw.def);
        spec.placeholder = _text(raw.placeholder);
    }
    return spec;
}

// The rows a manifest declares, without the ones the shell cannot draw. A key is used once.
function parse(raw) {
    const seen = {};
    const specs = [];
    for (const entry of _list(raw)) {
        const spec = _spec(entry);
        if (!spec || seen[spec.key])
            continue;
        seen[spec.key] = true;
        specs.push(spec);
    }
    return specs;
}

// A stored value as the row's type, or the default when it is missing or does not fit.
function value(spec, stored) {
    switch (spec.type) {
    case "toggle":
        return typeof stored === "boolean" ? stored : spec.def;
    case "choice":
        return spec.choices.some(c => c.value === stored) ? stored : spec.def;
    case "number":
        return Number.isFinite(stored) ? Math.max(spec.min, Math.min(spec.max, stored)) : spec.def;
    case "color":
        return typeof stored === "string" && COLOR.test(stored) ? stored : spec.def;
    }
    return typeof stored === "string" ? stored : spec.def;
}

// Every declared key with a value, on top of whatever else the plugin stored.
function resolve(specs, stored) {
    const out = {};
    const source = stored && typeof stored === "object" ? stored : {};
    for (const key in source)
        out[key] = source[key];
    for (const spec of specs)
        out[spec.key] = value(spec, source[spec.key]);
    return out;
}

function visible(spec, values) {
    if (!spec.showWhen)
        return true;
    return values[spec.showWhen.key] === spec.showWhen.equals;
}

function keys(specs) {
    return specs.map(spec => spec.key);
}
