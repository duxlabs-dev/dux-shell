import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../Services/DMSNetworkService.qml", import.meta.url), "utf8");
const toggleSource = source.match(/^    function toggleWifiRadio\(\) \{\n[\s\S]*?^    \}/m)?.[0];
if (!toggleSource)
    throw new Error("toggleWifiRadio not found in DMSNetworkService.qml");

function requests(state) {
    const sent = [];
    const context = vm.createContext({ networkAvailable: true, wifiToggling: false, wifiEnabled: true, wifiDevices: [{}], DMSService: { sendRequest: method => sent.push(method) }, ToastService: { showInfo() {} }, I18n: { tr: text => text }, ...state });
    vm.runInContext(`${toggleSource}\ntoggleWifiRadio();`, context);
    return sent.length;
}

test("wifi can't be switched off without an adapter, but can be switched on", () => {
    assert.equal(requests({ wifiDevices: [] }), 0);
    assert.equal(requests({ wifiDevices: [], wifiEnabled: false }), 1);
    assert.equal(requests({}), 1);
});
