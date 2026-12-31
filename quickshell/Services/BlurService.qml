pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Common
import qs.Services
import "../Common/BlurStrength.js" as BlurStrength

Singleton {
    id: root
    readonly property var log: Log.scoped("BlurService")

    property bool compositorSupported: false
    property bool _probed: false
    property bool probed: false
    readonly property bool available: compositorSupported
    readonly property bool blurRequested: SettingsData.blurEnabled ?? false
    onBlurRequestedChanged: {
        if (blurRequested)
            probe();
    }
    readonly property bool enabled: available && (SettingsData.blurEnabled ?? false)
    readonly property int defaultStrength: BlurStrength.defaultReach(CompositorService.configKey)
    readonly property bool strengthConfigurable: defaultStrength > 0
    readonly property int strength: SettingsData.blurStrength || defaultStrength

    // These settings predate non-blurred surface borders, so keep their keys for compatibility.
    readonly property color borderColor: {
        if (!(SettingsData.blurBorderEnabled ?? false))
            return "transparent";
        const opacity = SettingsData.blurBorderOpacity ?? 0.35;
        switch (SettingsData.blurBorderColor ?? "outline") {
        case "primary":
            return Theme.withAlpha(Theme.primary, opacity);
        case "secondary":
            return Theme.withAlpha(Theme.secondary, opacity);
        case "surfaceText":
            return Theme.withAlpha(Theme.surfaceText, opacity);
        case "custom":
            return Theme.withAlpha(Qt.color(SettingsData.blurBorderCustomColor ?? "#ffffff"), opacity);
        default:
            return Theme.withAlpha(Theme.outline, opacity);
        }
    }
    readonly property int borderWidth: (SettingsData.blurBorderEnabled ?? false) ? 1 : 0
    // A floating surface with no cards inside is its own card, so it takes the layer outline when the surface border is off.
    readonly property color standaloneBorderColor: borderWidth > 0 ? borderColor : Theme.outlineMedium
    readonly property int standaloneBorderWidth: borderWidth > 0 ? borderWidth : Theme.layerOutlineWidth

    // Hyprland's ignore_alpha layer rule cuts blur to the painted pixels, so regions can grow past each shape.
    // Older runtimes lack Region.margin.
    readonly property bool maskAvailable: enabled && CompositorService.isHyprland && "margin" in marginProbe
    // At least the strongest elevation shadow, so shadows stay unblurred.
    readonly property real maskShadowFloor: Math.max(0.25, Theme.elevationEnabled ? Theme.elevationShadowAlpha(Theme.elevationLevel3) : 0)
    readonly property int maskMarginPx: 3
    // How far a shape's own threshold may sit above the window's to still get the margin.
    readonly property real maskHeadroom: 0.1
    // Confirmed threshold per namespace. A larger region without the rule shows blur around the shape.
    property var maskedThresholds: ({})
    property var _maskEntries: new Map()
    property var _maskThresholds: ({})
    // Namespaces whose lowest threshold is a sharp one.
    property var _maskSharp: ({})
    property var _maskSent: ({})
    property var _maskConfirmed: ({})
    property bool _maskBusy: false
    property int _maskGeneration: 0

    onMaskAvailableChanged: Qt.callLater(_syncMasks)

    Region {
        id: marginProbe
    }

    // A Rectangle paints its border instead of its fill, which leaves a translucent border too faint for the mask.
    function borderOver(fill, border) {
        const alpha = border.a + fill.a * (1 - border.a);
        const share = alpha > 0 ? border.a / alpha : 0;
        const mix = (top, bottom) => top * share + bottom * (1 - share);
        return Qt.rgba(mix(border.r, fill.r), mix(border.g, fill.g), mix(border.b, fill.b), alpha);
    }

    // Lowest alpha that gets blur, 1 without any. A fill at 0 has none.
    function lowestAlpha(alphas) {
        return Math.min(1, ...alphas.filter(alpha => alpha > 0));
    }

    // Empty for app and popup windows, which layer rules don't match.
    function maskNamespace(window) {
        const layerNamespace = maskAvailable ? window?.WlrLayershell?.namespace ?? "" : "";
        return HyprlandService.isMaskableNamespace(layerNamespace) ? layerNamespace : "";
    }

    // An edge pixel with coverage c is off by 1-c when blurred and by c(1-A) when not, which is equal at alpha A/(2-A).
    // A sharp cut sits just under the fill so half covered pixels don't show as bright dots. Not for fills that fade in
    // through item opacity, whose blur would then only arrive at the end.
    // Returns 0 when no threshold fits between the shadow and the fill.
    function maskThreshold(fillAlpha, backdropAlpha, shadowAlpha, sharp) {
        const cut = sharp ? fillAlpha - 0.02 : fillAlpha / (2 - fillAlpha);
        const threshold = Math.max(cut, maskShadowFloor, shadowAlpha);
        if (fillAlpha - threshold < 0.005)
            return 0;
        return 1 - (1 - backdropAlpha) * (1 - threshold);
    }

    // Alpha above which the window's pixels are blurred, 0 while no mask is confirmed.
    function maskCut(window) {
        return maskedThresholds[maskNamespace(window)] ?? 0;
    }

    // Below this a shape that keeps clear of the cut-off would get hard edges. Also false without a confirmed mask.
    function maskable(cut) {
        return cut >= 0.28;
    }

    // Logical pixels a shape's region grows by. A shape well above the window's threshold keeps its exact region, or it
    // gets a bright rim, unless its own edge stays clear of the cut-off (maskSafe).
    function maskMargin(window, fillAlpha, backdropAlpha, shadowAlpha, maskSafe) {
        const layerNamespace = maskNamespace(window);
        const confirmed = maskedThresholds[layerNamespace] ?? 0;
        // Cut like the window's threshold. The 0.001 keeps fills exactly maskHeadroom apart from failing on rounding.
        const threshold = maskThreshold(fillAlpha, backdropAlpha, shadowAlpha, _maskSharp[layerNamespace]);
        return threshold > 0 && confirmed > 0 && ((maskSafe && maskable(confirmed)) || threshold <= confirmed + maskHeadroom + 0.001) ? maskMarginPx : 0;
    }

    function reportMask(owner, layerNamespace, threshold, sharp) {
        _maskEntries.set(owner, {
            layerNamespace: layerNamespace,
            threshold: threshold,
            sharp: sharp
        });
        Qt.callLater(_syncMasks);
    }

    function dropMask(owner) {
        if (_maskEntries.delete(owner))
            Qt.callLater(_syncMasks);
    }

    // A config reload drops every rule set at runtime.
    function reapplyMasks() {
        _maskGeneration++;
        _maskSent = {};
        _maskConfirmed = {};
        _syncMasks();
    }

    function _syncMasks() {
        // A threshold at or above a fill's alpha removes its blur, so the lowest one wins.
        const lowest = {};
        for (const entry of _maskEntries.values()) {
            // On a tie the entry that isn't sharp wins.
            const current = lowest[entry.layerNamespace] ?? 1;
            if (entry.threshold > current || (entry.threshold === current && entry.sharp))
                continue;
            lowest[entry.layerNamespace] = entry.threshold;
            _maskSharp[entry.layerNamespace] = entry.sharp;
        }
        Object.assign(_maskThresholds, lowest);

        const masked = {};
        const changes = [];
        for (const layerNamespace in _maskThresholds) {
            const threshold = maskAvailable ? _maskThresholds[layerNamespace] : 0;
            const sent = _maskSent[layerNamespace];
            if (threshold > 0 && _maskConfirmed[layerNamespace])
                masked[layerNamespace] = _maskConfirmed[layerNamespace];
            if (threshold !== sent && (maskAvailable || sent))
                changes.push({
                    layerNamespace: layerNamespace,
                    threshold: threshold
                });
        }
        maskedThresholds = masked;
        if (_maskBusy || changes.length === 0)
            return;

        const generation = _maskGeneration;
        _maskBusy = true;
        for (const change of changes) {
            _maskSent[change.layerNamespace] = change.threshold;
            if (change.threshold === 0)
                _maskConfirmed[change.layerNamespace] = 0;
        }
        HyprlandService.setBlurMasks(changes, ok => {
            _maskBusy = false;
            if (generation === _maskGeneration) {
                for (const change of changes)
                    _maskConfirmed[change.layerNamespace] = ok ? change.threshold : 0;
            }
            _syncMasks();
        });
    }

    function hoverColor(baseColor, hoverAlpha) {
        if (!enabled)
            return baseColor;
        return Theme.withAlpha(baseColor, hoverAlpha ?? 0.15);
    }

    Binding {
        target: Theme
        property: "blurLayersActive"
        value: root.enabled
    }

    Process {
        id: blurProbe
        running: false
        command: ["dms", "blur", "check"]

        stdout: StdioCollector {
            onStreamFinished: {
                root.compositorSupported = text.trim() === "supported";
                root.probed = true;
                if (root.compositorSupported)
                    log.info("Compositor supports ext-background-effect-v1");
                else
                    log.info("Compositor does not support ext-background-effect-v1");
            }
        }

        onExited: exitCode => {
            if (exitCode !== 0)
                log.warn("blur probe failed with code:", exitCode);
        }
    }

    Component.onCompleted: {
        if (blurRequested)
            probe();
    }

    function probe() {
        if (_probed)
            return;
        _probed = true;
        blurProbe.running = true;
    }
}
