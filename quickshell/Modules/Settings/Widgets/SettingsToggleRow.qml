import qs.DCommon.Settings as DSettings

DSettings.SettingsToggleRow {
    property string disabledReason: ""

    enabled: disabledReason === ""
    subtitle: !enabled && disabledReason !== "" ? disabledReason : description
}
