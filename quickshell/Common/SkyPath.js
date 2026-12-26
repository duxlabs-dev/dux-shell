.pragma library

function sample(altitudeAt, start, end, steps) {
    const samples = [];
    for (let i = 0; i <= steps; i++) {
        const time = start + (end - start) * i / steps;
        samples.push([time, altitudeAt(time)]);
    }
    return samples;
}

function riseSet(samples, horizon) {
    const result = {
        "rise": null,
        "set": null
    };
    for (let i = 1; i < samples.length; i++) {
        const before = samples[i - 1][1] - horizon;
        const after = samples[i][1] - horizon;
        if (before > 0 === after > 0)
            continue;
        const key = after > 0 ? "rise" : "set";
        if (result[key] !== null)
            continue;
        result[key] = samples[i - 1][0] + (samples[i][0] - samples[i - 1][0]) * before / (before - after);
    }
    return result;
}

function zoneLocation(table, zone) {
    const row = table.split("\n").find(line => !line.startsWith("#") && line.split("\t")[2] === zone);
    const match = row?.split("\t")[1].match(/^([+-]\d{4}(?:\d{2})?)([+-]\d{5}(?:\d{2})?)$/);
    if (!match)
        return null;
    return {
        "latitude": degrees(match[1], 2),
        "longitude": degrees(match[2], 3)
    };
}

function degrees(text, width) {
    const value = Number(text.slice(1, width + 1)) + Number(text.slice(width + 1, width + 3)) / 60 + Number(text.slice(width + 3)) / 3600;
    return text[0] === "-" ? -value : value;
}
