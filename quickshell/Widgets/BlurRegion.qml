import Quickshell
import qs.Services

// Blur region of one painted shape.
Region {
    id: root

    property var targetWindow: null
    // Alpha the shape is painted with right now, and that of what it is painted on.
    property real fillAlpha: 1
    property real backdropAlpha: 0
    // Only for a shadow with an opacity of its own.
    property real shadowAlpha: 0
    // The shape keeps its own edge clear of the mask's cut-off (MaskedRectangle, GothCorner).
    property bool maskSafe: false

    readonly property int _maskMargin: BlurService.maskMargin(targetWindow, fillAlpha, backdropAlpha, shadowAlpha, maskSafe)
    // Assigned, since binding a property that older runtimes lack would break this type there.
    on_MaskMarginChanged: root.margin = _maskMargin
}
