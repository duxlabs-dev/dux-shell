import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const tz = loadScript(new URL("../Common/TimezoneData.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));

test("parseOffsetMinutes parses positive, negative, fractional, and zero offsets", () => {
    assert.equal(tz.parseOffsetMinutes("+0000"), 0);
    assert.equal(tz.parseOffsetMinutes("-0000"), 0);
    assert.equal(tz.parseOffsetMinutes("-0500"), -300);
    assert.equal(tz.parseOffsetMinutes("+0530"), 330);
    assert.equal(tz.parseOffsetMinutes("+0545"), 345);
    assert.equal(tz.parseOffsetMinutes("invalid"), null);
    assert.equal(tz.parseOffsetMinutes(""), null);
});

test("parseZoneOutput parses offset and abbreviation lines and ignores malformed rows", () => {
    const output = [
        "America/New_York\t-0500 EST",
        "Asia/Kolkata\t+0530 IST",
        "Asia/Singapore\t+0800 +08",
        "Europe/London\t+0000",
        "MalformedLine",
        "Bad/Zone\tnot-an-offset"
    ].join("\n");

    assert.deepEqual(plain(tz.parseZoneOutput(output)), {
        "America/New_York": { offsetMins: -300, abbr: "EST" },
        "Asia/Kolkata": { offsetMins: 330, abbr: "IST" },
        "Asia/Singapore": { offsetMins: 480, abbr: "+08" },
        "Europe/London": { offsetMins: 0, abbr: "" }
    });
});

test("resolveZoneInfo resolves UTC without a map and defers unresolved IANA zones", () => {
    assert.equal(tz.resolveZoneInfo("", {}), null);
    assert.deepEqual(plain(tz.resolveZoneInfo("UTC", {})), { offsetMins: 0, abbr: "UTC" });
    assert.equal(tz.resolveZoneInfo("Asia/Tokyo", {}), null);
    assert.deepEqual(
        plain(tz.resolveZoneInfo("Asia/Tokyo", { "Asia/Tokyo": { offsetMins: 540, abbr: "JST" } })),
        { offsetMins: 540, abbr: "JST" }
    );
});

test("secondaryLabel prefers custom label, then abbreviation, then zone id", () => {
    assert.equal(tz.secondaryLabel("UTC", "Z", "UTC"), "Z");
    assert.equal(tz.secondaryLabel("America/New_York", "", "EST"), "EST");
    assert.equal(tz.secondaryLabel("America/New_York", "  ", ""), "America/New_York");
});

test("collectNonUtcZones skips UTC and empty entries and deduplicates across sources", () => {
    assert.deepEqual(plain(tz.collectNonUtcZones("UTC", ["UTC", { timeZone: "UTC", label: "Z" }])), []);
    assert.deepEqual(
        plain(tz.collectNonUtcZones("America/New_York", [
            "UTC",
            { timeZone: "America/New_York", label: "NYC" },
            { timeZone: "Asia/Tokyo", label: "Tokyo" },
            "Asia/Tokyo"
        ])),
        ["America/New_York", "Asia/Tokyo"]
    );
});

test("formatTimeAtOffset formats 24h, 12h, seconds, padding, and midnight rollovers", () => {
    const instant = new Date("2026-12-04T02:05:09Z");

    assert.equal(tz.formatTimeAtOffset(instant, 0, { use24HourClock: true }), "02:05");
    assert.equal(tz.formatTimeAtOffset(instant, 0, { use24HourClock: true, showSeconds: true }), "02:05:09");
    assert.equal(tz.formatTimeAtOffset(instant, 0, { use24HourClock: false, showAmPm: true }), "2:05 AM");
    assert.equal(tz.formatTimeAtOffset(instant, 0, { use24HourClock: false, padHours12Hour: true, showAmPm: true }), "02:05 AM");
    assert.equal(tz.formatTimeAtOffset(instant, 0, { use24HourClock: false, showAmPm: false }), "2:05");

    // Crosses midnight backward into the previous evening.
    assert.equal(tz.formatTimeAtOffset(instant, -300, { use24HourClock: true }), "21:05");
    assert.equal(tz.formatTimeAtOffset(instant, -300, { use24HourClock: false, showAmPm: true }), "9:05 PM");

    // Midnight (00:xx) becomes 12:xx AM in 12h mode; noon (12:xx) becomes 12:xx PM.
    assert.equal(tz.formatTimeAtOffset(instant, -120, { use24HourClock: false, showAmPm: true }), "12:05 AM");
    assert.equal(tz.formatTimeAtOffset(new Date("2026-12-04T12:05:00Z"), 0, { use24HourClock: false, showAmPm: true }), "12:05 PM");

    // Fractional offset (+05:30).
    assert.equal(tz.formatTimeAtOffset(instant, 330, { use24HourClock: true }), "07:35");
});

test("stackedTimeAtOffset returns vertical bar lines matching clock format options", () => {
    const instant = new Date("2026-12-04T19:07:03Z");

    assert.deepEqual(plain(tz.stackedTimeAtOffset(instant, 0, { use24HourClock: true })), ["19", "07"]);
    assert.deepEqual(plain(tz.stackedTimeAtOffset(instant, 0, { use24HourClock: true, showSeconds: true })), ["19", "07", "03"]);
    assert.deepEqual(
        plain(tz.stackedTimeAtOffset(instant, 0, { use24HourClock: false, showAmPm: true, amText: "am", pmText: "pm" })),
        ["07", "07", "pm"]
    );
    assert.deepEqual(plain(tz.stackedTimeAtOffset(instant, 0, { use24HourClock: false, showAmPm: false })), ["07", "07"]);
});
