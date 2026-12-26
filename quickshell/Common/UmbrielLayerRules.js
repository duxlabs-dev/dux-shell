.pragma library

const TYPE_IN_OVERVIEW_CAPABILITY = "umbriel.type-in-overview";
const OVERVIEW_NAMESPACE = "dms:umbriel-overview-spotlight";
const OVERLAY_LAYER = "overlay";

function supportsTypeInOverview(capabilities) {
    return Array.isArray(capabilities) && capabilities.includes(TYPE_IN_OVERVIEW_CAPABILITY);
}

function overviewNamespace() {
    return OVERVIEW_NAMESPACE;
}

// `umbriel config get layer_rule --json` prints {"override":bool,"value":[...]}; accept a bare array too.
function parseLayerRules(text, exitCode) {
    if (exitCode !== undefined && exitCode !== null && exitCode !== 0)
        return [];
    let parsed;
    try {
        parsed = JSON.parse(String(text ?? ""));
    } catch (e) {
        return [];
    }
    if (Array.isArray(parsed))
        return parsed;
    if (!parsed || typeof parsed !== "object")
        return [];
    return Array.isArray(parsed.value) ? parsed.value : [];
}

function namespaceMatches(selector, namespace) {
    let patterns;
    if (typeof selector === "string") {
        patterns = [selector];
    } else if (Array.isArray(selector)) {
        if (!selector.every(pattern => typeof pattern === "string"))
            return false;
        patterns = selector;
    } else {
        return false;
    }
    const regexes = [];
    for (const pattern of patterns) {
        try {
            regexes.push(new RegExp(pattern));
        } catch (e) {
            return false;
        }
    }
    // Like Umbriel, an empty pattern list or only empty patterns places no constraint.
    if (!patterns.some(pattern => pattern.length > 0))
        return true;
    return regexes.some(regex => regex.test(namespace));
}

function matchesLayerRule(rule, namespace, layer) {
    if (!rule || typeof rule !== "object" || Array.isArray(rule))
        return false;
    const match = rule.match === undefined ? {} : rule.match;
    if (!match || typeof match !== "object" || Array.isArray(match))
        return false;
    for (const key of Object.keys(match)) {
        if (key !== "namespace" && key !== "layer" && key !== "at_startup")
            return false;
    }
    // The effective value depends on whether the session is within its first 60 seconds, so never treat a
    // startup-constrained rule as always active.
    if (Object.prototype.hasOwnProperty.call(match, "at_startup"))
        return false;
    if (Object.prototype.hasOwnProperty.call(match, "layer") && match.layer !== layer)
        return false;
    if (Object.prototype.hasOwnProperty.call(match, "namespace") && !namespaceMatches(match.namespace, namespace))
        return false;
    return true;
}

function effectiveFocusOnTypeInOverview(rules, namespace, layer) {
    const targetNamespace = namespace ?? OVERVIEW_NAMESPACE;
    const targetLayer = layer ?? OVERLAY_LAYER;
    if (!Array.isArray(rules))
        return false;
    let effective = false;
    for (const rule of rules) {
        if (!matchesLayerRule(rule, targetNamespace, targetLayer))
            continue;
        const value = rule.focus_on_type_in_overview;
        if (typeof value === "boolean")
            effective = value;
    }
    return effective;
}

function configEnablesFocusOnTypeInOverview(text, exitCode, capabilities, namespace, layer) {
    if (!supportsTypeInOverview(capabilities))
        return false;
    return effectiveFocusOnTypeInOverview(parseLayerRules(text, exitCode), namespace, layer);
}
