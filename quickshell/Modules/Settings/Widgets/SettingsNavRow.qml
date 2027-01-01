import QtQuick
import qs.Common

SettingsRow {
    id: root

    property string hint: ""
    property string disabledReason: ""

    enabled: disabledReason === ""
    subtitle: !enabled && disabledReason !== "" ? disabledReason : hint
    resetKeys: []
    clickable: true
    showChevron: true
}
