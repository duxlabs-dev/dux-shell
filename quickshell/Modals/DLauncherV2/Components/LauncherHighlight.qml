import qs.Common
import qs.DCommon.Common
import qs.DCommon.Widgets

DListHighlight {
    // Cards keep their translucent surface: selection is a tint and a thin ring, not an opaque fill
    property bool ring: false
    color: ring ? Theme.primaryHoverLight : Style.selectedContainer
    border.width: ring ? 1 : 0
    border.color: Theme.primary
}
