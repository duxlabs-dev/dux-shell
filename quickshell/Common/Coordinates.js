.pragma library

// 0,0 marks an unset location; a real one may sit on the equator or the prime meridian.
function isSet(latitude, longitude) {
    return latitude !== 0 || longitude !== 0;
}

// Parses "lat,lon"; anything unreadable comes back as the unset 0,0.
function parse(text) {
    const parts = String(text ?? "").split(",");
    const latitude = Number(parts[0]);
    const longitude = Number(parts[1]);
    if (parts.length < 2 || parts[0].trim() === "" || parts[1].trim() === "" || !Number.isFinite(latitude) || !Number.isFinite(longitude))
        return {
            "latitude": 0,
            "longitude": 0
        };
    return {
        "latitude": latitude,
        "longitude": longitude
    };
}
