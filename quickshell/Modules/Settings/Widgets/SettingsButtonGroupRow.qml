import qs.DCommon.Settings as DSettings

DSettings.SettingsButtonGroupRow {
    property string disabledReason: ""

    enabled: disabledReason === ""
    subtitle: !enabled && disabledReason !== "" ? disabledReason : description
}
