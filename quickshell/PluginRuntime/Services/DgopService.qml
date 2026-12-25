pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Runtime

// The shell's DgopService as a sandboxed plugin sees it, with the `system` state grant: what
// the machine's processor, memory, disks and network are doing. The shell measures while a
// plugin holds a reference, as it does for its own widgets. The processes come with their
// command lines, and only to a plugin that the user let see them.
Singleton {
    id: root

    readonly property var d: Bridge.shared.DgopService ?? ({})
    readonly property bool dgopAvailable: d.dgopAvailable ?? false
    readonly property bool isUpdating: d.isUpdating ?? false
    // The shell measures as often as it does. What a plugin sets is only its own.
    property int updateInterval: d.updateInterval ?? 3000
    readonly property real cpuUsage: d.cpuUsage ?? 0
    readonly property real cpuFrequency: d.cpuFrequency ?? 0
    readonly property real cpuTemperature: d.cpuTemperature ?? 0
    readonly property int cpuCores: d.cpuCores ?? 1
    readonly property string cpuModel: d.cpuModel ?? ""
    readonly property var perCoreCpuUsage: d.perCoreCpuUsage ?? []
    readonly property real memoryUsage: d.memoryUsage ?? 0
    readonly property real totalMemoryMB: d.totalMemoryMB ?? 0
    readonly property real usedMemoryMB: d.usedMemoryMB ?? 0
    readonly property real freeMemoryMB: d.freeMemoryMB ?? 0
    readonly property real availableMemoryMB: d.availableMemoryMB ?? 0
    readonly property int totalMemoryKB: d.totalMemoryKB ?? 0
    readonly property int usedMemoryKB: d.usedMemoryKB ?? 0
    readonly property int totalSwapKB: d.totalSwapKB ?? 0
    readonly property int usedSwapKB: d.usedSwapKB ?? 0
    readonly property real networkRxRate: d.networkRxRate ?? 0
    readonly property real networkTxRate: d.networkTxRate ?? 0
    readonly property var networkInterfaces: d.networkInterfaces ?? []
    readonly property real diskReadRate: d.diskReadRate ?? 0
    readonly property real diskWriteRate: d.diskWriteRate ?? 0
    readonly property var diskMounts: d.diskMounts ?? []
    readonly property var diskDevices: d.diskDevices ?? []
    readonly property var sensors: d.sensors ?? []
    readonly property var availableGpus: d.availableGpus ?? []
    readonly property string kernelVersion: d.kernelVersion ?? ""
    readonly property string distribution: d.distribution ?? ""
    readonly property string hostname: d.hostname ?? ""
    readonly property string architecture: d.architecture ?? ""
    readonly property string loadAverage: d.loadAverage ?? ""
    readonly property string uptime: d.uptime ?? ""
    readonly property string shortUptime: d.shortUptime ?? ""

    readonly property var networkHistory: d.networkHistory ?? ({
            "rx": [],
            "tx": []
        })
    readonly property var allProcesses: d.allProcesses ?? []

    // What this worker holds, as the shell counts it.
    property int refCount: 0
    property int _processRefs: 0
    readonly property bool _wantsProcesses: _processRefs > 0 && "allProcesses" in d
    on_WantsProcessesChanged: Bridge.act("DgopService", _wantsProcesses ? "holdProcesses" : "letGoProcesses", [])

    signal statsUpdated

    Connections {
        target: Bridge

        function onHostEvent(name, data) {
            if (name === "shared.signal" && data.service === "DgopService" && typeof root[data.signal] === "function")
                root[data.signal](...(data.args ?? []));
        }
    }

    // The modules the shell measures for a plugin. Asked for with others, the process
    // modules are left out of what is asked.
    function _modules(modules) {
        const list = Array.isArray(modules) ? modules : modules ? [modules] : [];
        return list.filter(module => typeof module === "string" && !module.startsWith("process"));
    }

    function _hasProcesses(modules) {
        return [].concat(modules ?? []).some(module => String(module).startsWith("process"));
    }

    function addRef(modules = null) {
        refCount++;
        if (_hasProcesses(modules))
            _processRefs++;
        Bridge.act("DgopService", "addRef", [_modules(modules)]);
    }

    function removeRef(modules = null) {
        refCount = Math.max(0, refCount - 1);
        if (_hasProcesses(modules))
            _processRefs = Math.max(0, _processRefs - 1);
        Bridge.act("DgopService", "removeRef", [_modules(modules)]);
    }

    // How the shell's list of processes is sorted.
    function setSortBy(newSort) {
        Bridge.act("DgopService", "setSortBy", [String(newSort)]);
    }

    function addGpuPciId(pciId) {
        Bridge.act("DgopService", "addGpuPciId", [String(pciId ?? "")]);
    }

    function removeGpuPciId(pciId) {
        Bridge.act("DgopService", "removeGpuPciId", [String(pciId ?? "")]);
    }
}
