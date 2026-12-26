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
    return parts.length === 2 ? fromText(parts[0], parts[1], name) : null;
}

// Number("") is 0, so blank text has to be rejected separately.
function fromText(latitude, longitude, name) {
    if (latitude.trim() === "" || longitude.trim() === "")
        return null;
    return location(name, Number(latitude), Number(longitude));
}
