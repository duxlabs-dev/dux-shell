pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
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

    readonly property bool microphoneActive: {
        if (!watching || !AudioService.pipewireReady) {
            return false;
        }

        for (const node of AudioService.pipewireNodes) {
            const props = node?.properties;
            if (props?.["media.class"] !== "Stream/Input/Audio" || node.audio?.muted)
                continue;
            if (!looksLikeSystemVirtualMic(node.name, props))
                return true;
        }
        return false;
    }

    readonly property bool cameraActive: {
        if (!watching || !AudioService.pipewireReady) {
            return false;
        }

        for (let i = 0; i < AudioService.pipewireNodes.length; i++) {
            const node = AudioService.pipewireNodes[i];
            if (!node || !node.ready || node.properties?.["media.role"] === "Screen") {
                continue;
            }

            if (node.properties && node.properties["media.class"] === "Stream/Input/Video") {
                if (node.properties["stream.is-live"] === "true") {
                    return true;
                }
            }
        }
        return false;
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
            if (!node || !node.ready) {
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

    readonly property bool anyPrivacyActive: microphoneActive || cameraActive || screensharingActive

    function looksLikeSystemVirtualMic(name, props) {
        const combined = (name || "") + " " + (props["media.name"] || "") + " " + (props["application.name"] || "");
        if (/cava|monitor|system/i.test(combined))
            return true;

        // A recorder can also be passive and virtual. Only skip the input side of a paired source.
        const group = props["node.link-group"];
        const client = props["client.id"];
        if (!group || !client || props["node.passive"] !== "true" || props["node.virtual"] !== "true")
            return false;

        return AudioService.pipewireNodes.some(node => {
            const peer = node?.properties;
            return peer?.["media.class"] === "Audio/Source" && peer["client.id"] === client && peer["node.link-group"] === group;
        });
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
            if (!node || !node.ready) {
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
        if (microphoneActive) {
            active.push("microphone");
        }
        if (cameraActive) {
            active.push("camera");
        }
        if (screensharingActive) {
            active.push("screensharing");
        }

        return active.length > 0 ? `Privacy active: ${active.join(", ")}` : "No privacy concerns detected";
    }
}
