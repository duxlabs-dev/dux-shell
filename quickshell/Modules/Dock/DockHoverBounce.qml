import QtQuick
import qs.Common

QtObject {
    id: root

    property Item target: null
    property bool hovered: false
    property bool suppressed: false
    property bool barHosted: false
    property int position: SettingsData.Position.Bottom
    property real distance: 40
    property real offset: 0
    readonly property bool enabled: !barHosted
    readonly property real direction: position === SettingsData.Position.Top || position === SettingsData.Position.Left ? 1 : -1
    readonly property bool isVertical: position === SettingsData.Position.Left || position === SettingsData.Position.Right
    // Pre-size MouseArea to peak bounce reach and gate hits via containmentMask so Qt 6 nested ancestors keep delivering hover past y/x < 0.
    readonly property real reach: enabled ? Math.ceil(distance * 0.25) : 0
    readonly property real hitX: isVertical && direction < 0 ? -reach : 0
    readonly property real hitY: !isVertical && direction < 0 ? -reach : 0
    readonly property real hitExtraWidth: isVertical ? reach : 0
    readonly property real hitExtraHeight: !isVertical ? reach : 0
    readonly property bool active: enabled && (hovered || bounce.running || exit.running || offset !== 0)

    function contains(point: point): bool {
        if (!target)
            return false;
        const x = point.x + hitX;
        const y = point.y + hitY;
        const targetOffset = enabled && hovered ? direction * distance * 0.2 : 0;
        const minX = isVertical ? Math.min(0, offset, targetOffset) : 0;
        const maxX = target.width + (isVertical ? Math.max(0, offset, targetOffset) : 0);
        const minY = !isVertical ? Math.min(0, offset, targetOffset) : 0;
        const maxY = target.height + (!isVertical ? Math.max(0, offset, targetOffset) : 0);
        return x >= minX && x < maxX && y >= minY && y < maxY;
    }

    function sync() {
        if (!enabled) {
            bounce.stop();
            exit.stop();
            offset = 0;
            return;
        }
        if (suppressed)
            return;
        if (!hovered) {
            bounce.stop();
            if (offset !== 0)
                exit.restart();
            return;
        }
        exit.stop();
        if (!bounce.running && offset !== direction * distance * 0.2)
            bounce.restart();
    }

    onHoveredChanged: sync()
    onSuppressedChanged: sync()
    onEnabledChanged: sync()
    onPositionChanged: {
        bounce.stop();
        exit.stop();
        offset = 0;
        sync();
    }

    readonly property NumberAnimation bounce: NumberAnimation {
        target: root
        property: "offset"
        to: root.direction * root.distance * 0.2
        duration: Theme.expressiveDurations.expressiveFastSpatial
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
    }

    readonly property NumberAnimation exit: NumberAnimation {
        target: root
        property: "offset"
        to: 0
        duration: Theme.expressiveDurations.expressiveFastSpatial
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
    }
}
