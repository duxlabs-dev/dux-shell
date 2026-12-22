pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets

Item {
    id: root

    required property var controller
    required property string activityId
    required property string label
    property string value: ""
    property real labelWidth: 0
    property string iconName: ""
    property color iconColor: Theme.primary
    property color foreground: Theme.surfaceText
    readonly property color secondaryForeground: Theme.withAlpha(root.foreground, Theme.surfaceTextSecondary.a)
    property Component leading: null
    property Component trailing: null

    readonly property bool isVertical: root.controller.isVertical
    // Around a notch the icon and text take one ear each; ears measure their items, since the row would loop.
    readonly property bool hasLeading: root.leading !== null
    readonly property bool hasIcon: root.iconName !== ""
    readonly property bool hasTrailing: root.trailing !== null
    readonly property real leadLength: (root.hasLeading ? leadingSlot.width : 0) + (root.hasIcon ? leadIcon.width : 0) + (root.hasLeading && root.hasIcon ? compactRow.spacing : 0)
    readonly property real trailLength: labelText.width + (root.value !== "" ? compactRow.spacing + valueText.width : 0) + (root.hasTrailing ? compactRow.spacing + trailingSlot.width : 0)
    readonly property bool ears: !root.isVertical && root.controller.notchGap > 0 && root.leadLength > 0

    function pushMeasuredLength() {
        root.controller.setDestinationContentLength(root.activityId, root.isVertical ? compactColumn.implicitHeight : compactRow.implicitWidth);
    }

    function pushSplit() {
        root.controller.setFaceSplit(root.activityId, root.ears ? 0 : NaN);
    }

    Component.onCompleted: {
        root.pushMeasuredLength();
        root.pushSplit();
    }
    onIsVerticalChanged: root.pushMeasuredLength()
    onEarsChanged: root.pushSplit()
    onActivityIdChanged: root.pushSplit()

    Row {
        id: compactRow

        anchors.centerIn: parent
        visible: !root.isVertical
        spacing: Theme.spacingS
        leftPadding: root.ears ? Math.max(0, root.trailLength - root.leadLength) : 0
        rightPadding: root.ears ? Math.max(0, root.leadLength - root.trailLength) : 0

        onImplicitWidthChanged: root.pushMeasuredLength()

        Loader {
            id: leadingSlot

            anchors.verticalCenter: parent.verticalCenter
            active: !root.isVertical && root.leading !== null
            visible: active
            sourceComponent: root.leading
        }

        DIcon {
            id: leadIcon

            anchors.verticalCenter: parent.verticalCenter
            visible: root.iconName !== ""
            name: root.iconName
            size: Theme.iconSizeSmall
            color: root.iconColor
        }

        Item {
            visible: root.ears
            width: Math.max(0, root.controller.notchGap - compactRow.spacing * 2)
            height: 1
        }

        StyledText {
            id: labelText

            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(implicitWidth, root.labelWidth)
            text: root.label
            color: root.foreground
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightMedium
        }

        StyledText {
            id: valueText

            anchors.verticalCenter: parent.verticalCenter
            visible: root.value !== ""
            text: root.value
            color: root.secondaryForeground
            font.pixelSize: Theme.fontSizeMedium
        }

        Loader {
            id: trailingSlot

            anchors.verticalCenter: parent.verticalCenter
            active: !root.isVertical && root.trailing !== null
            visible: active
            sourceComponent: root.trailing
        }
    }

    // The pill is only as wide as the strip on a side edge, so the label is dropped.
    Column {
        id: compactColumn

        anchors.centerIn: parent
        visible: root.isVertical
        spacing: Theme.spacingXS

        onImplicitHeightChanged: root.pushMeasuredLength()

        Loader {
            anchors.horizontalCenter: parent.horizontalCenter
            active: root.isVertical && root.leading !== null
            visible: active
            sourceComponent: root.leading
        }

        DIcon {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.iconName !== ""
            name: root.iconName
            size: Theme.iconSizeSmall
            color: root.iconColor
        }

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.value !== ""
            text: root.value
            color: root.secondaryForeground
            font.pixelSize: Theme.fontSizeSmall
        }

        Loader {
            anchors.horizontalCenter: parent.horizontalCenter
            active: root.isVertical && root.trailing !== null
            visible: active
            sourceComponent: root.trailing
        }
    }
}
