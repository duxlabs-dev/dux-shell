import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const utils = loadScript(new URL("../Modals/DLauncherV2/ControllerUtils.js", import.meta.url));

test("a word trigger does not claim longer words", () => {
    assert.equal(utils.matchesTrigger("pwvucontrol", "pw"), false);
    assert.equal(utils.matchesTrigger("n8n", "n"), false);
    for (const query of ["pw", "pw ", "pw reboot"])
        assert.equal(utils.matchesTrigger(query, "pw"), true, query);
});

test("a symbol trigger still takes its query without a space", () => {
    for (const [query, trigger] of [["?theme", "?"], ["=2+2", "="], [":smile", ":s"], ["g:cats", "g:"]])
        assert.equal(utils.matchesTrigger(query, trigger), true, query);
});

test("the text a browse entry types keeps matching as the user continues", () => {
    for (const trigger of ["pw", "?", ":s"])
        assert.equal(utils.matchesTrigger(utils.triggerPrefix(trigger) + "reboot", trigger), true, trigger);
});
