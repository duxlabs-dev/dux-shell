import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const devices = loadScript(new URL("../Services/SysmonDevices.js", import.meta.url));
const sysinfo = loadScript(new URL("../Modules/ProcessList/SystemInfo.js", import.meta.url));

const appleAgx = (extra = {}) => Object.assign({
    driver: "drm_aurora",
    vendor: "Apple",
    displayName: "M5 Pro",
    fullName: "Apple M5 Pro",
    pciId: "",
    busId: "2300000000.gpu"
}, extra);

const radeon = () => ({
    driver: "amdgpu",
    vendor: "AMD",
    displayName: "Radeon RX 7900 XTX",
    fullName: "AMD Radeon RX 7900 XTX",
    pciId: "1002:744c",
    busId: "0000:01:00.0"
});

test("SysmonDevices.shortGpuName strips Apple prefix cleanly", () => {
    assert.equal(devices.shortGpuName("Apple M5 Pro"), "M5 Pro");
    assert.equal(devices.shortGpuName("Apple M1 Max"), "M1 Max");
    assert.equal(devices.shortGpuName("Apple"), "Apple");
});

test("SystemInfo.sensorOwner attributes asahi/drm_aurora sensors without classifying macsmc_hwmon as GPU-only", () => {
    const names = { cpu: "CPU", gpu: "GPU", memory: "Memory" };
    const m5 = appleAgx();
    const m1 = appleAgx({ driver: "asahi", busId: "206400000.gpu", displayName: "M1 Max", fullName: "Apple M1 Max" });

    // Single GPU returns generic GPU label for dedicated AGX hwmon chips.
    assert.equal(sysinfo.sensorOwner({ chip: "drm_aurora", device: "2300000000.gpu" }, [], [m5], names, 0), "GPU");
    assert.equal(sysinfo.sensorOwner({ chip: "asahi", device: "206400000.gpu" }, [], [m1], names, 0), "GPU");
    assert.equal(sysinfo.sensorOwner({ chip: "macsmc_hwmon", device: "macsmc-hwmon" }, [], [m5], names, 0), "");

    // Multi-GPU resolves sensor device against busId to fullName, with fallback to generic GPU label.
    const gpus = [m1, m5, radeon()];
    assert.equal(sysinfo.sensorOwner({ chip: "asahi", device: "206400000.gpu" }, [], gpus, names, 0), "Apple M1 Max");
    assert.equal(sysinfo.sensorOwner({ chip: "drm_aurora", device: "2300000000.gpu" }, [], gpus, names, 0), "Apple M5 Pro");
    assert.equal(sysinfo.sensorOwner({ chip: "asahi", device: "unknown.gpu" }, [], gpus, names, 0), "GPU");
});

test("GpuPane marks active GPUs loaded even before usage history arrives", () => {
    const source = readFileSync(new URL("../Modules/ProcessList/GpuPane.qml", import.meta.url), "utf8");
    assert.match(source, /loaded:\s*off \|\| suspended \|\| historyA\.length > 0 \|\| stat\?\.state === "active"/);
});
