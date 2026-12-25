pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Runtime

// The shell's BlurService as a sandboxed plugin sees it: whether what is behind the shell's
// windows is blurred, which the shell's own widgets look at. A worker blurs nothing itself.
Singleton {
    readonly property bool available: Bridge.shared.BlurService?.available ?? false
    readonly property bool enabled: available && SettingsData.blurEnabled
    readonly property color borderColor: {
        if (!SettingsData.blurBorderEnabled)
            return "transparent";
        switch (SettingsData.blurBorderColor) {
        case "primary":
            return Theme.withAlpha(Theme.primary, SettingsData.blurBorderOpacity);
        case "secondary":
            return Theme.withAlpha(Theme.secondary, SettingsData.blurBorderOpacity);
        case "surfaceText":
            return Theme.withAlpha(Theme.surfaceText, SettingsData.blurBorderOpacity);
        case "custom":
            return Theme.withAlpha(Qt.color(SettingsData.blurBorderCustomColor), SettingsData.blurBorderOpacity);
        default:
            return Theme.withAlpha(Theme.outline, SettingsData.blurBorderOpacity);
        }
    }
    readonly property int borderWidth: SettingsData.blurBorderEnabled ? 1 : 0
    readonly property color standaloneBorderColor: borderWidth > 0 ? borderColor : Theme.outlineMedium
    readonly property int standaloneBorderWidth: borderWidth > 0 ? borderWidth : Theme.layerOutlineWidth

    function hoverColor(baseColor, hoverAlpha) {
        return enabled ? Theme.withAlpha(baseColor, hoverAlpha ?? 0.15) : baseColor;
    }
}
