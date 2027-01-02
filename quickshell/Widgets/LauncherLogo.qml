pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets

Item {
    id: root

    property string mode: "apps"
    property real size: Theme.iconSize
    property real appsIconSize: size
    property color appsIconColor: Theme.widgetIconColor
    property color surfaceColor: Theme.surfaceText
    property color accentColor: Theme.primary
    property string colorOverride: ""
    property real brightness: 0.5
    property real contrast: 1
    property string customPath: ""
    property bool fallbackToApps: false
    property real loadScale: 1
    readonly property size layerTextureSize: loadScale > 1 ? Qt.size(Math.ceil(size * loadScale * Screen.devicePixelRatio), Math.ceil(size * loadScale * Screen.devicePixelRatio)) : Qt.size(0, 0)

    function logoSourceSize(source) {
        const pixels = loadScale > 1 ? DCommon.Paths.iconSourceSize(source, size, Screen.devicePixelRatio, loadScale) : DCommon.Paths.iconLoadSize(source, size, Screen.devicePixelRatio);
        return Qt.size(pixels, pixels);
    }

    readonly property string resolvedColor: {
        switch (colorOverride) {
        case "primary":
            return accentColor;
        case "surface":
            return surfaceColor;
        default:
            return colorOverride;
        }
    }
    readonly property bool colorize: resolvedColor !== ""
    readonly property string resolvedMode: {
        const fallback = fallbackToApps ? "apps" : "";
        switch (mode) {
        case "custom":
            return customPath !== "" ? "custom" : fallback;
        case "compositor":
            return CompositorService.isKnownCompositor ? "compositor" : fallback;
        case "os":
        case "dank":
            return mode;
        case "apps":
            return "apps";
        default:
            return fallback;
        }
    }
    readonly property string compositorSource: {
        switch (CompositorService.compositor) {
        case "niri":
            return "file://" + Theme.shellDir + "/assets/niri.svg";
        case "hyprland":
            return "file://" + Theme.shellDir + "/assets/hyprland.svg";
        case "mango":
            return "file://" + Theme.shellDir + "/assets/mango.png";
        case "sway":
        case "scroll":
            return "file://" + Theme.shellDir + "/assets/sway.svg";
        case "miracle":
            return "file://" + Theme.shellDir + "/assets/miraclewm.svg";
        case "labwc":
            return "file://" + Theme.shellDir + "/assets/labwc.png";
        case "umbriel":
            return "file://" + Theme.shellDir + "/assets/umbriel.svg";
        default:
            return "";
        }
    }

    width: size
    height: size

    DIcon {
        visible: root.resolvedMode === "apps"
        anchors.centerIn: parent
        name: "apps"
        size: root.appsIconSize
        color: root.appsIconColor
        smoothTransform: root.loadScale > 1
    }

    SystemLogo {
        id: systemLogo
        visible: root.resolvedMode === "os"
        anchors.centerIn: parent
        width: root.size
        height: root.size
        colorOverride: root.resolvedColor !== "" ? root.resolvedColor : (systemLogo.useNerdFont && root.surfaceColor !== Theme.surfaceText ? root.surfaceColor : "")
        brightnessOverride: root.brightness
        contrastOverride: root.contrast
        loadScale: root.loadScale
    }

    IconImage {
        id: dankLogo
        visible: root.resolvedMode === "dank"
        anchors.centerIn: parent
        width: root.size
        height: root.size
        smooth: true
        mipmap: true
        asynchronous: true
        source: root.resolvedMode === "dank" ? "file://" + Theme.shellDir + "/assets/duxlogo.svg" : ""
        backer.sourceSize: root.logoSourceSize(dankLogo.source)
        layer.enabled: root.colorize
        layer.textureSize: root.layerTextureSize
        layer.smooth: true
        layer.mipmap: true
        layer.effect: MultiEffect {
            saturation: 0
            colorization: 1
            colorizationColor: root.resolvedColor
        }
    }

    IconImage {
        id: compositorLogo
        visible: root.resolvedMode === "compositor"
        anchors.centerIn: parent
        width: root.size
        height: root.size
        smooth: true
        asynchronous: true
        source: root.resolvedMode === "compositor" ? root.compositorSource : ""
        backer.sourceSize: root.logoSourceSize(compositorLogo.source)
        layer.enabled: root.colorize
        layer.textureSize: root.layerTextureSize
        layer.effect: MultiEffect {
            saturation: 0
            colorization: 1
            colorizationColor: root.resolvedColor
            brightness: root.brightness
            contrast: root.contrast
        }
    }

    IconImage {
        id: customLogo
        visible: root.resolvedMode === "custom"
        anchors.centerIn: parent
        width: root.size
        height: root.size
        smooth: true
        asynchronous: true
        source: root.resolvedMode === "custom" ? "file://" + root.customPath.replace("file://", "") : ""
        backer.sourceSize: root.logoSourceSize(customLogo.source)
        layer.enabled: root.colorize
        layer.textureSize: root.layerTextureSize
        layer.effect: MultiEffect {
            saturation: 0
            colorization: 1
            colorizationColor: root.resolvedColor
            brightness: root.brightness
            contrast: root.contrast
        }
    }
}
