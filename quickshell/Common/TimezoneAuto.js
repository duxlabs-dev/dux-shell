.pragma library

// The zone to apply, or "" to leave things alone. A zone that was already tried is not
// asked again, otherwise cancelling the polkit prompt would bring it straight back.
function pick(zone, current, lastTried) {
    if (!zone || zone === current || zone === lastTried)
        return "";
    return zone;
}
