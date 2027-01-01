import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const devices = loadScript(new URL("../Services/SysmonDevices.js", import.meta.url));
const catalog = loadScript(new URL("../Services/SysmonCatalog.js", import.meta.url));
const history = loadScript(new URL("../Services/SysmonHistory.js", import.meta.url));

const dgopSource = readFileSync(new URL("../Services/DgopService.qml", import.meta.url), "utf8");
const sysmonSource = readFileSync(new URL("../Services/SysmonService.qml", import.meta.url), "utf8");

function loadFunctions(source, names, env) {
    const context = vm.createContext(env);
    const found = [];
    for (const match of source.matchAll(/^    function (\w+)\([^\n]*\)(?:: \w+)? \{\n[\s\S]*?^    \}/gm)) {
        if (!names.includes(match[1]))
            continue;
        found.push(match[1]);
        vm.runInContext(match[0], context);
    }
    assert.deepEqual(found.sort(), [...names].sort());
    return context;
}

const adreno = (extra = {}) => Object.assign({
    driver: "msm",
    vendor: "Qualcomm",
    displayName: "Adreno 840",
    fullName: "Qualcomm Adreno 840",
    pciId: "",
    busId: "3d00000.gpu"
}, extra);

const radeon = (extra = {}) => Object.assign({
    driver: "amdgpu",
    vendor: "AMD",
    displayName: "AMD Radeon RX 7900 XTX",
    fullName: "AMD Radeon RX 7900 XTX",
    pciId: "1002:744c",
    busId: "0000:01:00.0"
}, extra);

function makeDgop() {
    let updates = 0;
    const saved = [];
    const session = {
        enabledGpuPciIds: [],
        setEnabledGpuPciIds(ids) {
            this.enabledGpuPciIds = ids.slice();
            saved.push(ids.slice());
        }
    };
    const context = loadFunctions(dgopSource, [
        "hasModule",
        "wantsUsage",
        "isModuleAvailable",
        "dgopSort",
        "buildMetaParams",
        "setGpuMonitoring",
        "gpuHeldByWidget",
        "addGpuPciId",
        "removeGpuPciId",
        "seedSessionGpuIds",
        "parseData",
        "recordHistory"
    ], {
        refCount: 1,
        pollingActive: true,
        enabledModules: ["gpu"],
        availableModules: ["cpu", "memory", "gpu", "processes", "process-gpu"],
        gpuPciIds: [],
        gpuPciIdRefCounts: {},
        sessionGpuIdsSeeded: false,
        gpuCursor: "",
        cpuCursor: "",
        procCursor: "",
        diskRateCursor: "",
        netRateCursor: "",
        currentSort: "cpu",
        sortAscending: false,
        fullProcessListRefs: 0,
        noCpu: false,
        availableGpus: [],
        detectedGpus: [],
        historyStore: null,
        historyRevision: 0,
        historyRetentionMs: 1800000,
        SessionData: session,
        SysmonDevices: devices,
        SysmonHistory: history,
        DriveService: { drives: [] },
        Drives: { usedSpace: () => null },
        ensureMeta() {},
        updateAllStats() { updates++; },
        statsUpdated() {},
        Date
    });
    return { context, session, saved, updates: () => updates };
}

function makeSysmonService(dgop) {
    return loadFunctions(sysmonSource, ["parseKey", "gpuFor", "gpuEntry", "positive", "activeGpu", "read", "summary"], {
        DgopService: dgop,
        Devices: devices,
        Format: { formatBytes: v => String(v), formatRateOr: () => "—", formatRateSumOr: () => "—" },
        I18n: { tr: text => text }
    });
}

test("SysmonDevices identifies non-PCI GPUs by busId while preserving PCI vendor:device ids", () => {
    const qcom = adreno();
    const qcomPrefixed = adreno({ busId: "platform:adreno:3d00000.gpu" });
    const pci = radeon();

    assert.equal(devices.gpuSlot(qcom), "3d00000.gpu");
    assert.equal(devices.gpuSlot(qcomPrefixed), "platform:adreno:3d00000.gpu");
    assert.equal(devices.gpuSlot(pci), "0000:01:00.0");
    assert.equal(devices.gpuSlot(null), "");

    assert.equal(devices.gpuMonitorId(qcom), "3d00000.gpu");
    assert.equal(devices.gpuMonitorId(qcomPrefixed), "platform:adreno:3d00000.gpu");
    assert.equal(devices.gpuMonitorId(pci), "1002:744c");
    assert.equal(devices.gpuMonitorId({ pciId: "", busId: "" }), "");
    assert.equal(devices.gpuMonitorId(null), "");

    assert.equal(devices.gpuMonitored(["3D00000.GPU"], qcom.pciId, qcom.busId), true);
    assert.equal(devices.gpuMonitored([""], qcom.pciId, qcom.busId), false);
    assert.equal(devices.gpuMonitored(["1002:744c"], qcom.pciId, qcom.busId), false);
    assert.equal(devices.gpuMonitored(["1002:744c"], pci.pciId, pci.busId), true);
    assert.equal(devices.gpuMonitored(["0000:01:00.0"], pci.pciId, pci.busId), true);

    assert.equal(devices.shortGpuName("Qualcomm Adreno 840"), "Adreno 840");
    assert.equal(devices.shortGpuName("Qualcomm Adreno X1-85"), "Adreno X1-85");
    assert.equal(devices.shortGpuName("AMD Radeon RX 7900 XTX"), "RX 7900 XTX");

    assert.equal(devices.formatTemp(61.4), "61 °C");
    assert.equal(devices.formatTemp(null), "—");
    assert.equal(devices.formatTemp(NaN), "—");
    assert.equal(devices.formatTemp(Infinity), "—");
});

test("SysmonDevices.requiredGpuIds collects deduplicated monitoring ids for active GPU metrics", () => {
    const gpus = [adreno(), adreno({ busId: "platform:adreno:5000000.gpu" }), radeon()];
    const metrics = [
        { device: "cpu", vals: ["usage"], on: true },
        { device: "gpu:3d00000.gpu", vals: ["usage", "temp"], on: true },
        { device: "gpu:3d00000.gpu", vals: ["temp"], on: true },
        { device: "gpu:platform:adreno:5000000.gpu", vals: ["usage"], on: false },
        { device: "gpu:0000:01:00.0", vals: ["usage"], on: true }
    ];

    assert.deepEqual(Array.from(devices.requiredGpuIds(true, metrics, gpus)), ["3d00000.gpu", "1002:744c"]);
    assert.deepEqual(Array.from(devices.requiredGpuIds(false, metrics, gpus)), []);
});

test("SysmonCatalog resolves non-PCI GPUs by busId or index without breaking PCI cards", () => {
    const gpus = [adreno({ busId: "3D00000.GPU" }), radeon()];
    assert.equal(catalog.typeOf("gpu:3d00000.gpu"), "gpu");
    assert.equal(catalog.typeOf("gpu:platform:adreno:3d00000.gpu"), "gpu");
    assert.equal(catalog.typeOf("gpu:"), "");
    assert.equal(catalog.legacyGpuKey({ pciId: "3d00000.gpu", selectedGpuIndex: 1 }, gpus), "gpu:3D00000.GPU");
    assert.equal(catalog.legacyGpuKey({ selectedGpuIndex: 0 }, gpus), "gpu:3D00000.GPU");
    assert.equal(catalog.legacyGpuKey({ pciId: "1002:744c", selectedGpuIndex: 0 }, gpus), "gpu:0000:01:00.0");
});

test("DgopService ignores empty ids, toggles non-PCI monitoring, and clears temperature on disable", () => {
    const { context: dgop, session, updates } = makeDgop();
    dgop.availableGpus = [
        adreno({ state: "active", usage: 22, temperature: 61.5 }),
        radeon({ state: "active", usage: 40, temperature: 54.0 })
    ];

    dgop.addGpuPciId("");
    assert.deepEqual(Array.from(dgop.gpuPciIds), []);
    assert.deepEqual(Object.assign({}, dgop.gpuPciIdRefCounts), {});
    assert.equal(dgop.gpuHeldByWidget(""), false);
    assert.equal(dgop.gpuHeldByWidget(null), false);

    dgop.removeGpuPciId("");
    assert.deepEqual(Array.from(dgop.gpuPciIds), []);
    assert.deepEqual(Object.assign({}, dgop.gpuPciIdRefCounts), {});

    dgop.setGpuMonitoring(devices.gpuMonitorId(dgop.availableGpus[0]), true);
    dgop.setGpuMonitoring(devices.gpuMonitorId(dgop.availableGpus[1]), true);
    assert.deepEqual(session.enabledGpuPciIds, ["3d00000.gpu", "1002:744c"]);
    assert.deepEqual(Array.from(dgop.gpuPciIds), ["3d00000.gpu", "1002:744c"]);
    assert.equal(dgop.gpuHeldByWidget("3d00000.gpu"), false);
    assert.equal(updates(), 2);

    dgop.setGpuMonitoring("3d00000.gpu", false);
    assert.deepEqual(session.enabledGpuPciIds, ["1002:744c"]);
    assert.deepEqual(Array.from(dgop.gpuPciIds), ["1002:744c"]);
    assert.equal(dgop.availableGpus[0].temperature, 0);
    assert.equal(dgop.availableGpus[1].temperature, 54.0);

    dgop.addGpuPciId("3d00000.gpu");
    dgop.setGpuMonitoring("3d00000.gpu", true);
    assert.equal(dgop.gpuHeldByWidget("3d00000.gpu"), false);
    dgop.setGpuMonitoring("3d00000.gpu", false);
    assert.equal(dgop.gpuHeldByWidget("3d00000.gpu"), true);
    assert.deepEqual(Array.from(dgop.gpuPciIds), ["1002:744c", "3d00000.gpu"]);
});

test("DgopService disables mixed-case and busId-aliased saved selectors and avoids duplicate seed on reconnect", () => {
    const { context: dgop, session } = makeDgop();
    dgop.availableGpus = [
        adreno({ state: "active", temperature: 59 }),
        radeon({ state: "active", temperature: 64 })
    ];

    session.enabledGpuPciIds = ["3D00000.GPU", "0000:01:00.0"];
    dgop.seedSessionGpuIds();
    assert.deepEqual(Array.from(dgop.gpuPciIds), ["3D00000.GPU", "0000:01:00.0"]);
    assert.equal(dgop.gpuHeldByWidget("3d00000.gpu"), false);
    assert.equal(dgop.gpuHeldByWidget("1002:744c"), false);

    dgop.setGpuMonitoring("3d00000.gpu", false);
    assert.deepEqual(session.enabledGpuPciIds, ["0000:01:00.0"]);
    assert.deepEqual(Array.from(dgop.gpuPciIds), ["0000:01:00.0"]);
    assert.equal(dgop.availableGpus[0].temperature, 0);

    dgop.setGpuMonitoring("1002:744c", false);
    assert.deepEqual(session.enabledGpuPciIds, []);
    assert.deepEqual(Array.from(dgop.gpuPciIds), []);
    assert.deepEqual(Object.assign({}, dgop.gpuPciIdRefCounts), {});
    assert.equal(dgop.availableGpus[1].temperature, 0);

    // Empty initial session -> enable -> reconnect -> disable must drop refCount to 0.
    const { context: dgop2, session: session2 } = makeDgop();
    dgop2.availableGpus = [adreno({ state: "active", temperature: 55 })];
    dgop2.seedSessionGpuIds();
    dgop2.setGpuMonitoring("3d00000.gpu", true);
    dgop2.seedSessionGpuIds();
    dgop2.setGpuMonitoring("3d00000.gpu", false);
    assert.deepEqual(session2.enabledGpuPciIds, []);
    assert.deepEqual(Array.from(dgop2.gpuPciIds), []);
    assert.deepEqual(Object.assign({}, dgop2.gpuPciIdRefCounts), {});
    assert.equal(dgop2.gpuHeldByWidget("3d00000.gpu"), false);
});

test("DgopService.buildMetaParams forwards non-PCI gpuPciIds and omits gpu modules when none are enabled", () => {
    const { context: dgop } = makeDgop();
    dgop.enabledModules = ["cpu", "gpu", "processes", "process-gpu"];

    const withoutGpu = dgop.buildMetaParams();
    assert.deepEqual(Array.from(withoutGpu.modules), ["cpu", "processes"]);
    assert.deepEqual(Array.from(withoutGpu.gpuPciIds), []);

    dgop.addGpuPciId("3d00000.gpu");
    dgop.gpuCursor = "c1";
    const withGpu = dgop.buildMetaParams();
    assert.deepEqual(Array.from(withGpu.modules), ["cpu", "gpu", "processes", "process-gpu"]);
    assert.deepEqual(Array.from(withGpu.gpuPciIds), ["3d00000.gpu"]);
    assert.equal(withGpu.gpuCursor, "c1");
});

test("DgopService records history for UMA non-PCI GPUs without inventing absent power or VRAM", () => {
    const { context: dgop } = makeDgop();

    dgop.parseData({
        gpu: {
            cursor: "c1",
            gpus: [adreno({ state: "active", coreClock: 342, coreClockMax: 1200, temperature: 58.6 })]
        }
    });
    assert.equal(dgop.gpuCursor, "c1");
    assert.equal(dgop.availableGpus.length, 1);
    assert.equal(dgop.availableGpus[0].power, undefined);
    assert.equal(dgop.availableGpus[0].fanRpm, undefined);
    assert.equal(dgop.availableGpus[0].memoryTotal, undefined);
    assert.ok(dgop.historyStore.series["gpu:3d00000.gpu/temp"]);
    assert.equal(dgop.historyStore.series["gpu:3d00000.gpu/usage"], undefined);
    assert.equal(dgop.historyStore.series["gpu:3d00000.gpu/vram"], undefined);
    assert.equal(dgop.historyStore.series["gpu:3d00000.gpu/power"], undefined);

    dgop.parseData({
        gpu: {
            cursor: "c2",
            gpus: [
                adreno({ state: "active", usage: 24.5, coreClock: 500, coreClockMax: 1200, temperature: 61.2 }),
                radeon({ state: "active", usage: 60, temperature: 70, memoryUsed: 4096, memoryTotal: 16384, power: 180 })
            ]
        }
    });
    assert.ok(dgop.historyStore.series["gpu:3d00000.gpu/usage"]);
    assert.ok(dgop.historyStore.series["gpu:3d00000.gpu/temp"]);
    assert.equal(dgop.historyStore.series["gpu:3d00000.gpu/vram"], undefined);
    assert.equal(dgop.historyStore.series["gpu:3d00000.gpu/power"], undefined);
    assert.ok(dgop.historyStore.series["gpu:0000:01:00.0/usage"]);
    assert.ok(dgop.historyStore.series["gpu:0000:01:00.0/vram"]);
    assert.ok(dgop.historyStore.series["gpu:0000:01:00.0/power"]);

    const usageLenBefore = dgop.historyStore.series["gpu:3d00000.gpu/usage"].length;
    const tempLenBefore = dgop.historyStore.series["gpu:3d00000.gpu/temp"].length;
    dgop.parseData({
        gpu: {
            cursor: "c3",
            gpus: [adreno({ state: "suspended", usage: 0, temperature: 50 })]
        }
    });
    assert.equal(dgop.historyStore.series["gpu:0000:01:00.0/usage"], undefined);
    assert.equal(dgop.historyStore.series["gpu:3d00000.gpu/usage"].length, usageLenBefore);
    assert.equal(dgop.historyStore.series["gpu:3d00000.gpu/temp"].length, tempLenBefore);
});

test("SysmonService reads and summarizes non-PCI UMA GPUs safely when optional metrics are absent", () => {
    const { context: dgop } = makeDgop();
    dgop.history = () => [];
    const sysmon = makeSysmonService(dgop);

    dgop.availableGpus = [adreno({ state: "", temperature: 0 })];
    const entry = sysmon.gpuEntry(dgop.availableGpus[0]);
    assert.equal(entry.key, "gpu:3d00000.gpu");
    assert.equal(sysmon.summary(entry).value, "Monitoring off");
    assert.equal(sysmon.read("gpu:3d00000.gpu", "usage"), null);

    dgop.gpuPciIds = ["3d00000.gpu"];
    dgop.availableGpus = [adreno({ state: "active", usage: 24.6, temperature: 61.2 })];
    assert.equal(sysmon.read("gpu:3d00000.gpu", "usage"), 24.6);
    assert.equal(sysmon.read("gpu:3d00000.gpu", "temp"), 61.2);
    assert.equal(sysmon.read("gpu:3d00000.gpu", "vram"), null);
    assert.equal(sysmon.read("gpu:3d00000.gpu", "power"), null);
    assert.equal(sysmon.summary(sysmon.gpuEntry(dgop.availableGpus[0])).value, "25%");

    dgop.availableGpus = [adreno({ state: "active", usage: NaN, power: NaN, temperature: 0 })];
    assert.equal(sysmon.read("gpu:3d00000.gpu", "usage"), null);
    assert.equal(sysmon.read("gpu:3d00000.gpu", "power"), null);
    assert.equal(sysmon.read("gpu:3d00000.gpu", "temp"), null);
    assert.equal(sysmon.summary(sysmon.gpuEntry(dgop.availableGpus[0])).value, "—");

    dgop.availableGpus = [adreno({ state: "suspended", usage: 0, temperature: 0 })];
    assert.equal(sysmon.summary(sysmon.gpuEntry(dgop.availableGpus[0])).value, "Idle");
    assert.equal(sysmon.read("gpu:3d00000.gpu", "usage"), null);
});
