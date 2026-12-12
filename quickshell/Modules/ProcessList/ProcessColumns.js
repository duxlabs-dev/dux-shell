.pragma library
.import "../../Common/Format.js" as Format
.import "../../Services/ProcessSort.js" as ProcessSort

// width is in Theme.fontSizeSmall units. group is the resource a column measures. meter marks resource columns, drawn in the stronger text color.
const COLUMNS = [
    {id: "cpu", group: "cpu", width: 7, meter: "percent"},
    {id: "memory", group: "memory", width: 8, meter: "memory"},
    {id: "gpu", group: "gpu", width: 6, meter: "percent", modules: ["process-gpu"]},
    {id: "vram", group: "gpu", width: 7, meter: "vram", modules: ["process-gpu", "gpu"]},
    {id: "gpuVideo", group: "gpu", width: 6, meter: "percent", modules: ["process-gpu"]},
    {id: "diskRead", group: "disk", width: 7, meter: "disk", modules: ["process-io", "disk"]},
    {id: "diskWrite", group: "disk", width: 7, meter: "disk", modules: ["process-io", "disk"]},
    {id: "connections", group: "network", width: 7, modules: ["process-net"]},
    {id: "netRx", group: "network", width: 7, meter: "net", modules: ["process-net", "network"]},
    {id: "netTx", group: "network", width: 7, meter: "net", modules: ["process-net", "network"]},
    {id: "status", width: 7},
    {id: "threads", width: 5},
    {id: "nice", width: 7},
    {id: "cpuTime", width: 6},
    {id: "pid", width: 6},
    {id: "user", width: 8}
];

const DEFAULT_COLUMNS = ["cpu", "memory", "gpu", "vram", "diskRead", "diskWrite", "connections", "netRx", "netTx"];
const POPOUT_COLUMNS = ["cpu", "memory", "pid"];

function _col(id) {
    return COLUMNS.find(c => c.id === id) || null;
}

// The system monitor device type a column measures: "cpu", "memory", "gpu", "disk", "net" or "".
function deviceType(id) {
    const group = _col(id)?.group ?? "";
    return group === "network" ? "net" : group;
}

function modulesFor(columnIds) {
    const out = [];
    for (const id of columnIds) {
        for (const m of _col(id)?.modules ?? []) {
            if (!out.includes(m))
                out.push(m);
        }
    }
    return out;
}

// null means absent: the caller shows an em dash. status stays the raw letter.
function formatCell(id, row) {
    const v = ProcessSort.rawValue(id, row);
    if (v === null)
        return null;
    switch (id) {
    case "cpu": return v.toFixed(1) + "%";
    case "gpu":
    case "gpuVideo": return v.toFixed(0) + "%";
    case "memory":
    case "vram": return Format.formatBytes(v * 1024, true);
    case "disk":
    case "diskRead":
    case "diskWrite": return Format.formatRate(v, 1);
    // UDP (QUIC) has no byte counters, so the TCP rate is only a lower bound.
    case "net":
    case "netRx":
    case "netTx": return (row.netPartial ? "≥ " : "") + Format.formatRate(v, 1);
    case "cpuTime": return Format.formatDuration(v, true);
    case "connections":
    case "threads":
    case "nice":
    case "pid": return String(v);
    case "status":
    case "user": return v;
    }
    return null;
}

// Why a cell is absent: a GPU the user doesn't monitor, dgop's reason for network cells, or a process we can't read.
function absentReason(id, row) {
    if ((id === "gpu" || id === "vram" || id === "gpuVideo") && row?.gpuUnmonitored === true)
        return "unmonitored";
    if (id === "connections" || id === "netRx" || id === "netTx")
        return row?.netAbsent === "namespace" || row?.netAbsent === "unreadable" ? row.netAbsent : "unknown";
    return "unreadable";
}
