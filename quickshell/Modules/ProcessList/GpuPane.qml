import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import "../../Common/Format.js" as Format
import "../../Services/SysmonDevices.js" as Devices

DevicePane {
    id: root

    property string slot: ""

    readonly property var stat: (DgopService.availableGpus ?? []).find(g => Devices.gpuSlot(g) === slot) ?? null
    readonly property bool monitored: stat !== null && Devices.gpuMonitored(DgopService.gpuPciIds, stat.pciId, stat.busId)
    readonly property bool off: stat !== null && !monitored
    readonly property bool suspended: stat?.state === "suspended"
    readonly property bool live: stat !== null && !off && !suspended
    readonly property var historyA: DgopService.history(Devices.deviceKey("gpu", slot), "usage")
    readonly property var historyB: DgopService.history(Devices.deviceKey("gpu", slot), "vram")

    // allProcesses can be only the top 100 by the table's sort, so a GPU-heavy process can be missing.
    // Per-process GPU use is not per device, so it is only meaningful with a single GPU.
    readonly property bool singleGpu: (DgopService.availableGpus ?? []).length === 1
    readonly property var topProcess: {
        if (!singleGpu || !live)
            return null;
        let best = null;
        for (const p of DgopService.allProcesses ?? []) {
            if (typeof p.gpu === "number" && p.gpu > 0 && (best === null || p.gpu > best.gpu))
                best = p;
        }
        return best;
    }

    Ref {
        service: DgopService
        modules: ["processes", "process-gpu"]
        active: root.visible && root.live && root.singleGpu && (root.variant === "window" || root.variant === "device")
    }

    function num(v, unit) {
        return !Number.isFinite(v) ? null : Math.round(v) + " " + unit;
    }

    function pct(v) {
        return !Number.isFinite(v) ? null : Math.round(v) + "%";
    }

    function temp(v) {
        return !Number.isFinite(v) ? null : Devices.formatTemp(v);
    }

    function usedOf(usedKB, totalKB) {
        return !Number.isFinite(usedKB) || !(totalKB > 0) ? null : Format.formatBytes(usedKB * 1024, true) + " / " + Format.formatBytes(totalKB * 1024, true);
    }

    function withMax(max, unit) {
        const text = num(max, unit);
        return text === null ? "" : I18n.tr("Max clock", "highest clock speed of a CPU or GPU") + ": " + text;
    }

    loaded: off || suspended || historyA.length > 0
    title: stat?.fullName ?? slot
    titleTooltip: title
    subtitle: stat?.driver ? I18n.tr("Graphics driver", "GPU kernel driver and Mesa version") + ": " + stat.driver : ""
    showChart: live
    chartLabel: I18n.tr("Usage", "chart legend: CPU or GPU utilization")
    chartValue: pct(stat?.usage) ?? "—"
    chartSecondaryLabel: historyB.length > 0 ? I18n.tr("VRAM", "GPU video memory") : ""
    chartSecondaryValue: stat?.memoryTotal > 0 && Number.isFinite(stat?.memoryUsed) ? Math.round(stat.memoryUsed / stat.memoryTotal * 100) + "%" : ""
    values: live ? historyA : []
    secondaryValues: live ? historyB : []
    maximum: 100
    maximumText: "100%"

    typeKey: "gpu"
    mainValue: live ? chartValue : "—"
    mainFraction: live && Number.isFinite(stat.usage) ? stat.usage / 100 : -1
    shortSubtitle: stat?.driver ?? ""
    idleText: off ? I18n.tr("Monitoring off", "GPU monitoring is turned off in settings") : suspended ? I18n.tr("Idle", "device state") : ""
    idleIcon: off ? "visibility_off" : "bedtime"
    compactSecondaryLabel: I18n.tr("Temperature", "GPU temperature")
    compactSecondaryValue: live ? (temp(stat.temperature || null) ?? "") : ""
    compactSecondaryValues: live ? DgopService.history(Devices.deviceKey("gpu", slot), "temp") : []

    leftStats: live ? [
        {
            tile: true,
            label: I18n.tr("VRAM", "GPU video memory"),
            value: root.usedOf(stat.memoryUsed, stat.memoryTotal)
        },
        {
            tile: true,
            label: I18n.tr("Core clock", "GPU core clock speed"),
            value: root.num(stat.coreClock, "MHz"),
            tooltip: root.withMax(stat.coreClockMax, "MHz")
        },
        {
            label: I18n.tr("Temperature"),
            value: root.temp(stat.temperature || null)
        },
        {
            advanced: true,
            label: I18n.tr("Shared memory", "GPU memory borrowed from system RAM (GTT)"),
            value: root.usedOf(stat.gttUsed, stat.gttTotal)
        },
        {
            advanced: true,
            label: I18n.tr("Memory controller", "GPU memory controller busy percentage"),
            value: root.pct(stat.memoryBusy)
        },
        {
            advanced: true,
            label: I18n.tr("Memory clock", "GPU memory clock speed"),
            value: root.num(stat.memoryClock, "MHz"),
            tooltip: root.withMax(stat.memoryClockMax, "MHz")
        }
    ] : []

    rightStats: live ? [
        {
            tile: true,
            label: I18n.tr("Power", "battery stat label, charge or discharge rate in watts", true),
            value: root.num(stat.power, "W"),
            tooltip: root.num(stat.powerLimit, "W") !== null ? I18n.tr("Power limit", "GPU power limit in watts") + ": " + root.num(stat.powerLimit, "W") : ""
        },
        {
            label: I18n.tr("Fan", "GPU fan speed"),
            value: Number.isFinite(stat.fanRpm) ? Math.round(stat.fanRpm) + " rpm" : root.pct(stat.fanPercent)
        },
        {
            label: I18n.tr("Top process", "process using the most of a resource, e.g. GPU memory"),
            value: root.topProcess ? root.topProcess.command : null,
            tooltip: root.topProcess ? Math.round(root.topProcess.gpu) + "%" : ""
        },
        {
            advanced: true,
            label: I18n.tr("Video encode", "GPU video encoder busy percentage"),
            value: root.pct(stat.encoderUsage)
        },
        {
            advanced: true,
            label: I18n.tr("Video decode", "GPU video decoder busy percentage"),
            value: root.pct(stat.decoderUsage)
        },
        {
            advanced: true,
            label: I18n.tr("Hotspot", "GPU hotspot temperature", true),
            value: root.temp(stat.hotspot)
        }
    ] : []

    StyledText {
        visible: root.off || root.suspended
        width: parent.width
        text: root.off ? I18n.tr("Monitoring off", "GPU monitoring is turned off in settings") : I18n.tr("Idle", "device state")
        font.pixelSize: Theme.fontSizeLarge
        color: Theme.surfaceVariantText
    }

    topContent: SettingsGroup {
        visible: root.stat !== null
        width: parent.width

        SettingsToggleRow {
            readonly property string gpuId: Devices.gpuMonitorId(root.stat)
            readonly property bool heldByWidget: gpuId !== "" && DgopService.gpuHeldByWidget(gpuId)
            text: I18n.tr("GPU Monitoring")
            checked: root.monitored || heldByWidget
            enabled: !heldByWidget
            description: heldByWidget ? I18n.tr("Widgets") : ""
            onToggled: on => DgopService.setGpuMonitoring(gpuId, on)
        }
    }
}
