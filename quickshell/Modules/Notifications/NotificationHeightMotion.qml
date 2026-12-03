import QtQuick
import qs.Common

SpringMotion {
    readonly property var spring: NotificationMetrics.heightSpring

    enabled: NotificationMetrics.animationsEnabled
    stiffness: spring.stiffness
    damping: spring.damping
    positionEpsilon: 0.25
    velocityEpsilon: positionEpsilon * damping / (2 * mass)
}
