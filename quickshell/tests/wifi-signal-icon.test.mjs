import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../Services/DMSNetworkService.qml", import.meta.url), "utf8");
const onExpr = source.match(/readonly property bool wifiOn: (.*)$/m)?.[1];
const iconBody = source.match(/^    property var wifiSignalIcon: (\{\n[\s\S]*?^    \})/m)?.[1];
if (!onExpr || !iconBody)
    throw new Error("wifiOn or wifiSignalIcon not found in DMSNetworkService.qml");

function icon(state) {
    const context = vm.createContext({ wifiConnected: false, wifiEnabled: true, wifiToggling: false, isConnecting: false, wifiSignalStrength: 0, wifiDevices: [{}], ...state });
    context.wifiOn = vm.runInContext(onExpr, context);
    return vm.runInContext(`(() => ${iconBody})()`, context);
}

test("wifi icon is struck through only while wifi is off or has no adapter", () => {
    assert.equal(icon({ wifiEnabled: false }), "wifi_off");
    assert.equal(icon({ wifiDevices: [] }), "wifi_off");
    assert.equal(icon({}), "wifi");
    assert.equal(icon({ wifiEnabled: false, wifiToggling: true }), "wifi");
    // Cellular connects set isConnecting too.
    assert.equal(icon({ wifiEnabled: false, isConnecting: true }), "wifi");
});

test("a connected link shows its strength even when the backend can't report the radio", () => {
    assert.equal(icon({ wifiConnected: true, wifiSignalStrength: 30 }), "wifi_2_bar");
    assert.equal(icon({ wifiConnected: true, wifiEnabled: false, wifiDevices: [], wifiSignalStrength: 10 }), "wifi_1_bar");
});

test("a vpn doesn't count as connected once the network under it drops", () => {
    const facade = readFileSync(new URL("../Services/NetworkService.qml", import.meta.url), "utf8");
    const expr = facade.match(/readonly property bool linkConnected: (.*)$/m)?.[1];
    const connected = state => vm.runInNewContext(expr, { ethernetConnected: false, wifiConnected: false, cellularConnected: false, ...state });
    assert.equal(connected({ networkStatus: "vpn" }), false);
    assert.equal(connected({ networkStatus: "vpn", wifiConnected: true }), true);
    // Bonds and bridges report ethernet without a connected device.
    assert.equal(connected({ networkStatus: "ethernet" }), true);
});
