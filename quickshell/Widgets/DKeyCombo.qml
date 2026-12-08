import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "../Common/KeyUtils.js" as KeyUtils

Row {
    id: root

    property string combo: ""
    property color keyColor: Theme.chipSurfaceNested

    spacing: Theme.spacingXS

    Repeater {
        model: KeyUtils.comboKeys(root.combo)

        DKeycap {
            required property string modelData

            text: modelData
            color: root.keyColor
        }
    }
}
