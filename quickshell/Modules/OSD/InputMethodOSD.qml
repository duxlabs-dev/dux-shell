import QtQuick
import qs.Services

LabelOSD {
    osdKind: "inputMethod"
    iconName: "language"
    label: Fcitx5Service.currentIMLabel
    autoShowOnLabelChange: true
    changeKey: Fcitx5Service.currentIM
    labelReady: label !== "" && changeKey !== ""

    Component.onCompleted: Fcitx5Service.consumers++
    Component.onDestruction: Fcitx5Service.consumers--
}
