import qs.DCommon.Settings as DSettings

DSettings.SettingsSliderRow {
    property string disabledReason: ""

    enabled: disabledReason === ""
    subtitle: !enabled && disabledReason !== "" ? disabledReason : description
}
