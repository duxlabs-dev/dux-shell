import assert from "node:assert/strict";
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
