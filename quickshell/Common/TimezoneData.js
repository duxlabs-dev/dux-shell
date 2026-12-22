.pragma library

// IANA time zones sourced from zone1970.tab + UTC.
function normalizeEntry(entry) {
    if (typeof entry === "string")
        return { "timeZone": entry.trim(), "label": "" };
    return {
        "timeZone": (entry?.timeZone ?? "").trim(),
        "label": (entry?.label ?? "").trim()
    };
}

function pad2(value) {
    return value < 10 ? "0" + value : "" + value;
}

function parseOffsetMinutes(zStr) {
    if (!zStr)
        return null;
    const m = String(zStr).trim().match(/^([+-])(\d{2})(\d{2})$/);
    if (!m)
        return null;
    const mins = parseInt(m[2], 10) * 60 + parseInt(m[3], 10);
    if (mins === 0)
        return 0;
    return m[1] === "-" ? -mins : mins;
}

function parseZoneOutput(output) {
    const result = {};
    if (!output)
        return result;
    const lines = String(output).split("\n");
    for (let i = 0; i < lines.length; i++) {
        const sep = lines[i].indexOf("\t");
        if (sep <= 0)
            continue;
        const tz = lines[i].slice(0, sep);
        const rest = lines[i].slice(sep + 1).trim();
        const m = rest.match(/^([+-]\d{4})(?:\s+(.+))?$/);
        if (!m)
            continue;
        const offsetMins = parseOffsetMinutes(m[1]);
        if (offsetMins === null)
            continue;
        result[tz] = {
            "offsetMins": offsetMins,
            "abbr": (m[2] || "").trim()
        };
    }
    return result;
}

function resolveZoneInfo(timeZone, zoneInfoMap) {
    const tz = (timeZone || "").trim();
    if (!tz)
        return null;
    if (tz === "UTC")
        return { "offsetMins": 0, "abbr": "UTC" };
    const info = zoneInfoMap ? zoneInfoMap[tz] : undefined;
    if (!info || info.offsetMins === undefined)
        return null;
    return info;
}

function secondaryLabel(timeZone, customLabel, abbr) {
    const custom = (customLabel || "").trim();
    if (custom)
        return custom;
    const shortAbbr = (abbr || "").trim();
    if (shortAbbr)
        return shortAbbr;
    return (timeZone || "").trim();
}

function collectNonUtcZones(secondaryTimeZone, tooltipTimezones) {
    const zones = [];
    const secondary = (secondaryTimeZone || "").trim();
    if (secondary && secondary !== "UTC")
        zones.push(secondary);
    if (Array.isArray(tooltipTimezones)) {
        for (let i = 0; i < tooltipTimezones.length; i++) {
            const { timeZone } = normalizeEntry(tooltipTimezones[i]);
            if (timeZone && timeZone !== "UTC" && zones.indexOf(timeZone) === -1)
                zones.push(timeZone);
        }
    }
    return zones;
}

function timePartsAtOffset(date, offsetMins) {
    if (!date)
        return null;
    const ms = date.getTime();
    if (isNaN(ms))
        return null;
    // Shift epoch by target offset and read UTC fields to avoid local DST transitions.
    const shifted = new Date(ms + (offsetMins || 0) * 60000);
    return {
        "hours": shifted.getUTCHours(),
        "minutes": shifted.getUTCMinutes(),
        "seconds": shifted.getUTCSeconds()
    };
}

function formatTimeAtOffset(date, offsetMins, options) {
    const parts = timePartsAtOffset(date, offsetMins);
    if (!parts)
        return "";
    const opts = options || {};
    const use24 = !!opts.use24HourClock;
    const showSeconds = !!opts.showSeconds;
    const pad12 = !!opts.padHours12Hour;
    const showAmPm = opts.showAmPm !== false;
    const hourVal = use24 ? parts.hours : (parts.hours % 12 || 12);
    const hourStr = use24 || pad12 ? pad2(hourVal) : String(hourVal);
    let out = hourStr + ":" + pad2(parts.minutes);
    if (showSeconds)
        out += ":" + pad2(parts.seconds);
    if (!use24 && showAmPm) {
        const meridiem = parts.hours >= 12 ? (opts.pmText || "PM") : (opts.amText || "AM");
        out += " " + meridiem.toUpperCase();
    }
    return out;
}

function stackedTimeAtOffset(date, offsetMins, options) {
    const parts = timePartsAtOffset(date, offsetMins);
    if (!parts)
        return [];
    const opts = options || {};
    const use24 = !!opts.use24HourClock;
    const lines = [pad2(use24 ? parts.hours : (parts.hours % 12 || 12)), pad2(parts.minutes)];
    if (opts.showSeconds)
        lines.push(pad2(parts.seconds));
    if (!use24 && opts.showAmPm !== false)
        lines.push(parts.hours >= 12 ? (opts.pmText || "PM") : (opts.amText || "AM"));
    return lines;
}

const TIMEZONES = [{"id":"UTC","label":"UTC"},{"id":"Africa/Abidjan","label":"Abidjan (Africa/Abidjan)"},{"id":"America/Adak","label":"Adak (America/Adak)"},{"id":"Australia/Adelaide","label":"Adelaide (Australia/Adelaide)"},{"id":"Africa/Algiers","label":"Algiers (Africa/Algiers)"},{"id":"Asia/Almaty","label":"Almaty (Asia/Almaty)"},{"id":"Asia/Amman","label":"Amman (Asia/Amman)"},{"id":"Asia/Anadyr","label":"Anadyr (Asia/Anadyr)"},{"id":"America/Anchorage","label":"Anchorage (America/Anchorage)"},{"id":"Europe/Andorra","label":"Andorra (Europe/Andorra)"},{"id":"Pacific/Apia","label":"Apia (Pacific/Apia)"},{"id":"Asia/Aqtau","label":"Aqtau (Asia/Aqtau)"},{"id":"Asia/Aqtobe","label":"Aqtobe (Asia/Aqtobe)"},{"id":"America/Araguaina","label":"Araguaina (America/Araguaina)"},{"id":"Asia/Ashgabat","label":"Ashgabat (Asia/Ashgabat)"},{"id":"Europe/Astrakhan","label":"Astrakhan (Europe/Astrakhan)"},{"id":"America/Asuncion","label":"Asuncion (America/Asuncion)"},{"id":"Europe/Athens","label":"Athens (Europe/Athens)"},{"id":"Asia/Atyrau","label":"Atyrau (Asia/Atyrau)"},{"id":"Pacific/Auckland","label":"Auckland (Pacific/Auckland)"},{"id":"Atlantic/Azores","label":"Azores (Atlantic/Azores)"},{"id":"Asia/Baghdad","label":"Baghdad (Asia/Baghdad)"},{"id":"America/Bahia","label":"Bahia (America/Bahia)"},{"id":"America/Bahia_Banderas","label":"Bahia Banderas (America/Bahia_Banderas)"},{"id":"Asia/Baku","label":"Baku (Asia/Baku)"},{"id":"Asia/Bangkok","label":"Bangkok (Asia/Bangkok)"},{"id":"America/Barbados","label":"Barbados (America/Barbados)"},{"id":"Asia/Barnaul","label":"Barnaul (Asia/Barnaul)"},{"id":"Asia/Beirut","label":"Beirut (Asia/Beirut)"},{"id":"America/Belem","label":"Belem (America/Belem)"},{"id":"Europe/Belgrade","label":"Belgrade (Europe/Belgrade)"},{"id":"America/Belize","label":"Belize (America/Belize)"},{"id":"Europe/Berlin","label":"Berlin (Europe/Berlin)"},{"id":"Atlantic/Bermuda","label":"Bermuda (Atlantic/Bermuda)"},{"id":"America/North_Dakota/Beulah","label":"Beulah (America/North_Dakota/Beulah)"},{"id":"Asia/Bishkek","label":"Bishkek (Asia/Bishkek)"},{"id":"Africa/Bissau","label":"Bissau (Africa/Bissau)"},{"id":"America/Boa_Vista","label":"Boa Vista (America/Boa_Vista)"},{"id":"America/Bogota","label":"Bogota (America/Bogota)"},{"id":"America/Boise","label":"Boise (America/Boise)"},{"id":"Pacific/Bougainville","label":"Bougainville (Pacific/Bougainville)"},{"id":"Australia/Brisbane","label":"Brisbane (Australia/Brisbane)"},{"id":"Australia/Broken_Hill","label":"Broken Hill (Australia/Broken_Hill)"},{"id":"Europe/Brussels","label":"Brussels (Europe/Brussels)"},{"id":"Europe/Bucharest","label":"Bucharest (Europe/Bucharest)"},{"id":"Europe/Budapest","label":"Budapest (Europe/Budapest)"},{"id":"America/Argentina/Buenos_Aires","label":"Buenos Aires (America/Argentina/Buenos_Aires)"},{"id":"Africa/Cairo","label":"Cairo (Africa/Cairo)"},{"id":"America/Cambridge_Bay","label":"Cambridge Bay (America/Cambridge_Bay)"},{"id":"America/Campo_Grande","label":"Campo Grande (America/Campo_Grande)"},{"id":"Atlantic/Canary","label":"Canary (Atlantic/Canary)"},{"id":"America/Cancun","label":"Cancun (America/Cancun)"},{"id":"Atlantic/Cape_Verde","label":"Cape Verde (Atlantic/Cape_Verde)"},{"id":"America/Caracas","label":"Caracas (America/Caracas)"},{"id":"Africa/Casablanca","label":"Casablanca (Africa/Casablanca)"},{"id":"Antarctica/Casey","label":"Casey (Antarctica/Casey)"},{"id":"America/Argentina/Catamarca","label":"Catamarca (America/Argentina/Catamarca)"},{"id":"America/Cayenne","label":"Cayenne (America/Cayenne)"},{"id":"America/North_Dakota/Center","label":"Center (America/North_Dakota/Center)"},{"id":"Africa/Ceuta","label":"Ceuta (Africa/Ceuta)"},{"id":"Indian/Chagos","label":"Chagos (Indian/Chagos)"},{"id":"Pacific/Chatham","label":"Chatham (Pacific/Chatham)"},{"id":"America/Chicago","label":"Chicago (America/Chicago)"},{"id":"America/Chihuahua","label":"Chihuahua (America/Chihuahua)"},{"id":"Europe/Chisinau","label":"Chisinau (Europe/Chisinau)"},{"id":"Asia/Chita","label":"Chita (Asia/Chita)"},{"id":"America/Ciudad_Juarez","label":"Ciudad Juarez (America/Ciudad_Juarez)"},{"id":"Asia/Colombo","label":"Colombo (Asia/Colombo)"},{"id":"America/Argentina/Cordoba","label":"Cordoba (America/Argentina/Cordoba)"},{"id":"America/Costa_Rica","label":"Costa Rica (America/Costa_Rica)"},{"id":"America/Coyhaique","label":"Coyhaique (America/Coyhaique)"},{"id":"America/Cuiaba","label":"Cuiaba (America/Cuiaba)"},{"id":"Asia/Damascus","label":"Damascus (Asia/Damascus)"},{"id":"America/Danmarkshavn","label":"Danmarkshavn (America/Danmarkshavn)"},{"id":"Australia/Darwin","label":"Darwin (Australia/Darwin)"},{"id":"Antarctica/Davis","label":"Davis (Antarctica/Davis)"},{"id":"America/Dawson","label":"Dawson (America/Dawson)"},{"id":"America/Dawson_Creek","label":"Dawson Creek (America/Dawson_Creek)"},{"id":"America/Denver","label":"Denver (America/Denver)"},{"id":"America/Detroit","label":"Detroit (America/Detroit)"},{"id":"Asia/Dhaka","label":"Dhaka (Asia/Dhaka)"},{"id":"Asia/Dili","label":"Dili (Asia/Dili)"},{"id":"Asia/Dubai","label":"Dubai (Asia/Dubai)"},{"id":"Europe/Dublin","label":"Dublin (Europe/Dublin)"},{"id":"Asia/Dushanbe","label":"Dushanbe (Asia/Dushanbe)"},{"id":"Pacific/Easter","label":"Easter (Pacific/Easter)"},{"id":"America/Edmonton","label":"Edmonton (America/Edmonton)"},{"id":"Pacific/Efate","label":"Efate (Pacific/Efate)"},{"id":"America/Eirunepe","label":"Eirunepe (America/Eirunepe)"},{"id":"Africa/El_Aaiun","label":"El Aaiun (Africa/El_Aaiun)"},{"id":"America/El_Salvador","label":"El Salvador (America/El_Salvador)"},{"id":"Australia/Eucla","label":"Eucla (Australia/Eucla)"},{"id":"Pacific/Fakaofo","label":"Fakaofo (Pacific/Fakaofo)"},{"id":"Asia/Famagusta","label":"Famagusta (Asia/Famagusta)"},{"id":"Atlantic/Faroe","label":"Faroe (Atlantic/Faroe)"},{"id":"Pacific/Fiji","label":"Fiji (Pacific/Fiji)"},{"id":"America/Fort_Nelson","label":"Fort Nelson (America/Fort_Nelson)"},{"id":"America/Fortaleza","label":"Fortaleza (America/Fortaleza)"},{"id":"Pacific/Galapagos","label":"Galapagos (Pacific/Galapagos)"},{"id":"Pacific/Gambier","label":"Gambier (Pacific/Gambier)"},{"id":"Asia/Gaza","label":"Gaza (Asia/Gaza)"},{"id":"Europe/Gibraltar","label":"Gibraltar (Europe/Gibraltar)"},{"id":"America/Glace_Bay","label":"Glace Bay (America/Glace_Bay)"},{"id":"America/Goose_Bay","label":"Goose Bay (America/Goose_Bay)"},{"id":"America/Grand_Turk","label":"Grand Turk (America/Grand_Turk)"},{"id":"Pacific/Guadalcanal","label":"Guadalcanal (Pacific/Guadalcanal)"},{"id":"Pacific/Guam","label":"Guam (Pacific/Guam)"},{"id":"America/Guatemala","label":"Guatemala (America/Guatemala)"},{"id":"America/Guayaquil","label":"Guayaquil (America/Guayaquil)"},{"id":"America/Guyana","label":"Guyana (America/Guyana)"},{"id":"America/Halifax","label":"Halifax (America/Halifax)"},{"id":"America/Havana","label":"Havana (America/Havana)"},{"id":"Asia/Hebron","label":"Hebron (Asia/Hebron)"},{"id":"Europe/Helsinki","label":"Helsinki (Europe/Helsinki)"},{"id":"America/Hermosillo","label":"Hermosillo (America/Hermosillo)"},{"id":"Asia/Ho_Chi_Minh","label":"Ho Chi Minh (Asia/Ho_Chi_Minh)"},{"id":"Australia/Hobart","label":"Hobart (Australia/Hobart)"},{"id":"Asia/Hong_Kong","label":"Hong Kong (Asia/Hong_Kong)"},{"id":"Pacific/Honolulu","label":"Honolulu (Pacific/Honolulu)"},{"id":"Asia/Hovd","label":"Hovd (Asia/Hovd)"},{"id":"America/Indiana/Indianapolis","label":"Indianapolis (America/Indiana/Indianapolis)"},{"id":"America/Inuvik","label":"Inuvik (America/Inuvik)"},{"id":"America/Iqaluit","label":"Iqaluit (America/Iqaluit)"},{"id":"Asia/Irkutsk","label":"Irkutsk (Asia/Irkutsk)"},{"id":"Europe/Istanbul","label":"Istanbul (Europe/Istanbul)"},{"id":"Asia/Jakarta","label":"Jakarta (Asia/Jakarta)"},{"id":"America/Jamaica","label":"Jamaica (America/Jamaica)"},{"id":"Asia/Jayapura","label":"Jayapura (Asia/Jayapura)"},{"id":"Asia/Jerusalem","label":"Jerusalem (Asia/Jerusalem)"},{"id":"Africa/Johannesburg","label":"Johannesburg (Africa/Johannesburg)"},{"id":"Africa/Juba","label":"Juba (Africa/Juba)"},{"id":"America/Argentina/Jujuy","label":"Jujuy (America/Argentina/Jujuy)"},{"id":"America/Juneau","label":"Juneau (America/Juneau)"},{"id":"Asia/Kabul","label":"Kabul (Asia/Kabul)"},{"id":"Europe/Kaliningrad","label":"Kaliningrad (Europe/Kaliningrad)"},{"id":"Asia/Kamchatka","label":"Kamchatka (Asia/Kamchatka)"},{"id":"Pacific/Kanton","label":"Kanton (Pacific/Kanton)"},{"id":"Asia/Karachi","label":"Karachi (Asia/Karachi)"},{"id":"Asia/Kathmandu","label":"Kathmandu (Asia/Kathmandu)"},{"id":"Asia/Khandyga","label":"Khandyga (Asia/Khandyga)"},{"id":"Africa/Khartoum","label":"Khartoum (Africa/Khartoum)"},{"id":"Pacific/Kiritimati","label":"Kiritimati (Pacific/Kiritimati)"},{"id":"Europe/Kirov","label":"Kirov (Europe/Kirov)"},{"id":"America/Indiana/Knox","label":"Knox (America/Indiana/Knox)"},{"id":"Asia/Kolkata","label":"Kolkata (Asia/Kolkata)"},{"id":"Pacific/Kosrae","label":"Kosrae (Pacific/Kosrae)"},{"id":"Asia/Krasnoyarsk","label":"Krasnoyarsk (Asia/Krasnoyarsk)"},{"id":"Asia/Kuching","label":"Kuching (Asia/Kuching)"},{"id":"Pacific/Kwajalein","label":"Kwajalein (Pacific/Kwajalein)"},{"id":"Europe/Kyiv","label":"Kyiv (Europe/Kyiv)"},{"id":"America/La_Paz","label":"La Paz (America/La_Paz)"},{"id":"America/Argentina/La_Rioja","label":"La Rioja (America/Argentina/La_Rioja)"},{"id":"Africa/Lagos","label":"Lagos (Africa/Lagos)"},{"id":"America/Lima","label":"Lima (America/Lima)"},{"id":"Australia/Lindeman","label":"Lindeman (Australia/Lindeman)"},{"id":"Europe/Lisbon","label":"Lisbon (Europe/Lisbon)"},{"id":"Europe/London","label":"London (Europe/London)"},{"id":"Australia/Lord_Howe","label":"Lord Howe (Australia/Lord_Howe)"},{"id":"America/Los_Angeles","label":"Los Angeles (America/Los_Angeles)"},{"id":"America/Kentucky/Louisville","label":"Louisville (America/Kentucky/Louisville)"},{"id":"Asia/Macau","label":"Macau (Asia/Macau)"},{"id":"America/Maceio","label":"Maceio (America/Maceio)"},{"id":"Antarctica/Macquarie","label":"Macquarie (Antarctica/Macquarie)"},{"id":"Atlantic/Madeira","label":"Madeira (Atlantic/Madeira)"},{"id":"Europe/Madrid","label":"Madrid (Europe/Madrid)"},{"id":"Asia/Magadan","label":"Magadan (Asia/Magadan)"},{"id":"Asia/Makassar","label":"Makassar (Asia/Makassar)"},{"id":"Indian/Maldives","label":"Maldives (Indian/Maldives)"},{"id":"Europe/Malta","label":"Malta (Europe/Malta)"},{"id":"America/Managua","label":"Managua (America/Managua)"},{"id":"America/Manaus","label":"Manaus (America/Manaus)"},{"id":"Asia/Manila","label":"Manila (Asia/Manila)"},{"id":"Africa/Maputo","label":"Maputo (Africa/Maputo)"},{"id":"America/Indiana/Marengo","label":"Marengo (America/Indiana/Marengo)"},{"id":"Pacific/Marquesas","label":"Marquesas (Pacific/Marquesas)"},{"id":"America/Martinique","label":"Martinique (America/Martinique)"},{"id":"America/Matamoros","label":"Matamoros (America/Matamoros)"},{"id":"Indian/Mauritius","label":"Mauritius (Indian/Mauritius)"},{"id":"Antarctica/Mawson","label":"Mawson (Antarctica/Mawson)"},{"id":"America/Mazatlan","label":"Mazatlan (America/Mazatlan)"},{"id":"Australia/Melbourne","label":"Melbourne (Australia/Melbourne)"},{"id":"America/Argentina/Mendoza","label":"Mendoza (America/Argentina/Mendoza)"},{"id":"America/Menominee","label":"Menominee (America/Menominee)"},{"id":"America/Merida","label":"Merida (America/Merida)"},{"id":"America/Metlakatla","label":"Metlakatla (America/Metlakatla)"},{"id":"America/Mexico_City","label":"Mexico City (America/Mexico_City)"},{"id":"Europe/Minsk","label":"Minsk (Europe/Minsk)"},{"id":"America/Miquelon","label":"Miquelon (America/Miquelon)"},{"id":"America/Moncton","label":"Moncton (America/Moncton)"},{"id":"Africa/Monrovia","label":"Monrovia (Africa/Monrovia)"},{"id":"America/Monterrey","label":"Monterrey (America/Monterrey)"},{"id":"America/Montevideo","label":"Montevideo (America/Montevideo)"},{"id":"America/Kentucky/Monticello","label":"Monticello (America/Kentucky/Monticello)"},{"id":"Europe/Moscow","label":"Moscow (Europe/Moscow)"},{"id":"Africa/Nairobi","label":"Nairobi (Africa/Nairobi)"},{"id":"Pacific/Nauru","label":"Nauru (Pacific/Nauru)"},{"id":"Africa/Ndjamena","label":"Ndjamena (Africa/Ndjamena)"},{"id":"America/North_Dakota/New_Salem","label":"New Salem (America/North_Dakota/New_Salem)"},{"id":"America/New_York","label":"New York (America/New_York)"},{"id":"Asia/Nicosia","label":"Nicosia (Asia/Nicosia)"},{"id":"Pacific/Niue","label":"Niue (Pacific/Niue)"},{"id":"America/Nome","label":"Nome (America/Nome)"},{"id":"Pacific/Norfolk","label":"Norfolk (Pacific/Norfolk)"},{"id":"America/Noronha","label":"Noronha (America/Noronha)"},{"id":"Pacific/Noumea","label":"Noumea (Pacific/Noumea)"},{"id":"Asia/Novokuznetsk","label":"Novokuznetsk (Asia/Novokuznetsk)"},{"id":"Asia/Novosibirsk","label":"Novosibirsk (Asia/Novosibirsk)"},{"id":"America/Nuuk","label":"Nuuk (America/Nuuk)"},{"id":"America/Ojinaga","label":"Ojinaga (America/Ojinaga)"},{"id":"Asia/Omsk","label":"Omsk (Asia/Omsk)"},{"id":"Asia/Oral","label":"Oral (Asia/Oral)"},{"id":"Pacific/Pago_Pago","label":"Pago Pago (Pacific/Pago_Pago)"},{"id":"Pacific/Palau","label":"Palau (Pacific/Palau)"},{"id":"Antarctica/Palmer","label":"Palmer (Antarctica/Palmer)"},{"id":"America/Panama","label":"Panama (America/Panama)"},{"id":"America/Paramaribo","label":"Paramaribo (America/Paramaribo)"},{"id":"Europe/Paris","label":"Paris (Europe/Paris)"},{"id":"Australia/Perth","label":"Perth (Australia/Perth)"},{"id":"America/Indiana/Petersburg","label":"Petersburg (America/Indiana/Petersburg)"},{"id":"America/Phoenix","label":"Phoenix (America/Phoenix)"},{"id":"Pacific/Pitcairn","label":"Pitcairn (Pacific/Pitcairn)"},{"id":"Asia/Pontianak","label":"Pontianak (Asia/Pontianak)"},{"id":"Pacific/Port_Moresby","label":"Port Moresby (Pacific/Port_Moresby)"},{"id":"America/Port-au-Prince","label":"Port-au-Prince (America/Port-au-Prince)"},{"id":"America/Porto_Velho","label":"Porto Velho (America/Porto_Velho)"},{"id":"Europe/Prague","label":"Prague (Europe/Prague)"},{"id":"America/Puerto_Rico","label":"Puerto Rico (America/Puerto_Rico)"},{"id":"America/Punta_Arenas","label":"Punta Arenas (America/Punta_Arenas)"},{"id":"Asia/Pyongyang","label":"Pyongyang (Asia/Pyongyang)"},{"id":"Asia/Qatar","label":"Qatar (Asia/Qatar)"},{"id":"Asia/Qostanay","label":"Qostanay (Asia/Qostanay)"},{"id":"Asia/Qyzylorda","label":"Qyzylorda (Asia/Qyzylorda)"},{"id":"America/Rankin_Inlet","label":"Rankin Inlet (America/Rankin_Inlet)"},{"id":"Pacific/Rarotonga","label":"Rarotonga (Pacific/Rarotonga)"},{"id":"America/Recife","label":"Recife (America/Recife)"},{"id":"America/Regina","label":"Regina (America/Regina)"},{"id":"America/Resolute","label":"Resolute (America/Resolute)"},{"id":"Europe/Riga","label":"Riga (Europe/Riga)"},{"id":"America/Rio_Branco","label":"Rio Branco (America/Rio_Branco)"},{"id":"America/Argentina/Rio_Gallegos","label":"Rio Gallegos (America/Argentina/Rio_Gallegos)"},{"id":"Asia/Riyadh","label":"Riyadh (Asia/Riyadh)"},{"id":"Europe/Rome","label":"Rome (Europe/Rome)"},{"id":"Antarctica/Rothera","label":"Rothera (Antarctica/Rothera)"},{"id":"Asia/Sakhalin","label":"Sakhalin (Asia/Sakhalin)"},{"id":"America/Argentina/Salta","label":"Salta (America/Argentina/Salta)"},{"id":"Europe/Samara","label":"Samara (Europe/Samara)"},{"id":"Asia/Samarkand","label":"Samarkand (Asia/Samarkand)"},{"id":"America/Argentina/San_Juan","label":"San Juan (America/Argentina/San_Juan)"},{"id":"America/Argentina/San_Luis","label":"San Luis (America/Argentina/San_Luis)"},{"id":"America/Santarem","label":"Santarem (America/Santarem)"},{"id":"America/Santiago","label":"Santiago (America/Santiago)"},{"id":"America/Santo_Domingo","label":"Santo Domingo (America/Santo_Domingo)"},{"id":"America/Sao_Paulo","label":"Sao Paulo (America/Sao_Paulo)"},{"id":"Africa/Sao_Tome","label":"Sao Tome (Africa/Sao_Tome)"},{"id":"Europe/Saratov","label":"Saratov (Europe/Saratov)"},{"id":"America/Scoresbysund","label":"Scoresbysund (America/Scoresbysund)"},{"id":"Asia/Seoul","label":"Seoul (Asia/Seoul)"},{"id":"Asia/Shanghai","label":"Shanghai (Asia/Shanghai)"},{"id":"Europe/Simferopol","label":"Simferopol (Europe/Simferopol)"},{"id":"Asia/Singapore","label":"Singapore (Asia/Singapore)"},{"id":"America/Sitka","label":"Sitka (America/Sitka)"},{"id":"Europe/Sofia","label":"Sofia (Europe/Sofia)"},{"id":"Atlantic/South_Georgia","label":"South Georgia (Atlantic/South_Georgia)"},{"id":"Asia/Srednekolymsk","label":"Srednekolymsk (Asia/Srednekolymsk)"},{"id":"America/St_Johns","label":"St Johns (America/St_Johns)"},{"id":"Atlantic/Stanley","label":"Stanley (Atlantic/Stanley)"},{"id":"America/Swift_Current","label":"Swift Current (America/Swift_Current)"},{"id":"Australia/Sydney","label":"Sydney (Australia/Sydney)"},{"id":"Pacific/Tahiti","label":"Tahiti (Pacific/Tahiti)"},{"id":"Asia/Taipei","label":"Taipei (Asia/Taipei)"},{"id":"Europe/Tallinn","label":"Tallinn (Europe/Tallinn)"},{"id":"Pacific/Tarawa","label":"Tarawa (Pacific/Tarawa)"},{"id":"Asia/Tashkent","label":"Tashkent (Asia/Tashkent)"},{"id":"Asia/Tbilisi","label":"Tbilisi (Asia/Tbilisi)"},{"id":"America/Tegucigalpa","label":"Tegucigalpa (America/Tegucigalpa)"},{"id":"Asia/Tehran","label":"Tehran (Asia/Tehran)"},{"id":"America/Indiana/Tell_City","label":"Tell City (America/Indiana/Tell_City)"},{"id":"Asia/Thimphu","label":"Thimphu (Asia/Thimphu)"},{"id":"America/Thule","label":"Thule (America/Thule)"},{"id":"America/Tijuana","label":"Tijuana (America/Tijuana)"},{"id":"Europe/Tirane","label":"Tirane (Europe/Tirane)"},{"id":"Asia/Tokyo","label":"Tokyo (Asia/Tokyo)"},{"id":"Asia/Tomsk","label":"Tomsk (Asia/Tomsk)"},{"id":"Pacific/Tongatapu","label":"Tongatapu (Pacific/Tongatapu)"},{"id":"America/Toronto","label":"Toronto (America/Toronto)"},{"id":"Africa/Tripoli","label":"Tripoli (Africa/Tripoli)"},{"id":"Antarctica/Troll","label":"Troll (Antarctica/Troll)"},{"id":"America/Argentina/Tucuman","label":"Tucuman (America/Argentina/Tucuman)"},{"id":"Africa/Tunis","label":"Tunis (Africa/Tunis)"},{"id":"Asia/Ulaanbaatar","label":"Ulaanbaatar (Asia/Ulaanbaatar)"},{"id":"Europe/Ulyanovsk","label":"Ulyanovsk (Europe/Ulyanovsk)"},{"id":"Asia/Urumqi","label":"Urumqi (Asia/Urumqi)"},{"id":"America/Argentina/Ushuaia","label":"Ushuaia (America/Argentina/Ushuaia)"},{"id":"Asia/Ust-Nera","label":"Ust-Nera (Asia/Ust-Nera)"},{"id":"America/Vancouver","label":"Vancouver (America/Vancouver)"},{"id":"America/Indiana/Vevay","label":"Vevay (America/Indiana/Vevay)"},{"id":"Europe/Vienna","label":"Vienna (Europe/Vienna)"},{"id":"Europe/Vilnius","label":"Vilnius (Europe/Vilnius)"},{"id":"America/Indiana/Vincennes","label":"Vincennes (America/Indiana/Vincennes)"},{"id":"Asia/Vladivostok","label":"Vladivostok (Asia/Vladivostok)"},{"id":"Europe/Volgograd","label":"Volgograd (Europe/Volgograd)"},{"id":"Antarctica/Vostok","label":"Vostok (Antarctica/Vostok)"},{"id":"Europe/Warsaw","label":"Warsaw (Europe/Warsaw)"},{"id":"America/Whitehorse","label":"Whitehorse (America/Whitehorse)"},{"id":"America/Indiana/Winamac","label":"Winamac (America/Indiana/Winamac)"},{"id":"Africa/Windhoek","label":"Windhoek (Africa/Windhoek)"},{"id":"America/Winnipeg","label":"Winnipeg (America/Winnipeg)"},{"id":"America/Yakutat","label":"Yakutat (America/Yakutat)"},{"id":"Asia/Yakutsk","label":"Yakutsk (Asia/Yakutsk)"},{"id":"Asia/Yangon","label":"Yangon (Asia/Yangon)"},{"id":"Asia/Yekaterinburg","label":"Yekaterinburg (Asia/Yekaterinburg)"},{"id":"Asia/Yerevan","label":"Yerevan (Asia/Yerevan)"},{"id":"Europe/Zurich","label":"Zurich (Europe/Zurich)"}];
