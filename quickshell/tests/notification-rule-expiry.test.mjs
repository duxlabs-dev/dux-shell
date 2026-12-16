import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const expiry = loadScript(new URL("../Common/NotificationRuleExpiry.js", import.meta.url));

test("rules without expiresAt never expire", () => {
    assert.equal(expiry.isRuleExpired(null, 1000), false);
    assert.equal(expiry.isRuleExpired({ expiresAt: 0 }, 1000), false);
});

test("timed rules expire strictly after their timestamp", () => {
    const rule = { action: "mute", expiresAt: 5000 };
    assert.equal(expiry.isRuleExpired(rule, 5000), false);
    assert.equal(expiry.isRuleExpired(rule, 5001), true);
});
