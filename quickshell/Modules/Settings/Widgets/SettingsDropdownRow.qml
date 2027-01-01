import qs.DCommon.Settings as DSettings

DSettings.SettingsDropdownRow {
    property string disabledReason: ""

    enabled: disabledReason === ""
    subtitle: !enabled && disabledReason !== "" ? disabledReason : description
}
