import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const charge = loadScript(new URL("../Common/BatteryChargeLimit.js", import.meta.url));

test("the boot rule and UPower receive the same applied limit", () => {
    const rule = charge.bootRule(75);
    assert.match(rule, /ACTION=="add".*ATTR\{charge_control_end_threshold\}="75"/);
    assert.match(rule, /ENV\{CHARGE_LIMIT\}="_,75"/);
    assert.match(rule, /ATTR\{scope\}=="Device", GOTO=/);
    assert.equal(charge.parseProbe("75\n80\n").saved, 75);
    assert.equal(charge.parseProbe("75\n80\n").active, "80%");
});

test("unapplied settings never enter the privileged command as shell text", () => {
    for (const value of [49, 101, 70.5, NaN, "80; exit", null])
        assert.throws(() => charge.applyCommand(value, true));
});

test("readback keeps distinct limits and identifies unsupported batteries", () => {
    assert.equal(charge.parseProbe("0\n75\n80\n75\n").active, "75%, 80%");
    assert.equal(charge.parseProbe("0\n").supported, false);
    assert.equal(charge.parseProbe("0\nlegacy:85\n").canPersist, false);
});

test("externally managed udev rules still allow a one-time hardware limit", () => {
    const probe = charge.parseProbe("unmanaged\n80\n");
    assert.equal(probe.canPersist, false);
    assert.equal(probe.supported, true);
    assert.equal(probe.active, "80%");
    assert.equal(probe.saved, 0);
    assert.equal(charge.parseProbe("0\n80\n").canPersist, true);
});

test("settings search sends the restore option to its own row, not the Protection card", () => {
    const index = JSON.parse(readFileSync(new URL("../translations/settings_search_index.json", import.meta.url), "utf8"));
    const restore = index.find(entry => entry.label === "Restore charge limit at startup");
    const protection = index.find(entry => entry.section === "batteryProtection");
    assert.equal(restore?.section, "batteryRestoreChargeLimit");
    assert.match(restore.description, /udev/);
    assert.notEqual(protection.description, restore.description);
});

test("a rounded limit reports the hardware value without changing the startup request", () => {
    const probe = charge.parseProbe("75\n80\n", 75);
    assert.equal(probe.applyResult, "adjusted");
    assert.equal(probe.active, "80%");
    assert.equal(probe.saved, 75);
    assert.equal(charge.parseProbe("0\nlegacy:80\n", 95).applyResult, "adjusted");
});

test("one adjusted battery triggers a notice with all distinct hardware limits", () => {
    const probe = charge.parseProbe("75\n75\n80\n80\n", 75);
    assert.equal(probe.applyResult, "adjusted");
    assert.equal(probe.active, "75%, 80%");
});

test("only a successful apply with a different reading signals adjustment", () => {
    assert.equal(charge.parseProbe("75\n80\n").applyResult, "");
    assert.equal(charge.parseProbe("0\n80\n80\n", 80).applyResult, "exact");
    assert.equal(charge.parseProbe("0\nunknown\n", 80).applyResult, "unknown");
    assert.equal(charge.parseProbe("0\nlegacy:\n", 80).applyResult, "unknown");
    assert.equal(charge.parseProbe("0\n80\nunknown\n", 80).applyResult, "unknown");
    assert.equal(charge.parseProbe("", 80).applyResult, "unknown");
});
