pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets

Flow {
    id: root

    property var model: []

    readonly property int count: model.length

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    visible: count > 0
    spacing: Theme.groupedListGap

    Repeater {
        model: root.model

        BatteryTile {
            id: tile

            required property var modelData
            required index

            count: root.count
            topRadius: Theme.cornerRadiusM
            bottomRadius: Theme.cornerRadiusM
            color: Theme.chipSurface
            label: tile.modelData.label
            value: tile.modelData.value
            tooltip: tile.modelData.tooltip ?? ""
            valueColor: tile.modelData.bad ? Theme.error : Theme.surfaceText

            leading: DIcon {
                name: tile.modelData.icon
                size: BatteryPopoutMetrics.iconLarge
                color: tile.modelData.bad ? Theme.error : Theme.primary
            }
        }
    }
}
