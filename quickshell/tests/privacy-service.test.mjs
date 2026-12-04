import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../Services/PrivacyService.qml", import.meta.url), "utf8");

function methods(names) {
    const bodies = names.map(name => {
        const start = source.indexOf("    function " + name + "(");
        assert.notEqual(start, -1, "PrivacyService.qml lost " + name);
        return source.slice(start, source.indexOf("\n    }", start) + 6);
    });
    const context = vm.createContext({});
    vm.runInContext(bodies.join("\n"), context);
    return context;
}

const { parseRemoteDesktopPeers, isIgnoredNode } = methods(["parseRemoteDesktopPeers", "procNetAddress", "isIgnoredNode"]);

test("parseRemoteDesktopPeers reports remote viewers of VNC and RDP ports from /proc/net/tcp{,6}", () => {
    const header = "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode";
    const tcp = [
        header,
        "   0: 0100007F:170C 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 1",
        "   1: 1401A8C0:170C 0701A8C0:CB3E 01 00000000:00000000 00:00000000 00000000  1000        0 2",
        "   2: 0100007F:170C 0100007F:D3A2 01 00000000:00000000 00:00000000 00000000  1000        0 3",
        "   3: 0500000A:0D3D 0900000A:EE48 01 00000000:00000000 00:00000000 00000000     0        0 4",
        "   4: 1401A8C0:0016 0701A8C0:CB40 01 00000000:00000000 00:00000000 00000000     0        0 5",
        ""
    ].join("\n");
    const tcp6 = [
        header,
        "   0: 00000000000000000000000000000000:170D 5F8420FD72693BFC944D2B7A1FD93080:B04A 01 00000000:00000000 00:00000000 00000000  1000        0 6",
        "   1: 00000000000000000000000000000000:170D 00000000000000000000000001000000:B04C 01 00000000:00000000 00:00000000 00000000  1000        0 7",
        "   2: 00000000000000000000000000000000:170D 0000000000000000FFFF00000701A8C0:B04E 01 00000000:00000000 00:00000000 00000000  1000        0 8",
        ""
    ].join("\n");
    assert.deepEqual([...parseRemoteDesktopPeers(tcp)], ["VNC: 192.168.1.7", "RDP: 10.0.0.9"]);
    assert.deepEqual([...parseRemoteDesktopPeers(tcp6)], ["VNC: fd20:845f:fc3b:6972:7a2b:4d94:8030:d91f", "VNC: 192.168.1.7"]);
    assert.deepEqual([...parseRemoteDesktopPeers("")], []);
});

test("isIgnoredNode matches node, app and media names case-insensitively", () => {
    const rnnoise = { name: "effect_input.rnnoise", properties: { "application.name": "PipeWire" } };
    const firefox = { name: "Firefox", properties: { "application.name": "Firefox", "media.name": "AudioCallbackDriver" } };
    assert.equal(isIgnoredNode(rnnoise, ["RNNoise"]), true);
    assert.equal(isIgnoredNode(firefox, ["callbackdriver"]), true);
    assert.equal(isIgnoredNode(firefox, ["rnnoise"]), false);
    assert.equal(isIgnoredNode(firefox, []), false);
});
