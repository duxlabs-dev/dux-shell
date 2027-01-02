import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Services/SysmonService.qml", import.meta.url), "utf8");

function service() {
    const context = vm.createContext({
        I18n: { tr: s => s },
        DgopService: { diskRates: [], diskMounts: [] },
        DriveService: { drives: [] },
        Drives: {
            driveFor: (name, drives) => (drives ?? []).find(d => d.name === name || d.device === name) ?? null,
            driveIcon: () => "storage"
        },
        Devices: { deviceKey: (t, i) => t + ":" + i }
    });
    const methods = ["parseKey", "device", "diskEntry", "aggregateEntry"];
    const found = [];
    for (const match of source.matchAll(/^    function (\w+)\([^\n]*\)(?:: \w+)? \{\n[\s\S]*?^    \}/gm)) {
        if (!methods.includes(match[1]))
            continue;
        found.push(match[1]);
        vm.runInContext(match[0], context);
    }
    assert.deepEqual(found.sort(), [...methods].sort());
    return context;
}

test("a mount-bound disk pill resolves from diskmounts alone", () => {
    const context = service();
    context.DgopService.diskMounts = [{ mount: "/", percent: "39%" }];
    context.DriveService.drives = null;
    const dev = context.device("disk:nvme0n1", "/");
    assert.equal(dev?.key, "disk:nvme0n1");
    assert.equal(dev?.name, "nvme0n1");
    assert.equal(dev?.disk, null);
});

test("without a mount the disk stays missing while rates and drives are silent", () => {
    const context = service();
    context.DriveService.drives = null;
    assert.equal(context.device("disk:nvme0n1"), null);
});

test("an unknown mount keeps the disk missing", () => {
    const context = service();
    context.DgopService.diskMounts = [{ mount: "/", percent: "39%" }];
    assert.equal(context.device("disk:nvme0n1", "/nowhere"), null);
});

test("rates still win over the mount fallback", () => {
    const context = service();
    context.DgopService.diskRates = [{ device: "nvme0n1", readRate: 5 }];
    context.DgopService.diskMounts = [{ mount: "/", percent: "39%" }];
    assert.equal(context.device("disk:nvme0n1", "/")?.disk?.readRate, 5);
});

test("a known drive resolves without the mount fallback", () => {
    const context = service();
    context.DriveService.drives = [{ name: "nvme0n1" }];
    assert.equal(context.device("disk:nvme0n1", "/nowhere")?.drive?.name, "nvme0n1");
});
