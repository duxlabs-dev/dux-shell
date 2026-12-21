.pragma library
.import "./SessionSpec.js" as SpecModule
.import "../Coordinates.js" as Coordinates
.import "../../DCommon/Common/settings/SpecUtil.js" as Util

function parse(root, jsonObj) {
    var SPEC = SpecModule.SPEC;

    if (!jsonObj)
        return;

    for (var k in SPEC) {
        if (!(k in jsonObj)) {
            root[k] = Util.cloneDef(SPEC[k].def);
        }
    }

    for (var k in jsonObj) {
        if (!SPEC[k])
            continue;
        var raw = jsonObj[k];
        var spec = SPEC[k];
        var coerce = spec.coerce;
        root[k] = coerce ? (coerce(raw) !== undefined ? coerce(raw) : root[k]) : raw;
    }
}

function toJson(root) {
    var SPEC = SpecModule.SPEC;
    var out = {};
    for (var k in SPEC) {
        if (SPEC[k].persist === false)
            continue;
        if (Util.isDefault(root[k], SPEC[k].def))
            continue;
        out[k] = root[k];
    }
    out.configVersion = root.sessionConfigVersion;
    return out;
}

function migrateToVersion(obj, targetVersion, settingsData) {
    if (!obj)
        return null;

    var session = JSON.parse(JSON.stringify(obj));
    var currentVersion = session.configVersion || 0;

    if (currentVersion >= targetVersion) {
        return null;
    }

    if (currentVersion < 2) {
        console.info("SessionData: Migrating session from version", currentVersion, "to version 2");
        console.info("SessionData: Importing weather location and coordinates from settings");

        if (settingsData && typeof settingsData !== "undefined") {
            if (session.weatherLocation === undefined || session.weatherLocation === "New York, NY") {
                var settingsWeatherLocation = settingsData._legacyWeatherLocation;
                if (settingsWeatherLocation) {
                    session.weatherLocation = settingsWeatherLocation;
                    console.info("SessionData: Migrated weatherLocation:", settingsWeatherLocation);
                }
            }

            if (session.weatherCoordinates === undefined || session.weatherCoordinates === "40.7128,-74.0060") {
                var settingsWeatherCoordinates = settingsData._legacyWeatherCoordinates;
                if (settingsWeatherCoordinates) {
                    session.weatherCoordinates = settingsWeatherCoordinates;
                    console.info("SessionData: Migrated weatherCoordinates:", settingsWeatherCoordinates);
                }
            }
        }

        session.configVersion = 2;
    }

    if (currentVersion < 3) {
        console.info("SessionData: Migrating session to version 3");
        session.configVersion = 3;
    }

    if (currentVersion < 4) {
        console.info("SessionData: Migrating session to version 4");
        console.info("SessionData: Dropping keys that match defaults; session.json now stores only changed values");

        Util.stripDefaults(session, SpecModule.SPEC);
        session.configVersion = 4;
    }

    if (currentVersion < 5) {
        console.info("SessionData: Migrating session to version 5");
        console.info("SessionData: Dropping keys that no longer have a consumer");
        delete session.nightModeLocationProvider;
        delete session.settingsSidebarExpandedIds;
        delete session.settingsSidebarCollapsedIds;
        session.configVersion = 5;
    }

    if (currentVersion < 6) {
        session.dockPins = session.dockPins || {
            dock: session.pinnedApps || []
        };
        delete session.pinnedApps;
        delete session.dockLauncherPosition;
        session.configVersion = 6;
    }

    if (currentVersion < 7) {
        console.info("SessionData: Migrating session to version 7");
        console.info("SessionData: Tray keys now use a stable id (or id::instance) instead of id::tooltipTitle");

        function stripTrayKeys(list) {
            if (!list || list.constructor !== Array)
                return list;
            var out = [];
            for (var i = 0; i < list.length; i++) {
                var raw = list[i];
                if (typeof raw !== "string")
                    continue;
                var key = raw.includes("::") ? raw.split("::")[0] : raw;
                var hasDup = false;
                for (var j = 0; j < out.length; j++) {
                    if (out[j] === key) {
                        hasDup = true;
                        break;
                    }
                }
                if (key && !hasDup)
                    out.push(key);
            }
            return out;
        }

        if (session.hiddenTrayIds !== undefined)
            session.hiddenTrayIds = stripTrayKeys(session.hiddenTrayIds);
        if (session.trayItemOrder !== undefined)
            session.trayItemOrder = stripTrayKeys(session.trayItemOrder);
        session.configVersion = 7;
    }

    if (currentVersion < 8) {
        console.info("SessionData: Migrating session to version 8");
        if (session.dockPins === undefined)
            session.dockPins = {};
        session.configVersion = 8;
    }

    if (currentVersion < 9 && targetVersion >= 9) {
        // The theme followed the night mode schedule unless sharing was turned off; a missing key is the default.
        if (session.themeModeShareGammaSettings !== false && !(currentVersion === 0 && hasAny(session, THEME_SCHEDULE_KEYS))) {
            session.themeModeStartHour = session.nightModeStartHour ?? 18;
            session.themeModeStartMinute = session.nightModeStartMinute ?? 0;
            session.themeModeEndHour = session.nightModeEndHour ?? 6;
            session.themeModeEndMinute = session.nightModeEndMinute ?? 0;
        }
        delete session.themeModeShareGammaSettings;
        // A missing key was the New York placeholder, never a real location: it migrates as unset.
        convertLocations(session);
        if (!(currentVersion === 0 && hasAny(session, SEEDED_KEYS)))
            seedLocation(session, false);
        session.configVersion = 9;
    }
    return session;
}

// A versionless Nix session is migrated on every load and may already hold the new form.
function convertLocations(session) {
    if (typeof session.weatherLocation !== "object")
        session.weatherLocation = Coordinates.parse(session.weatherCoordinates, session.weatherLocation);
    if (session.nightModeLocation === undefined)
        session.nightModeLocation = Coordinates.location(session.nightModeLocationName, Number(session.latitude) || 0, Number(session.longitude) || 0);
    delete session.weatherCoordinates;
    delete session.nightModeLocationName;
    delete session.latitude;
    delete session.longitude;
}

function coordinatesNear(aLat, aLon, bLat, bLon) {
    return Math.abs(aLat - bLat) <= 0.01 && Math.abs(aLon - bLon) <= 0.01;
}

var THEME_SCHEDULE_KEYS = ["themeModeStartHour", "themeModeStartMinute", "themeModeEndHour", "themeModeEndMinute"];
var SEEDED_KEYS = ["regionLocation", "regionLocationAuto", "weatherLocationOverride", "nightModeLocationOverride", "themeModeLocationOverride", "themeModeUseIPLocation", "themeModeLocation"];

function hasAny(session, keys) {
    return keys.some(key => session[key] !== undefined);
}

// A versionless session, like one Home Manager writes, migrates on every load; once it holds the new keys, seeding would overwrite them.
function keepsSeededLocation(session) {
    return !!session && !session.configVersion && hasAny(session, SEEDED_KEYS);
}

var SEED_SOURCE_KEYS = ["weatherLocation", "nightModeLocation", "nightModeUseIPLocation", "nightModeAutoMode", "themeModeAutoMode"];

function seedSource(session) {
    var source = {};
    for (var i = 0; i < SEED_SOURCE_KEYS.length; i++) {
        var key = SEED_SOURCE_KEYS[i];
        if (session && session[key] !== undefined)
            source[key] = session[key];
    }
    return source;
}

function sameLocation(a, b) {
    if (a.auto || b.auto)
        return a.auto === b.auto;
    return !!a.location && !!b.location && coordinatesNear(a.location.latitude, a.location.longitude, b.location.latitude, b.location.longitude);
}

function locationOverride(source, region, autoMode) {
    if (!source.auto && !source.location)
        return autoMode === "location";
    return !sameLocation(source, region);
}

// Derives the Region location from the weather keys and the overrides from the night mode ones, which it never changes,
// so it can run again once useAutoLocation is known.
function seedLocation(session, useAutoLocation) {
    var region = {
        auto: useAutoLocation === true,
        location: session.weatherLocation ?? null
    };
    var night = {
        auto: session.nightModeUseIPLocation === true,
        location: session.nightModeLocation ?? null
    };

    session.regionLocationAuto = region.auto;
    session.regionLocation = region.location;
    session.weatherLocationOverride = false;
    session.nightModeLocationOverride = locationOverride(night, region, session.nightModeAutoMode);

    // The automatic theme shared the night mode location until it got its own override.
    session.themeModeLocationOverride = locationOverride(night, region, session.themeModeAutoMode);
    session.themeModeUseIPLocation = night.auto;
    session.themeModeLocation = night.location;
}
