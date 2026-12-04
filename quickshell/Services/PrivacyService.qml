pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services

Singleton {
    id: root

    property int refCount: 0
    readonly property bool watching: refCount > 0 || SettingsData.notificationDndWhileScreenSharing

    function addRef() {
        refCount++;
    }

    function removeRef() {
        refCount = Math.max(0, refCount - 1);
    }

    readonly property var microphoneApps: streamApps(node => node.properties?.["media.class"] === "Stream/Input/Audio" && !looksLikeSystemVirtualMic(node) && !node.audio?.muted)
    readonly property var cameraApps: streamApps(node => node.ready && node.properties?.["media.role"] !== "Screen" && node.properties?.["media.class"] === "Stream/Input/Video" && node.properties["stream.is-live"] === "true")
    readonly property bool microphoneActive: microphoneApps.length > 0
    readonly property bool cameraActive: cameraApps.length > 0

    property var remoteSessions: []
    property var remoteDesktopPeers: []
    readonly property var remoteAccess: watching ? [...new Set(remoteSessions.map(s => s.service + ": " + (s.host ? s.user + "@" + s.host : s.user)).concat(remoteDesktopPeers))] : []
    readonly property bool remoteAccessActive: remoteAccess.length > 0

    function streamApps(isStream) {
        if (!watching || !AudioService.pipewireReady)
            return [];
        const ignored = SettingsData.privacyIgnoredNodes;
        const apps = AudioService.pipewireNodes.filter(node => node && isStream(node) && !isIgnoredNode(node, ignored)).map(node => node.properties?.["application.name"] || node.name);
        return [...new Set(apps)];
    }

    function isIgnoredNode(node, ignored) {
        const names = [node.name, node.properties?.["application.name"], node.properties?.["media.name"]].join(" ").toLowerCase();
        return ignored.some(name => names.includes(name.toLowerCase()));
    }

    // Established sockets on the default VNC (5900-5909) and RDP (3389) ports of a /proc/net/tcp{,6} table.
    // Loopback peers are left out: a viewer tunneled over SSH already shows as its SSH session.
    function parseRemoteDesktopPeers(text) {
        const peers = [];
        for (const line of text.split("\n").slice(1)) {
            const [, local, remote, state] = line.trim().split(/\s+/);
            const port = parseInt(local?.split(":")[1], 16);
            if (state !== "01" || (port !== 3389 && (port < 5900 || port > 5909)))
                continue;
            const host = procNetAddress(remote.split(":")[0]);
            if (host)
                peers.push((port === 3389 ? "RDP: " : "VNC: ") + host);
        }
        return peers;
    }

    // shortcut: assumes a little-endian host, the order /proc/net prints each 32-bit word in on x86 and arm
    function procNetAddress(hex) {
        const bytes = [];
        for (let word = 0; word < hex.length; word += 8) {
            for (let byte = 6; byte >= 0; byte -= 2)
                bytes.push(parseInt(hex.substr(word + byte, 2), 16));
        }
        const mapped = bytes.length === 16 && bytes.slice(0, 10).every(byte => byte === 0) && bytes[10] === 255 && bytes[11] === 255;
        const v4 = bytes.length === 4 ? bytes : (mapped ? bytes.slice(12) : null);
        if (v4)
            return v4[0] === 127 ? "" : v4.join(".");
        const groups = [];
        for (let i = 0; i < 16; i += 2)
            groups.push(((bytes[i] << 8) | bytes[i + 1]).toString(16));
        const address = groups.join(":");
        return address === "0:0:0:0:0:0:0:1" ? "" : address;
    }

    function updateRemoteDesktopPeers() {
        const peers = parseRemoteDesktopPeers(tcpTable.text()).concat(parseRemoteDesktopPeers(tcp6Table.text()));
        if (peers.join() !== remoteDesktopPeers.join())
            remoteDesktopPeers = peers;
    }

    // The subscription's first state may have gone by before this singleton was created.
    Component.onCompleted: {
        if (DMSService.isConnected)
            DMSService.sendRequest("loginctl.getState", null, response => root.remoteSessions = response.result?.remoteSessions ?? []);
    }

    Connections {
        target: DMSService

        function onLoginctlStateUpdate(data) {
            root.remoteSessions = data.remoteSessions ?? [];
        }
    }

    readonly property bool pollRemoteDesktop: refCount > 0 && Qt.platform.os === "linux"

    Timer {
        interval: Timing.pollFast
        repeat: true
        running: root.pollRemoteDesktop
        onTriggered: {
            tcpTable.reload();
            tcp6Table.reload();
        }
    }

    FileView {
        id: tcpTable
        path: root.pollRemoteDesktop ? "/proc/net/tcp" : ""
        onLoaded: root.updateRemoteDesktopPeers()
    }

    FileView {
        id: tcp6Table
        path: root.pollRemoteDesktop ? "/proc/net/tcp6" : ""
        onLoaded: root.updateRemoteDesktopPeers()
    }

    readonly property bool screensharingActive: {
        if (!watching) {
            return false;
        }

        if (CompositorService.isNiri && NiriService.hasActiveCast) {
            return true;
        }

        if (!AudioService.pipewireReady) {
            return false;
        }

        for (let i = 0; i < AudioService.pipewireNodes.length; i++) {
            const node = AudioService.pipewireNodes[i];
            if (!node || !node.ready || isIgnoredNode(node, SettingsData.privacyIgnoredNodes)) {
                continue;
            }

            if (AudioService.isPipewireVideoSource(node)) {
                if (looksLikeScreencast(node)) {
                    return true;
                }
            }

            if (node.properties && node.properties["media.class"] === "Stream/Output/Video") {
                if (looksLikeScreencast(node)) {
                    return true;
                }
            }

            if (node.properties && node.properties["media.class"] === "Stream/Input/Audio") {
                const mediaName = (node.properties["media.name"] || "").toLowerCase();
                const appName = (node.properties["application.name"] || "").toLowerCase();

                if (mediaName.includes("desktop") || appName.includes("screen") || appName === "obs") {
                    if (node.properties["stream.is-live"] === "true") {
                        if (node.audio && node.audio.muted) {
                            return false;
                        }
                        return true;
                    }
                }
            }
        }
        return false;
    }

    readonly property bool anyPrivacyActive: microphoneActive || cameraActive || screensharingActive || remoteAccessActive

    function looksLikeSystemVirtualMic(node) {
        if (!node) {
            return false;
        }
        const name = (node.name || "").toLowerCase();
        const mediaName = (node.properties && node.properties["media.name"] || "").toLowerCase();
        const appName = (node.properties && node.properties["application.name"] || "").toLowerCase();
        const combined = name + " " + mediaName + " " + appName;
        return /cava|monitor|system/.test(combined);
    }

    function looksLikeScreencast(node) {
        if (!node) {
            return false;
        }
        const appName = (node.properties && node.properties["application.name"] || "").toLowerCase();
        const nodeName = (node.name || "").toLowerCase();
        const mediaName = (node.properties && node.properties["media.name"] || "").toLowerCase();
        const combined = appName + " " + nodeName + " " + mediaName;
        return /xdg-desktop-portal|xdpw|screencast|screen-cast|screen|gnome shell|kwin|obs|niri/.test(combined);
    }

    function screencastSourceIds() {
        const ids = [];

        if (CompositorService.isNiri) {
            for (const cast of NiriService.casts) {
                if (cast && cast.is_active) {
                    ids.push("niri:" + cast.stream_id);
                }
            }
        }

        if (!AudioService.pipewireReady) {
            return ids;
        }

        for (let i = 0; i < AudioService.pipewireNodes.length; i++) {
            const node = AudioService.pipewireNodes[i];
            if (!node || !node.ready || isIgnoredNode(node, SettingsData.privacyIgnoredNodes)) {
                continue;
            }

            const isVideoSource = node.properties?.["media.class"] === "Video/Source";
            const isVideoStream = node.properties && node.properties["media.class"] === "Stream/Output/Video";
            if ((isVideoSource || isVideoStream) && looksLikeScreencast(node)) {
                ids.push("pw:" + node.id);
            }
        }

        return ids.sort();
    }

    function getMicrophoneStatus() {
        return microphoneActive ? "active" : "inactive";
    }

    function getCameraStatus() {
        return cameraActive ? "active" : "inactive";
    }

    function getScreensharingStatus() {
        return screensharingActive ? "active" : "inactive";
    }

    function getPrivacySummary() {
        const active = [];
        if (microphoneActive)
            active.push(I18n.tr("Microphone") + ": " + microphoneApps.join(", "));
        if (cameraActive)
            active.push(I18n.tr("Camera") + ": " + cameraApps.join(", "));
        if (screensharingActive)
            active.push(I18n.tr("Screen sharing"));
        return active.concat(remoteAccess).join(" • ");
    }
}
