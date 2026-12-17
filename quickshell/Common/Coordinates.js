.pragma library
.import "../DCommon/Common/settings/SharedSessionSpec.js" as Shared

// Returns {name, latitude, longitude}, or null when the coordinates are unset or invalid.
function location(name, latitude, longitude) {
    return Shared.coerceLocation({
        "name": name,
        "latitude": latitude,
        "longitude": longitude
    });
}

// Parses "lat,lon" into a location, or null when it is unreadable.
function parse(text, name) {
    const parts = String(text ?? "").split(",");
    if (parts.length < 2 || parts[0].trim() === "" || parts[1].trim() === "")
        return null;
    return location(name, Number(parts[0]), Number(parts[1]));
}
