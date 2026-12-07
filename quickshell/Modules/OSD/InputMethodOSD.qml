import QtQuick
import qs.Common
import qs.Services

LabelOSD {
    osdKind: "inputMethod"
    iconName: "language"
    iconSource: SettingsData.osdInputMethodUseIMIcon && Fcitx5Service.currentIMIcon.indexOf("input-keyboard") === -1 ? Fcitx5Service.currentIMIcon : ""
    label: Fcitx5Service.currentIMLabel
    autoShowOnLabelChange: true
    changeKey: Fcitx5Service.currentIM
    labelReady: label !== "" && changeKey !== ""

    Component.onCompleted: Fcitx5Service.consumers++
    Component.onDestruction: Fcitx5Service.consumers--
}
